; Task: csv - parse an RFC 4180 file and aggregate quantity and revenue per category and
; revenue per customer.
;
; Approach:
;   * Read the whole file into one malloc'ed buffer (fread in a loop, doubling with realloc).
;   * `parse_record` is an RFC 4180 state machine that decodes each field IN PLACE: a write
;     pointer trails the read pointer and receives the field's bytes without the surrounding
;     quotes and with "" turned into ". Decoded text is never longer than the raw text, so no
;     unread byte is overwritten, and every field becomes a (start, end) pair in the buffer:
;     no copies, no allocation. A quoted field may contain commas, CR and LF.
;   * Columns are located by name in the header record.
;   * Money is exact integer cents ("642.68" -> 64268); revenue = quantity * cents.
;   * Categories and customers are counted in an open-addressing hash table (FNV-1a, linear
;     probing, 64-byte entries, doubled when half full) keyed by the decoded field text.
;   * The dozen categories are put in byte order by an insertion sort; the top customer is a
;     linear scan (highest revenue, ties to the smaller name).
;
; Assembly notes: the C runtime provides fopen/fread/fclose, malloc/realloc/calloc/free and
; printf; parsing, number conversion, hashing and sorting are written here. Lines are printed
; with several printf calls so that no call needs more than the four register arguments.

%include "abi.inc"

CEXTERN fopen, fread, fclose, malloc, realloc, calloc, free, printf, fputs, perror, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif

FNV_OFFSET equ 2166136261
FNV_PRIME  equ 16777619
MAXF       equ 64                       ; most fields per record we accept

; Hash table entry (64 bytes; ptr = 0 marks an empty slot)
E_PTR   equ 0                           ; qword: key text
E_LEN   equ 8                           ; dword: key length
E_HASH  equ 12                          ; dword: FNV-1a hash
E_ROWS  equ 16                          ; qword: rows        (categories)
E_QTY   equ 24                          ; qword: quantity    (categories)
E_REV   equ 32                          ; qword: revenue in cents (categories and customers)
E_SHIFT equ 6
; Table header: { entries, mask (capacity - 1), used }
T_BASE  equ 0
T_MASK  equ 8
T_USED  equ 16

section RODATA
mode_rb:     db "rb", 0
fmt_rows:    db "rows=%lld", 10, 0
fmt_multi:   db "multiline=%lld", 10, 0
fmt_name:    db "%.*s|", 0
fmt_counts:  db "%lld|%lld|", 0
fmt_money:   db "%lld.%02lld", 10, 0
fmt_top:     db "top_customer=%.*s|", 0
err_quote:   db "csv: unterminated quoted field", 10, 0
err_fields:  db "csv: too many fields in a record", 10, 0
err_header:  db "csv: header lacks category/quantity/unit_price/customer/comment", 10, 0
err_short:   db "csv: record with too few fields", 10, 0
name_category: db "category"
name_quantity: db "quantity"
name_price:    db "unit_price"
name_customer: db "customer"
name_comment:  db "comment"

section .bss
alignb 8
fstart:     resq MAXF                   ; field k = bytes [fstart[k], fend[k])
fend:       resq MAXF
nfields:    resq 1
rd_ptr:     resq 1                      ; parser state: next raw byte, next decoded byte, end
wr_ptr:     resq 1
text_end:   resq 1
cats:       resq 3                      ; table headers
custs:      resq 3
col_cat:    resq 1                      ; column indices (0-based) found in the header
col_qty:    resq 1
col_price:  resq 1
col_cust:   resq 1
col_comm:   resq 1
max_col:    resq 1

section .text
global main

; die(ARG1 = message): print it to stderr and exit(1).
die:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    LOAD_STDERR r12
    mov  ARG1, rbx
    mov  ARG2, r12
    CCALL fputs
    mov  ARG1d, 1
    CCALL exit

; Register allocation in main:
;   read phase:  rbx path, r12 buffer, r13 bytes read, r14 FILE*, r15 capacity
;   record loop: r12 rows, r13 multiline, r14 quantity of the row, r15 revenue of the row
;   output:      rbx entry array / cursor, r12 count, r13 index, r14 best customer
main:
    FUNC_BEGIN 0
    mov  rax, ARG2
    mov  rbx, [rax + 8]

    ; ---- read the whole file -----------------------------------------------------------
    mov  ARG1, rbx
    lea  ARG2, [mode_rb]
    CCALL fopen
    test rax, rax
    jz   .open_failed
    mov  r14, rax
    mov  r15d, 1 << 20
    mov  ARG1, r15
    CCALL malloc
    mov  r12, rax
    xor  r13d, r13d
.read_more:
    lea  ARG1, [r12 + r13]
    mov  ARG2d, 1
    mov  ARG3, r15
    sub  ARG3, r13
    mov  ARG4, r14
    CCALL fread
    test rax, rax
    jz   .read_done
    add  r13, rax
    cmp  r13, r15
    jb   .read_more
    add  r15, r15
    mov  ARG1, r12
    mov  ARG2, r15
    CCALL realloc
    mov  r12, rax
    jmp  .read_more
.read_done:
    mov  ARG1, r14
    CCALL fclose
    mov  [rd_ptr], r12
    mov  [wr_ptr], r12
    add  r13, r12
    mov  [text_end], r13

    lea  ARG1, [cats]
    mov  ARG2d, 64
    call table_init
    lea  ARG1, [custs]
    mov  ARG2d, 4096
    call table_init

    ; ---- header: find the columns by name ------------------------------------------------
.header:
    mov  rax, [rd_ptr]
    cmp  rax, [text_end]
    jae  .bad_header
    call parse_record
    call blank_record
    jz   .header
    mov  qword [col_cat], -1
    mov  qword [col_qty], -1
    mov  qword [col_price], -1
    mov  qword [col_cust], -1
    mov  qword [col_comm], -1
    xor  ebx, ebx                       ; rbx = field index
.header_field:
    cmp  rbx, [nfields]
    jae  .header_done
    %macro MATCH_COLUMN 3               ; name, name length, variable
        lea  rcx, [%1]
        mov  edx, %2
        mov  rax, rbx
        call field_equals
        jnz  %%no
        mov  [%3], rbx
    %%no:
    %endmacro
    MATCH_COLUMN name_category, 8, col_cat
    MATCH_COLUMN name_quantity, 8, col_qty
    MATCH_COLUMN name_price, 10, col_price
    MATCH_COLUMN name_customer, 8, col_cust
    MATCH_COLUMN name_comment, 7, col_comm
    inc  rbx
    jmp  .header_field
.header_done:
    xor  eax, eax                       ; max_col = largest index; any -1 is an error
    lea  rcx, [col_cat]
    mov  edx, 5
.max_loop:
    mov  r8, [rcx]
    test r8, r8
    js   .bad_header
    cmp  r8, rax
    cmovg rax, r8
    add  rcx, 8
    dec  edx
    jnz  .max_loop
    mov  [max_col], rax

    ; ---- data records --------------------------------------------------------------------
    xor  r12d, r12d
    xor  r13d, r13d
.record:
    mov  rax, [rd_ptr]
    cmp  rax, [text_end]
    jae  .records_done
    call parse_record
    call blank_record
    jz   .record
    mov  rax, [max_col]
    lea  ARG1, [err_short]
    cmp  rax, [nfields]
    jae  .die
    inc  r12

    ; multiline: does the comment contain CR or LF?
    mov  rax, [col_comm]
    lea  rcx, [fstart]
    mov  rsi, [rcx + rax * 8]
    lea  rcx, [fend]
    mov  rdi, [rcx + rax * 8]
.scan_comment:
    cmp  rsi, rdi
    jae  .comment_done
    movzx eax, byte [rsi]
    inc  rsi
    cmp  eax, 10
    je   .is_multi
    cmp  eax, 13
    jne  .scan_comment
.is_multi:
    inc  r13
.comment_done:

    ; quantity and unit price (cents)
    mov  rax, [col_qty]
    call field_number                   ; (returns hundredths: a whole number times 100)
    xor  edx, edx
    mov  ecx, 100
    div  rcx
    mov  r14, rax
    mov  rax, [col_price]
    call field_number
    imul rax, r14
    mov  r15, rax                       ; revenue in cents

    ; category: rows, quantity, revenue
    mov  rax, [col_cat]
    lea  rcx, [fstart]
    mov  ARG2, [rcx + rax * 8]
    lea  rcx, [fend]
    mov  ARG3, [rcx + rax * 8]
    sub  ARG3, ARG2
    lea  ARG1, [cats]
    call table_find
    inc  qword [rax + E_ROWS]
    add  [rax + E_QTY], r14
    add  [rax + E_REV], r15

    ; customer: revenue
    mov  rax, [col_cust]
    lea  rcx, [fstart]
    mov  ARG2, [rcx + rax * 8]
    lea  rcx, [fend]
    mov  ARG3, [rcx + rax * 8]
    sub  ARG3, ARG2
    lea  ARG1, [custs]
    call table_find
    add  [rax + E_REV], r15
    jmp  .record

.records_done:
    PRINT_INT fmt_rows, r12
    PRINT_INT fmt_multi, r13

    ; ---- categories in byte order: collect the entries, insertion sort -------------------
    mov  ARG1, [cats + T_USED]
    shl  ARG1, 3
    add  ARG1, 8
    CCALL malloc
    mov  rbx, rax                       ; rbx = array of entry pointers
    xor  r12d, r12d                     ; r12 = how many
    mov  r14, [cats + T_BASE]
    mov  r15, [cats + T_MASK]
    inc  r15
    shl  r15, E_SHIFT
    add  r15, r14                       ; end of the entries
.collect:
    cmp  r14, r15
    jae  .sorted
    cmp  qword [r14 + E_PTR], 0
    je   .collect_next
    mov  r13, r12                       ; insert at r13, shifting larger names up
.shift:
    test r13, r13
    jz   .put
    mov  ARG1, r14
    mov  ARG2, [rbx + r13 * 8 - 8]
    call key_less
    test eax, eax
    jz   .put
    mov  rax, [rbx + r13 * 8 - 8]
    mov  [rbx + r13 * 8], rax
    dec  r13
    jmp  .shift
.put:
    mov  [rbx + r13 * 8], r14
    inc  r12
.collect_next:
    add  r14, 1 << E_SHIFT
    jmp  .collect
.sorted:
    xor  r13d, r13d
.print_cat:
    cmp  r13, r12
    jae  .top_customer
    mov  r14, [rbx + r13 * 8]
    lea  ARG1, [fmt_name]               ; "<category>|"
    mov  ARG2d, [r14 + E_LEN]
    mov  ARG3, [r14 + E_PTR]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_counts]             ; "<rows>|<quantity>|"
    mov  ARG2, [r14 + E_ROWS]
    mov  ARG3, [r14 + E_QTY]
    xor  eax, eax
    CCALL printf
    mov  ARG1, [r14 + E_REV]
    call print_money
    inc  r13
    jmp  .print_cat

    ; ---- top customer ----------------------------------------------------------------------
.top_customer:
    xor  r12d, r12d                     ; r12 = best entry so far
    mov  r14, [custs + T_BASE]
    mov  r15, [custs + T_MASK]
    inc  r15
    shl  r15, E_SHIFT
    add  r15, r14
.scan_cust:
    cmp  r14, r15
    jae  .print_top
    cmp  qword [r14 + E_PTR], 0
    je   .next_cust
    test r12, r12
    jz   .take
    mov  rax, [r14 + E_REV]
    cmp  rax, [r12 + E_REV]
    jg   .take
    jl   .next_cust
    mov  ARG1, r14                      ; equal revenue: smaller name wins
    mov  ARG2, r12
    call key_less
    test eax, eax
    jz   .next_cust
.take:
    mov  r12, r14
.next_cust:
    add  r14, 1 << E_SHIFT
    jmp  .scan_cust
.print_top:
    test r12, r12
    jz   .finished
    lea  ARG1, [fmt_top]
    mov  ARG2d, [r12 + E_LEN]
    mov  ARG3, [r12 + E_PTR]
    xor  eax, eax
    CCALL printf
    mov  ARG1, [r12 + E_REV]
    call print_money
.finished:
    xor  eax, eax
    FUNC_END

.bad_header:
    lea  ARG1, [err_header]
.die:
    call die
.open_failed:
    mov  ARG1, rbx
    CCALL perror
    mov  eax, 1
    FUNC_END

; parse_record - internal: decode one record at [rd_ptr] into fstart/fend/nfields, advancing
; rd_ptr past its line break and wr_ptr past its decoded bytes.
; Register use: rsi read, rdi write, r8 end, r9 field index, al current byte.
; Clobbers rax, rcx, rdx, rsi, rdi, r8, r9 (and ARG1 on error).
parse_record:
    mov  rsi, [rd_ptr]
    mov  rdi, [wr_ptr]
    mov  r8, [text_end]
    xor  r9d, r9d
.field:
    cmp  r9, MAXF
    jae  .too_many
    lea  rcx, [fstart]
    mov  [rcx + r9 * 8], rdi
    cmp  rsi, r8
    jae  .unquoted
    cmp  byte [rsi], '"'
    jne  .unquoted
    inc  rsi                            ; quoted part: everything up to the closing quote
.quoted:
    cmp  rsi, r8
    jae  .unterminated
    mov  al, [rsi]
    inc  rsi
    cmp  al, '"'
    jne  .q_store
    cmp  rsi, r8                        ; a quote: "" is a literal quote, otherwise the end
    jae  .unquoted
    cmp  byte [rsi], '"'
    jne  .unquoted
    inc  rsi
.q_store:
    mov  [rdi], al
    inc  rdi
    jmp  .quoted
.unquoted:                              ; plain text up to , CR LF or the end
    cmp  rsi, r8
    jae  .field_end
    mov  al, [rsi]
    cmp  al, ','
    je   .field_end
    cmp  al, 13
    je   .field_end
    cmp  al, 10
    je   .field_end
    mov  [rdi], al
    inc  rdi
    inc  rsi
    jmp  .unquoted
.field_end:
    lea  rcx, [fend]
    mov  [rcx + r9 * 8], rdi
    inc  r9
    cmp  rsi, r8
    jae  .done
    mov  al, [rsi]
    inc  rsi
    cmp  al, ','
    je   .field
    cmp  al, 13                         ; CR LF (or a lone CR / LF) ends the record
    jne  .done
    cmp  rsi, r8
    jae  .done
    cmp  byte [rsi], 10
    jne  .done
    inc  rsi
.done:
    mov  [rd_ptr], rsi
    mov  [wr_ptr], rdi
    mov  [nfields], r9
    ret
.unterminated:
    lea  ARG1, [err_quote]
    jmp  die
.too_many:
    lea  ARG1, [err_fields]
    jmp  die

; blank_record - internal: ZF = 1 if the record just parsed is one empty field (a blank line,
; which is skipped). Clobbers rax.
blank_record:
    cmp  qword [nfields], 1
    jne  .no
    mov  rax, [fend]
    cmp  rax, [fstart]
    ret                                 ; ZF from the compare: empty field
.no:
    or   eax, 1                         ; ZF = 0
    ret

; field_equals - internal: ZF = 1 if field rax equals the rdx bytes at rcx.
; Clobbers rax, rcx, rdx, rsi, rdi, r8.
field_equals:
    lea  r8, [fstart]
    mov  rsi, [r8 + rax * 8]
    lea  r8, [fend]
    mov  rdi, [r8 + rax * 8]
    sub  rdi, rsi                       ; field length
    cmp  rdi, rdx
    jne  .ret                           ; ZF = 0
    mov  rdi, rcx
    mov  rcx, rdx
    repe cmpsb                          ; ZF = 1 if all equal (or rcx = 0 with ZF from cmp)
.ret:
    ret

; field_number - internal: rax = value of field rax in cents: "123.45" -> 12345, "40" -> 4000.
; Digits only; anything else ends the number. Clobbers rcx, rdx, rsi, rdi.
field_number:
    lea  rcx, [fstart]
    mov  rsi, [rcx + rax * 8]
    lea  rcx, [fend]
    mov  rdi, [rcx + rax * 8]
    xor  eax, eax
.int_digit:
    cmp  rsi, rdi
    jae  .scale2
    movzx ecx, byte [rsi]
    sub  ecx, '0'
    cmp  ecx, 9
    ja   .fraction
    imul rax, rax, 10
    add  rax, rcx
    inc  rsi
    jmp  .int_digit
.fraction:
    imul rax, rax, 100
    cmp  byte [rsi], '.'
    jne  .ret
    inc  rsi
    mov  edx, 10                        ; weight of the next fractional digit (in cents)
.frac_digit:
    test edx, edx
    jz   .ret
    cmp  rsi, rdi
    jae  .ret
    movzx ecx, byte [rsi]
    sub  ecx, '0'
    cmp  ecx, 9
    ja   .ret
    imul ecx, edx
    add  rax, rcx
    inc  rsi
    imul edx, edx, 0xCCCD               ; weight / 10 (10 -> 1 -> 0): (w * 52429) >> 19
    shr  edx, 19
    jmp  .frac_digit
.scale2:
    imul rax, rax, 100
.ret:
    ret

; key_less - internal: eax = 1 if entry ARG1's key sorts before entry ARG2's (byte order, a
; prefix first), else 0. Clobbers rcx, rdx, rsi, rdi, r8, r9, r10.
key_less:
    mov  r9, ARG1                       ; (the ARG registers overlap rsi/rdi/rcx/rdx)
    mov  r10, ARG2
    mov  rsi, [r9 + E_PTR]
    mov  edx, [r9 + E_LEN]
    mov  rdi, [r10 + E_PTR]
    mov  r8d, [r10 + E_LEN]
    mov  ecx, edx
    cmp  ecx, r8d
    cmova ecx, r8d                      ; compare the common prefix
    test ecx, ecx
    jz   .by_length
    repe cmpsb
    je   .by_length
    setb al                             ; first difference: unsigned byte compare
    movzx eax, al
    ret
.by_length:
    xor  eax, eax
    cmp  edx, r8d
    setb al
    ret

; print_money(ARG1 = cents): printf("%lld.%02lld\n", cents / 100, cents % 100).
print_money:
    FUNC_BEGIN 0
    mov  rax, ARG1
    cqo
    mov  ecx, 100
    idiv rcx
    mov  ARG3, rdx
    mov  ARG2, rax
    lea  ARG1, [fmt_money]
    xor  eax, eax
    CCALL printf
    FUNC_END

; table_init(ARG1 = table header, ARG2 = capacity, a power of two): calloc the entries.
table_init:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  ARG1, r12
    mov  ARG2d, 1 << E_SHIFT
    CCALL calloc
    mov  [rbx + T_BASE], rax
    lea  rax, [r12 - 1]
    mov  [rbx + T_MASK], rax
    mov  qword [rbx + T_USED], 0
    FUNC_END

; table_find(ARG1 = table header, ARG2 = key pointer, ARG3 = key length) -> rax = entry.
; Inserts the key with zeroed counters if it is new; doubles the table when it would be more
; than half full.
; Register allocation: rbx table header, r12 key, r13 length, r14d hash, r15 entry.
table_find:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  r14d, FNV_OFFSET               ; FNV-1a over the key
    xor  ecx, ecx
.hash:
    cmp  rcx, r13
    jae  .hashed
    movzx eax, byte [r12 + rcx]
    xor  r14d, eax
    imul r14d, r14d, FNV_PRIME
    inc  rcx
    jmp  .hash
.hashed:
    call .probe
    cmp  qword [r15 + E_PTR], 0
    jne  .found
    mov  rax, [rbx + T_USED]            ; new key: grow first if 2 * (used + 1) > capacity
    lea  rax, [rax * 2 + 2]
    mov  rcx, [rbx + T_MASK]
    inc  rcx
    cmp  rax, rcx
    jbe  .insert
    mov  ARG1, rbx
    call table_grow
    call .probe
.insert:
    mov  [r15 + E_PTR], r12
    mov  [r15 + E_LEN], r13d
    mov  [r15 + E_HASH], r14d
    inc  qword [rbx + T_USED]
.found:
    mov  rax, r15
    FUNC_END

; (local) linear probing: r15 = the entry holding the key, or the empty entry where it goes.
.probe:
    mov  r8, [rbx + T_BASE]
    mov  r9, [rbx + T_MASK]
    mov  r10d, r14d
.slot:
    and  r10, r9
    mov  r15, r10
    shl  r15, E_SHIFT
    add  r15, r8
    mov  rsi, [r15 + E_PTR]
    test rsi, rsi
    jz   .probe_done
    cmp  [r15 + E_HASH], r14d
    jne  .next_slot
    cmp  [r15 + E_LEN], r13d
    jne  .next_slot
    mov  rdi, r12
    mov  rcx, r13
    repe cmpsb
    je   .probe_done
.next_slot:
    inc  r10
    jmp  .slot
.probe_done:
    ret

; table_grow(ARG1 = table header): move every entry into a table twice the size.
; Register allocation: rbx header, r12 old entries, r13 old end, r14 new entries, r15 new mask.
table_grow:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, [rbx + T_BASE]
    mov  r13, [rbx + T_MASK]
    inc  r13
    lea  r15, [r13 * 2 - 1]             ; new mask
    mov  ARG1, r13
    add  ARG1, ARG1
    mov  ARG2d, 1 << E_SHIFT
    CCALL calloc
    mov  r14, rax
    shl  r13, E_SHIFT
    add  r13, r12
    mov  rsi, r12
.move:
    cmp  rsi, r13
    jae  .moved
    cmp  qword [rsi + E_PTR], 0
    je   .move_next
    mov  eax, [rsi + E_HASH]
.find_free:
    and  rax, r15
    mov  rdi, rax
    shl  rdi, E_SHIFT
    add  rdi, r14
    cmp  qword [rdi + E_PTR], 0
    je   .copy
    inc  rax
    jmp  .find_free
.copy:
    mov  ecx, 1 << E_SHIFT
    push rsi
    rep  movsb
    pop  rsi
.move_next:
    add  rsi, 1 << E_SHIFT
    jmp  .move
.moved:
    mov  ARG1, r12
    CCALL free
    mov  [rbx + T_BASE], r14
    mov  [rbx + T_MASK], r15
    FUNC_END
