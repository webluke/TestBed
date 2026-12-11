; Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
;
; Approach:
;   * Read the whole file into one malloc'ed buffer with a NUL after it. The NUL ends every
;     scan (it is not whitespace, a digit, a quote or a valid string byte), so the parser needs
;     no separate bounds checks.
;   * A recursive-descent parser for all of RFC 8259 (objects, arrays, strings with every
;     escape, numbers, true/false/null), written in the streaming style the spec allows: it
;     does not build a tree, it calls the aggregation as values complete. Each value is parsed
;     with a CONTEXT number that says what it is in the document: the root, the "records"
;     array, a record, its "score", a tag, ... A member's context comes from a small table of
;     (parent context, key) -> child context; any other key gives OTHER, whose whole subtree is
;     still parsed and validated but ignored.
;   * Strings are decoded IN PLACE: a write pointer (r14) trails the read pointer (r12);
;     escapes are resolved, \uXXXX becomes UTF-8 and a surrogate pair one 4-byte code point
;     (an unpaired surrogate becomes U+FFFD, so the output is always valid UTF-8).
;     A decoded string is never longer than its source, so it never overwrites unread input,
;     and every decoded string stays valid as (pointer, length) until the end.
;   * Numbers are checked against the JSON grammar here, then converted by the C runtime's
;     strtod (the only C call in the parser besides memory and the hash table's calloc).
;   * Distinct tags and per-city counts use an open-addressing hash table (FNV-1a, linear
;     probing). Code points in UTF-8 = bytes that are not continuation bytes (10xxxxxx).
;   * Selected records (active, score >= 90) are kept in a growable array, ordered by a
;     bottom-up merge sort (score descending, id ascending) and written with fputs/fwrite;
;     numbers as "%.17g" (round-trip exact), strings escaping only " \ and control bytes.
;
; Assembly notes: the C runtime provides fopen/fread/fwrite/fclose, malloc/realloc/calloc,
; strtod and printf/fprintf. The parser keeps its state in callee-saved registers for the
; whole parse: r12 read pointer, r13 end of input, r14 write pointer of the string pool.
; parse_value therefore has its own short prologue that saves only rbx/rbp (FUNC_BEGIN would
; restore r12-r14 on return and undo the parse).

%include "abi.inc"

CEXTERN fopen, fread, fwrite, fclose, fputs, fputc, fprintf, printf, malloc, realloc, calloc
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif
CEXTERN strtod, perror, exit

FNV_OFFSET equ 2166136261
FNV_PRIME  equ 16777619

; Contexts
C_OTHER   equ 0
C_ROOT    equ 1
C_RECORDS equ 2                         ; root.records
C_RECORD  equ 3                         ; root.records[i]
C_TAGS    equ 4                         ; record.tags
C_TAG     equ 5                         ; record.tags[j]
C_ADDRESS equ 6                         ; record.address
C_ID      equ 7
C_NAME    equ 8
C_ACTIVE  equ 9
C_SCORE   equ 10
C_NOTES   equ 11
C_CITY    equ 12                        ; record.address.city

; Hash table entry (32 bytes; ptr = 0 marks an empty slot) and table header
E_PTR   equ 0
E_LEN   equ 8
E_HASH  equ 12
E_COUNT equ 16
E_SHIFT equ 5
T_BASE  equ 0
T_MASK  equ 8
T_USED  equ 16

; Selected record (48 bytes)
P_SCORE    equ 0                        ; double
P_ID       equ 8                        ; double
P_NAME     equ 16                       ; pointer, length
P_NAME_LEN equ 24
P_CITY     equ 32
P_CITY_LEN equ 40
P_SIZE     equ 48

section RODATA
mode_rb:     db "rb", 0
mode_wb:     db "wb", 0
lit_true:    db "true"
lit_false:   db "false"
lit_null:    db "null"
fmt_records: db "records=%lld", 10, 0
fmt_active:  db "active=%lld", 10, 0
fmt_sum:     db "score_sum=%.2f", 10, 0
fmt_tags:    db "unique_tags=%lld", 10, 0
fmt_cps:     db "note_codepoints=%lld", 10, 0
fmt_city:    db "city=%.*s %lld", 10, 0
fmt_g17:     db "%.17g", 0
fmt_u00:     db "\u%04x", 0
out_open:    db "[", 0
out_close:   db "]", 0
out_comma:   db ",", 0
out_id:      db '{"id":', 0
out_name:    db ',"name":', 0
out_city:    db ',"city":', 0
out_score:   db ',"score":', 0
out_end:     db "}", 0
esc_quote:   db '\"', 0
esc_bslash:  db "\\", 0
ninety:      dq 90.0
err_syntax:  db "json: syntax error", 10, 0
err_string:  db "json: invalid string", 10, 0
err_number:  db "json: invalid number", 10, 0
err_trail:   db "json: unexpected data after the JSON value", 10, 0

; (parent context, child context, key length, key) for every member that matters; 0 ends it.
key_map:     db C_ROOT, C_RECORDS, 7, "records"
             db C_RECORD, C_ID, 2, "id"
             db C_RECORD, C_NAME, 4, "name"
             db C_RECORD, C_ACTIVE, 6, "active"
             db C_RECORD, C_SCORE, 5, "score"
             db C_RECORD, C_TAGS, 4, "tags"
             db C_RECORD, C_NOTES, 5, "notes"
             db C_RECORD, C_ADDRESS, 7, "address"
             db C_ADDRESS, C_CITY, 4, "city"
             db 0

section .bss
alignb 8
tags:        resq 3                     ; hash tables (headers)
cities:      resq 3
n_records:   resq 1
n_active:    resq 1
score_sum:   resq 1                     ; double
codepoints:  resq 1
rec:         resb P_SIZE                ; the record being parsed
rec_active:  resq 1
picked:      resq 1                     ; array of selected records
n_picked:    resq 1
cap_picked:  resq 1
top:         resq 5                     ; best cities, best first
out_file:    resq 1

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
;   read phase: rbx argv (also kept in argv_l), r12 buffer, r13 bytes read, r14 FILE*,
;               r15 capacity
;   parse:      r12 read pointer, r13 end of input, r14 string-pool write pointer
;   afterwards: r12 pointer array, r13 count, r14 index, r15 entry, rbx scratch
%define n_top   qword [rsp + LOCALS]      ; number of entries in top[]
%define argv_l  qword [rsp + LOCALS + 8]
main:
    FUNC_BEGIN 16
    mov  argv_l, ARG2
    mov  rbx, ARG2

    ; ---- read the whole file, NUL-terminated -------------------------------------------
    mov  ARG1, [rbx + 8]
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
    dec  ARG3                           ; room for the NUL
    mov  ARG4, r14
    CCALL fread
    test rax, rax
    jz   .read_done
    add  r13, rax
    lea  rax, [r13 + 1]
    cmp  rax, r15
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
    add  r13, r12                       ; r13 = end of input
    mov  byte [r13], 0
    mov  r14, r12                       ; string pool: decoded in place

    lea  ARG1, [tags]
    mov  ARG2d, 256
    call table_init
    lea  ARG1, [cities]
    mov  ARG2d, 256
    call table_init

    ; ---- parse -----------------------------------------------------------------------------
    mov  ecx, C_ROOT
    call parse_value
    call skip_ws
    lea  ARG1, [err_trail]
    cmp  r12, r13
    jne  .die

    ; ---- top 5 cities: bounded insertion sort (count desc, name asc) ------------------------
    xor  r13d, r13d                     ; entries in top[]
    mov  r14, [cities + T_BASE]
    mov  r15, [cities + T_MASK]
    inc  r15
    shl  r15, E_SHIFT
    add  r15, r14
    lea  r12, [top]
.city_entry:
    cmp  r14, r15
    jae  .cities_done
    cmp  qword [r14 + E_PTR], 0
    je   .city_next
    mov  rbx, r13                       ; insertion position
    cmp  r13, 5
    jb   .city_room
    mov  ARG1, r14                      ; full: must beat 5th place
    mov  ARG2, [r12 + 4 * 8]
    call city_before
    test eax, eax
    jz   .city_next
    mov  ebx, 4
    jmp  .city_shift
.city_room:
    inc  r13
.city_shift:
    test rbx, rbx
    jz   .city_put
    mov  ARG1, r14
    mov  ARG2, [r12 + rbx * 8 - 8]
    call city_before
    test eax, eax
    jz   .city_put
    mov  rax, [r12 + rbx * 8 - 8]
    mov  [r12 + rbx * 8], rax
    dec  rbx
    jmp  .city_shift
.city_put:
    mov  [r12 + rbx * 8], r14
.city_next:
    add  r14, 1 << E_SHIFT
    jmp  .city_entry
.cities_done:
    mov  n_top, r13

    ; ---- sort the selected records -----------------------------------------------------------
    mov  r13, [n_picked]
    lea  ARG1, [r13 * 8 + 8]
    CCALL malloc
    mov  r12, rax                       ; r12 = pointers to the selected records
    xor  ecx, ecx
    mov  rax, [picked]
.fill_ptrs:
    cmp  rcx, r13
    jae  .filled
    mov  [r12 + rcx * 8], rax
    add  rax, P_SIZE
    inc  rcx
    jmp  .fill_ptrs
.filled:
    mov  ARG1, r12
    mov  ARG2, r13
    call merge_sort
    mov  r12, rax                       ; (the sorted array may be the scratch copy)

    ; ---- write the output file ----------------------------------------------------------------
    mov  rbx, argv_l
    mov  ARG1, [rbx + 16]
    lea  ARG2, [mode_wb]
    CCALL fopen
    test rax, rax
    jz   .open_out_failed
    mov  [out_file], rax
    lea  ARG1, [out_open]
    call put
    xor  r14d, r14d
.write_rec:
    cmp  r14, r13
    jae  .written
    mov  r15, [r12 + r14 * 8]
    test r14, r14
    jz   .no_comma
    lea  ARG1, [out_comma]
    call put
.no_comma:
    lea  ARG1, [out_id]
    call put
    mov  rax, [r15 + P_ID]
    call put_number
    lea  ARG1, [out_name]
    call put
    mov  ARG1, [r15 + P_NAME]
    mov  ARG2, [r15 + P_NAME_LEN]
    call put_string
    lea  ARG1, [out_city]
    call put
    mov  ARG1, [r15 + P_CITY]
    mov  ARG2, [r15 + P_CITY_LEN]
    call put_string
    lea  ARG1, [out_score]
    call put
    mov  rax, [r15 + P_SCORE]
    call put_number
    lea  ARG1, [out_end]
    call put
    inc  r14
    jmp  .write_rec
.written:
    lea  ARG1, [out_close]
    call put
    mov  ARG1, [out_file]
    CCALL fclose

    ; ---- stdout ------------------------------------------------------------------------------
    PRINT_INT fmt_records, [n_records]
    PRINT_INT fmt_active, [n_active]
    PRINT_F64 fmt_sum, [score_sum]
    PRINT_INT fmt_tags, [tags + T_USED]
    PRINT_INT fmt_cps, [codepoints]
    lea  r12, [top]
    xor  r14d, r14d
.city_line:
    cmp  r14, n_top
    jae  .finished
    mov  r15, [r12 + r14 * 8]
    lea  ARG1, [fmt_city]
    mov  ARG2d, [r15 + E_LEN]
    mov  ARG3, [r15 + E_PTR]
    mov  ARG4, [r15 + E_COUNT]
    xor  eax, eax
    CCALL printf
    inc  r14
    jmp  .city_line
.finished:
    xor  eax, eax
    FUNC_END

.die:
    call die
.open_out_failed:
    mov  ARG1, [rbx + 16]
    jmp  .perror
.open_failed:
    mov  ARG1, [rbx + 8]
.perror:
    CCALL perror
    mov  eax, 1
    FUNC_END

; ================================ parser =====================================================

; skip_ws - internal: advance r12 past spaces, tabs, CR and LF. Clobbers eax.
skip_ws:
    movzx eax, byte [r12]
    cmp  eax, ' '
    je   .skip
    cmp  eax, 10
    je   .skip
    cmp  eax, 13
    je   .skip
    cmp  eax, 9
    jne  .done
.skip:
    inc  r12
    jmp  skip_ws
.done:
    ret

; parse_value(ecx = context): parse one JSON value at r12 (after optional whitespace) and
; feed it to the aggregation. Recursive. Saves rbx (context) and rbp (child context) only.
parse_value:
    push rbx
    push rbp
    sub  rsp, 40                        ; shadow space + alignment for C calls
    mov  ebx, ecx
    call skip_ws
    cmp  eax, '{'
    je   .object
    cmp  eax, '['
    je   .array
    cmp  eax, '"'
    je   .string
    cmp  eax, 't'
    je   .true
    cmp  eax, 'f'
    je   .false
    cmp  eax, 'n'
    je   .null
    cmp  eax, '-'
    je   .number
    sub  eax, '0'
    cmp  eax, 9
    jbe  .number
.syntax:
    lea  ARG1, [err_syntax]
    call die

    ; ---- object: { "key" : value , ... } ----------------------------------------------------
.object:
    inc  r12
    cmp  ebx, C_RECORD
    jne  .members
    call record_begin
.members:
    call skip_ws
    cmp  eax, '}'
    je   .object_end
.member:
    call skip_ws
    cmp  eax, '"'
    jne  .syntax
    call parse_string                   ; rax = key, rdx = length
    call child_context
    mov  ebp, eax
    call skip_ws
    cmp  eax, ':'
    jne  .syntax
    inc  r12
    mov  ecx, ebp
    call parse_value
    call skip_ws
    inc  r12
    cmp  eax, ','
    je   .member
    cmp  eax, '}'
    jne  .syntax
    dec  r12
.object_end:
    inc  r12
    cmp  ebx, C_RECORD
    jne  .return
    call record_end
    jmp  .return

    ; ---- array: [ value , ... ] ---------------------------------------------------------------
.array:
    inc  r12
    mov  ebp, C_OTHER                   ; element context
    cmp  ebx, C_RECORDS
    jne  .not_records
    mov  ebp, C_RECORD
.not_records:
    cmp  ebx, C_TAGS
    jne  .elements
    mov  ebp, C_TAG
.elements:
    call skip_ws
    cmp  eax, ']'
    je   .array_end
.element:
    mov  ecx, ebp
    call parse_value
    call skip_ws
    inc  r12
    cmp  eax, ','
    je   .element
    cmp  eax, ']'
    jne  .syntax
    jmp  .return
.array_end:
    inc  r12
    jmp  .return

    ; ---- scalars ---------------------------------------------------------------------------------
.string:
    call parse_string                   ; rax = text, rdx = length
    cmp  ebx, C_NAME
    je   .name
    cmp  ebx, C_CITY
    je   .city
    cmp  ebx, C_TAG
    je   .tag
    cmp  ebx, C_NOTES
    jne  .return
    xor  ecx, ecx                       ; notes: count bytes that are not 10xxxxxx
.cp_byte:
    test rdx, rdx
    jz   .cp_done
    movzx r8d, byte [rax]
    and  r8d, 0xC0
    cmp  r8d, 0x80
    je   .cp_cont
    inc  rcx
.cp_cont:
    inc  rax
    dec  rdx
    jmp  .cp_byte
.cp_done:
    add  [codepoints], rcx
    jmp  .return
.name:
    mov  [rec + P_NAME], rax
    mov  [rec + P_NAME_LEN], rdx
    jmp  .return
.city:
    mov  [rec + P_CITY], rax
    mov  [rec + P_CITY_LEN], rdx
    jmp  .return
.tag:
    lea  ARG1, [tags]
    mov  ARG3, rdx
    mov  ARG2, rax
    call table_find
    jmp  .return

.true:
    lea  rcx, [lit_true]
    mov  edx, 4
    call literal
    cmp  ebx, C_ACTIVE
    jne  .return
    mov  qword [rec_active], 1
    jmp  .return
.false:
    lea  rcx, [lit_false]
    mov  edx, 5
    call literal
    jmp  .return
.null:
    lea  rcx, [lit_null]
    mov  edx, 4
    call literal
    jmp  .return

.number:
    call parse_number                   ; xmm0 = value
    cmp  ebx, C_ID
    jne  .not_id
    movsd [rec + P_ID], xmm0
.not_id:
    cmp  ebx, C_SCORE
    jne  .return
    movsd [rec + P_SCORE], xmm0

.return:
    add  rsp, 40
    pop  rbp
    pop  rbx
    ret

; literal - internal: the rdx bytes at rcx must follow at r12; consume them. Clobbers eax,
; rcx, rdx.
literal:
    mov  al, [rcx]
    cmp  [r12], al
    jne  .bad
    inc  rcx
    inc  r12
    dec  edx
    jnz  literal
    ret
.bad:
    lea  ARG1, [err_syntax]
    jmp  die

; child_context - internal: eax = the context of member key (rax, rdx) inside an object of
; context ebx, from key_map; C_OTHER if not listed. Clobbers rcx, rsi, rdi, r8, r9.
child_context:
    mov  r9, rax
    xor  eax, eax                       ; C_OTHER
    test ebx, ebx
    jz   .done                          ; inside an ignored subtree everything is ignored
    lea  r8, [key_map]
.entry:
    movzx ecx, byte [r8]                ; parent
    test ecx, ecx
    jz   .done
    movzx esi, byte [r8 + 2]            ; key length
    cmp  ecx, ebx
    jne  .next
    cmp  rsi, rdx
    jne  .next
    mov  ecx, esi
    lea  rsi, [r8 + 3]
    mov  rdi, r9
    repe cmpsb
    jne  .next_reload
    movzx eax, byte [r8 + 1]
    ret
.next_reload:
    movzx esi, byte [r8 + 2]
.next:
    lea  r8, [r8 + rsi + 3]
    jmp  .entry
.done:
    ret

; parse_string - internal: decode the string whose opening quote is at r12 into the pool at
; r14. Returns rax = start, rdx = length. Clobbers rcx, r8, r9.
parse_string:
    inc  r12
    mov  r9, r14                        ; start of the decoded text
.byte:
    movzx eax, byte [r12]
    cmp  eax, '"'
    je   .end
    cmp  eax, '\'
    je   .escape
    cmp  eax, 0x20                      ; raw control characters (and the final NUL) are errors
    jb   .bad
    mov  [r14], al
    inc  r12
    inc  r14
    jmp  .byte
.end:
    inc  r12
    mov  rax, r9
    mov  rdx, r14
    sub  rdx, r9
    ret
.escape:
    movzx eax, byte [r12 + 1]
    add  r12, 2
    mov  ecx, '"'
    cmp  eax, '"'
    je   .put
    mov  ecx, '\'
    cmp  eax, '\'
    je   .put
    mov  ecx, '/'
    cmp  eax, '/'
    je   .put
    mov  ecx, 8
    cmp  eax, 'b'
    je   .put
    mov  ecx, 12
    cmp  eax, 'f'
    je   .put
    mov  ecx, 10
    cmp  eax, 'n'
    je   .put
    mov  ecx, 13
    cmp  eax, 'r'
    je   .put
    mov  ecx, 9
    cmp  eax, 't'
    je   .put
    cmp  eax, 'u'
    jne  .bad
    call hex4                           ; ecx = code unit
    mov  eax, ecx
    and  eax, 0xFC00
    cmp  eax, 0xD800                    ; high surrogate: is a low one next?
    jne  .utf8
    cmp  word [r12], '\u'
    jne  .utf8
    mov  r8d, ecx
    add  r12, 2
    call hex4
    mov  eax, ecx
    and  eax, 0xFC00
    cmp  eax, 0xDC00
    je   .pair
    sub  r12, 6                         ; not a low surrogate: decode it on its own later
    mov  ecx, r8d
    jmp  .utf8
.pair:
    sub  r8d, 0xD800                    ; cp = 0x10000 + (hi - 0xD800) << 10 + (lo - 0xDC00)
    shl  r8d, 10
    lea  ecx, [r8 + rcx - 0xDC00 + 0x10000]
.utf8:
    mov  eax, ecx                       ; an unpaired surrogate is not a character:
    and  eax, 0xF800                    ; it becomes U+FFFD (the replacement character)
    cmp  eax, 0xD800
    jne  .encode
    mov  ecx, 0xFFFD
.encode:
    cmp  ecx, 0x80
    jb   .put
    cmp  ecx, 0x800
    jb   .two
    cmp  ecx, 0x10000
    jb   .three
    mov  eax, ecx                       ; 11110xxx 10xxxxxx 10xxxxxx 10xxxxxx
    shr  eax, 18
    or   eax, 0xF0
    mov  [r14], al
    inc  r14
    mov  eax, ecx
    shr  eax, 12
    and  eax, 0x3F
    or   eax, 0x80
    mov  [r14], al
    inc  r14
    jmp  .last2
.three:                                 ; 1110xxxx 10xxxxxx 10xxxxxx
    mov  eax, ecx
    shr  eax, 12
    or   eax, 0xE0
    mov  [r14], al
    inc  r14
.last2:
    mov  eax, ecx
    shr  eax, 6
    and  eax, 0x3F
    or   eax, 0x80
    mov  [r14], al
    inc  r14
    jmp  .last1
.two:                                   ; 110xxxxx 10xxxxxx
    mov  eax, ecx
    shr  eax, 6
    or   eax, 0xC0
    mov  [r14], al
    inc  r14
.last1:
    and  ecx, 0x3F
    or   ecx, 0x80
.put:
    mov  [r14], cl
    inc  r14
    jmp  .byte
.bad:
    lea  ARG1, [err_string]
    jmp  die

; hex4 - internal: ecx = value of the 4 hex digits at r12, which are consumed. Clobbers eax.
hex4:
    xor  ecx, ecx
    mov  eax, 4
    push rax
.digit:
    movzx eax, byte [r12]
    sub  eax, '0'
    cmp  eax, 9
    jbe  .add
    or   eax, 0x20                      ; 'A'..'F' -> 'a'..'f' (relative to '0')
    sub  eax, 'a' - '0'
    cmp  eax, 5
    ja   .bad
    add  eax, 10
.add:
    shl  ecx, 4
    or   ecx, eax
    inc  r12
    dec  qword [rsp]
    jnz  .digit
    pop  rax
    ret
.bad:
    pop  rax
    lea  ARG1, [err_string]
    jmp  die

; parse_number - internal: check the JSON number grammar at r12, consume it and return its
; value in xmm0 (converted by strtod). Called from parse_value's body.
parse_number:
    sub  rsp, 40                        ; aligned for the strtod call
    mov  [rsp + 32], r12                ; start
    cmp  byte [r12], '-'
    jne  .int
    inc  r12
.int:
    movzx eax, byte [r12]
    cmp  eax, '0'
    jne  .int_digits
    inc  r12                            ; a leading 0 stands alone
    jmp  .frac
.int_digits:
    call digits                         ; at least one
.frac:
    cmp  byte [r12], '.'
    jne  .exp
    inc  r12
    call digits
.exp:
    movzx eax, byte [r12]
    or   eax, 0x20
    cmp  eax, 'e'
    jne  .convert
    inc  r12
    movzx eax, byte [r12]
    cmp  eax, '+'
    je   .sign
    cmp  eax, '-'
    jne  .exp_digits
.sign:
    inc  r12
.exp_digits:
    call digits
.convert:
    mov  ARG1, [rsp + 32]
    xor  ARG2d, ARG2d
    CCALL strtod
    add  rsp, 40
    ret

; digits - internal: consume one or more decimal digits at r12 (fail if there is none).
; Clobbers eax.
digits:
    movzx eax, byte [r12]
    sub  eax, '0'
    cmp  eax, 9
    ja   .none
.more:
    inc  r12
    movzx eax, byte [r12]
    sub  eax, '0'
    cmp  eax, 9
    jbe  .more
    ret
.none:
    lea  ARG1, [err_number]
    jmp  die

; ================================ aggregation ================================================

; record_begin - internal: a new record starts; forget the previous one's fields.
record_begin:
    xor  eax, eax
    mov  [rec + P_SCORE], rax
    mov  [rec + P_ID], rax
    mov  [rec + P_NAME], rax
    mov  [rec + P_NAME_LEN], rax
    mov  [rec + P_CITY], rax
    mov  [rec + P_CITY_LEN], rax
    mov  [rec_active], rax
    ret

; record_end: count the record that just ended. Called from parse_value's body.
record_end:
    FUNC_BEGIN 0
    inc  qword [n_records]
    movsd xmm0, [score_sum]
    addsd xmm0, [rec + P_SCORE]
    movsd [score_sum], xmm0
    cmp  qword [rec + P_CITY], 0
    je   .no_city
    lea  ARG1, [cities]
    mov  ARG2, [rec + P_CITY]
    mov  ARG3, [rec + P_CITY_LEN]
    call table_find
    inc  qword [rax + E_COUNT]
.no_city:
    cmp  qword [rec_active], 0
    je   .done
    inc  qword [n_active]
    movsd xmm0, [rec + P_SCORE]
    ucomisd xmm0, [ninety]
    jb   .done                          ; score < 90 (or NaN)
    mov  rax, [n_picked]                ; append a copy of rec to picked[]
    cmp  rax, [cap_picked]
    jb   .room
    lea  rbx, [rax * 2 + 64]
    mov  [cap_picked], rbx
    imul ARG2, rbx, P_SIZE
    mov  ARG1, [picked]
    CCALL realloc
    mov  [picked], rax
.room:
    mov  rax, [n_picked]
    imul rdi, rax, P_SIZE
    add  rdi, [picked]
    lea  rsi, [rec]
    mov  ecx, P_SIZE
    rep  movsb
    inc  qword [n_picked]
.done:
    FUNC_END

; city_before - internal: eax = 1 if city entry ARG1 ranks before ARG2: higher count first,
; then the name in byte order. Clobbers rcx, rdx, rsi, rdi, r8, r9, r10.
city_before:
    mov  r9, ARG1                       ; (the ARG registers overlap rsi/rdi/rcx/rdx)
    mov  r10, ARG2
    xor  eax, eax
    mov  rcx, [r9 + E_COUNT]
    cmp  rcx, [r10 + E_COUNT]
    jg   .yes
    jl   .ret
    mov  rsi, [r9 + E_PTR]
    mov  edx, [r9 + E_LEN]
    mov  rdi, [r10 + E_PTR]
    mov  r8d, [r10 + E_LEN]
    mov  ecx, edx
    cmp  ecx, r8d
    cmova ecx, r8d
    test ecx, ecx
    jz   .by_length
    repe cmpsb
    je   .by_length
    setb al
    ret
.by_length:
    cmp  edx, r8d
    setb al
    ret
.yes:
    mov  eax, 1
.ret:
    ret

; rec_before - internal: eax = 1 if selected record rsi sorts before rdi (score descending,
; then id ascending). Clobbers xmm0.
rec_before:
    xor  eax, eax
    movsd xmm0, [rsi + P_SCORE]
    ucomisd xmm0, [rdi + P_SCORE]
    ja   .yes
    jb   .ret
    movsd xmm0, [rdi + P_ID]
    ucomisd xmm0, [rsi + P_ID]          ; id(rsi) < id(rdi)
    jbe  .ret
.yes:
    mov  eax, 1
.ret:
    ret

; merge_sort(ARG1 = array of record pointers, ARG2 = count) -> rax = the sorted array (the
; input or a scratch copy). Bottom-up: runs of width 1, 2, 4, ... are merged pairwise into the
; other buffer, which then becomes the source. Stable: on a tie the left run's element goes
; first.
; Register allocation: rbx source, r12 destination, r13 count, r14 width, r15 run start;
; merge loop: r8 left, r9 left end, r10 right, r11 right end, rcx output index.
merge_sort:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r13, ARG2
    lea  ARG1, [r13 * 8 + 8]
    CCALL malloc
    mov  r12, rax
    mov  r14d, 1
.pass:
    cmp  r14, r13
    jae  .sorted
    xor  r15d, r15d
.run:
    cmp  r15, r13
    jae  .pass_done
    mov  r8, r15                        ; left = [r15, min(r15 + w, n))
    lea  r9, [r15 + r14]
    cmp  r9, r13
    cmova r9, r13
    mov  r10, r9                        ; right = [r9, min(r15 + 2w, n))
    lea  r11, [r9 + r14]
    cmp  r11, r13
    cmova r11, r13
    mov  rcx, r15
.merge:
    cmp  r8, r9
    jae  .take_right
    cmp  r10, r11
    jae  .take_left
    mov  rsi, [rbx + r10 * 8]           ; right strictly before left?
    mov  rdi, [rbx + r8 * 8]
    call rec_before
    test eax, eax
    jnz  .take_right
.take_left:
    cmp  r8, r9
    jae  .run_done
    mov  rax, [rbx + r8 * 8]
    mov  [r12 + rcx * 8], rax
    inc  r8
    inc  rcx
    jmp  .merge
.take_right:
    cmp  r10, r11
    jae  .run_done
    mov  rax, [rbx + r10 * 8]
    mov  [r12 + rcx * 8], rax
    inc  r10
    inc  rcx
    jmp  .merge
.run_done:
    lea  r15, [r15 + r14 * 2]
    jmp  .run
.pass_done:
    xchg rbx, r12                       ; the merged runs are the next pass's input
    add  r14, r14
    jmp  .pass
.sorted:
    mov  rax, rbx
    FUNC_END

; ================================ output =====================================================

; put(ARG1 = C string): fputs it to the output file.
put:
    FUNC_BEGIN 0
    mov  ARG2, [out_file]
    CCALL fputs
    FUNC_END

; put_number(rax = double bits): fprintf(out, "%.17g", value).
put_number:
    FUNC_BEGIN 0
    mov  ARG1, [out_file]
    lea  ARG2, [fmt_g17]
%ifidn __OUTPUT_FORMAT__, win64
    mov  ARG3, rax                      ; Windows varargs: the double in r8 and xmm2
    movq xmm2, rax
%else
    movq xmm0, rax                      ; System V: in xmm0, al = 1 vector register
%endif
    mov  eax, 1
    CCALL fprintf
    FUNC_END

; put_string(ARG1 = text, ARG2 = length): write it as a JSON string. Runs of plain bytes go
; out with one fwrite; " and \ are escaped with a backslash, control bytes as \u00XX.
; Register allocation: rbx cursor, r12 end, r13 start of the current plain run.
put_string:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    lea  r12, [ARG1 + ARG2]
    mov  ARG1d, '"'
    mov  ARG2, [out_file]
    CCALL fputc
    mov  r13, rbx
.scan:
    cmp  rbx, r12
    jae  .flush_last
    movzx eax, byte [rbx]
    cmp  eax, '"'
    je   .special
    cmp  eax, '\'
    je   .special
    cmp  eax, 0x20
    jb   .special
    inc  rbx
    jmp  .scan
.special:
    call .flush                         ; plain bytes before it
    movzx eax, byte [rbx]
    inc  rbx
    mov  r13, rbx
    mov  ARG2, [out_file]
    lea  ARG1, [esc_quote]
    cmp  eax, '"'
    je   .escape_puts
    lea  ARG1, [esc_bslash]
    cmp  eax, '\'
    je   .escape_puts
    mov  ARG1, [out_file]               ; fprintf(out, "\u%04x", byte)
    lea  ARG2, [fmt_u00]
    mov  ARG3d, eax
    xor  eax, eax
    CCALL fprintf
    jmp  .scan
.escape_puts:
    CCALL fputs
    jmp  .scan
.flush_last:
    call .flush
    mov  ARG1d, '"'
    mov  ARG2, [out_file]
    CCALL fputc
    FUNC_END
; (local) fwrite the plain run [r13, rbx). Called from the body: 32 bytes of shadow space for
; the callee (Windows) + 8 to realign.
.flush:
    sub  rsp, 40
    mov  ARG1, r13
    mov  ARG2d, 1
    mov  ARG3, rbx
    sub  ARG3, r13
    jz   .flushed
    mov  ARG4, [out_file]
    CCALL fwrite
.flushed:
    add  rsp, 40
    ret

; ================================ hash table =================================================

; table_init(ARG1 = table header, ARG2 = capacity, a power of two).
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

; table_find(ARG1 = table header, ARG2 = key, ARG3 = length) -> rax = entry, inserted with
; count 0 if new (the key must stay valid: it points into the string pool). The table doubles
; when it would be more than half full.
; Register allocation: rbx header, r12 key, r13 length, r14d hash, r15 entry. (r12-r14 are the
; parser's registers; FUNC_BEGIN/FUNC_END save and restore them.)
table_find:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  r14d, FNV_OFFSET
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
    mov  rax, [rbx + T_USED]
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
table_grow:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, [rbx + T_BASE]
    mov  r13, [rbx + T_MASK]
    inc  r13
    lea  r15, [r13 * 2 - 1]
    lea  ARG1, [r13 * 2]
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
    mov  [rbx + T_BASE], r14
    mov  [rbx + T_MASK], r15
    FUNC_END
