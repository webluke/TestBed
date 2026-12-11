; Task: invoice - price order lines with quantity discounts and regional tax, write one invoice per
; customer and the grand totals, in exact integer money.
;
; Approach:
;   * Each input file is read whole (fopen/fseek/ftell/fread) and split into lines and
;     comma-separated fields in place (no field is quoted). Fields are (pointer, length) pairs
;     into the buffer; nothing is copied.
;   * Customer ids are "C" + 6 digits, so the number is a direct index into a 1,000,000-entry
;     table (customer record index + 1; 4 MB). Walking that table from 0 upwards visits the
;     customers in ascending id order, so no sort is needed.
;   * SKUs are [A-Z]{3}-[0-9]{4}: they map to one integer key (letters in base 26, then the
;     digits), looked up in an open-addressing table of 16384 slots (multiplicative hash, linear
;     probing). Region codes (two letters) index a 26x26 table of the two tax rates.
;   * Each accepted order line becomes a 40-byte record appended to an array; it is linked to the
;     end of its customer's list, so every invoice's lines stay in file order.
;   * Money: unit prices are parsed as integer ten-thousandths, amounts in cents, every rounding
;     step half-up with integer division, exactly as the spec spells out.
;   * Output is formatted here (integers via multiplication by the reciprocal of 10) into a 1 MiB
;     buffer that is written with fwrite whenever it is nearly full.
;
; Assembly notes: the C runtime provides file I/O, memory and printf; parsing, lookups, the money
; arithmetic and all output formatting are written here. Internal helpers use the register
; conventions stated above each of them; only flush_out and read_file call the C runtime.

%include "abi.inc"

CEXTERN fopen, fread, fwrite, fclose, fseek, ftell, malloc, calloc, realloc, printf, fputs, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif

MAX_FIELDS  equ 8
CUST_SLOTS  equ 1000000                 ; "C" + 6 digits
PROD_SLOTS  equ 16384                   ; power of two, > 2 x products
OUT_SIZE    equ 1 << 20
OUT_MARGIN  equ 1 << 16                 ; room kept free for one record before a flush

; Customer record (40 bytes)
C_ID    equ 0                           ; qword: pointer to the 7-byte id text
C_NAME  equ 8                           ; qword: pointer to the name
C_NLEN  equ 16                          ; dword: name length
C_REG   equ 20                          ; dword: region index (26 * letter + letter)
C_RPTR  equ 24                          ; qword: pointer to the 2-byte region code
C_HEAD  equ 32                          ; dword: first line index + 1 (0 = none)
C_TAIL  equ 36                          ; dword: last line index + 1
C_SIZE  equ 40

; Product record (32 bytes)
P_KEY   equ 0                           ; qword: SKU key
P_SKU   equ 8                           ; qword: pointer to the 8-byte SKU text
P_PRICE equ 16                          ; qword: unit price in ten-thousandths
P_CLASS equ 24                          ; dword: 0 = S, 1 = R
P_SIZE  equ 32

; Accepted order line (40 bytes)
L_ORD   equ 0                           ; qword: pointer to the order id
L_OLEN  equ 8                           ; dword: order id length
L_NEXT  equ 12                          ; dword: next line of the same customer, index + 1
L_PROD  equ 16                          ; dword: product index
L_QTY   equ 20                          ; dword
L_BP    equ 24                          ; dword: discount in basis points
L_AMT   equ 32                          ; qword: amount in cents
L_SIZE  equ 40

section RODATA
mode_rb:    db "rb", 0
mode_wb:    db "wb", 0
fmt_count:  db "%s=%lld", 10, 0
fmt_money:  db "%s=%lld.%02lld", 10, 0
fmt_large:  db "largest=%.*s|", 0
fmt_cents:  db "%lld.%02lld", 10, 0
k_customers: db "customers", 0
k_invoices: db "invoices", 0
k_lines:    db "lines", 0
k_rejected: db "rejected", 0
k_subtotal: db "subtotal", 0
k_tax:      db "tax", 0
k_total:    db "total", 0
s_invoice:  db "INVOICE|"
s_line:     db "LINE|"
s_subtotal: db "SUBTOTAL|"
s_tax_s:    db "TAX|S|"
s_tax_r:    db "TAX|R|"
s_total:    db "TOTAL|"
s_end:      db "END", 10
s_grand:    db "GRAND|"
err_open:   db "invoice: cannot open an input file", 10, 0
err_out:    db "invoice: cannot write the output file", 10, 0
err_mem:    db "invoice: out of memory", 10, 0
err_usage:  db "usage: invoice customers.csv products.csv orders.csv tax.csv discounts.csv output", 10, 0

section .bss
alignb 8
fptr:       resq MAX_FIELDS             ; field k = [fptr[k], fptr[k] + flen[k])
flen:       resq MAX_FIELDS
args:       resq 1                      ; argv
cust_tab:   resq 1                      ; int32[CUST_SLOTS]: customer index + 1
custs:      resq 1                      ; customer records
n_custs:    resq 1
prod_tab:   resd PROD_SLOTS             ; product index + 1
prods:      resq 1
n_prods:    resq 1
rates:      resq 26 * 26 * 2            ; [region][class] rate in basis points
tiers:      resq 1                      ; number of discount tiers
tier_min:   resq 16
tier_bp:    resq 16
lines:      resq 1                      ; accepted line records
n_lines:    resq 1
n_rejected: resq 1
out_buf:    resq 1
out_lim:    resq 1                      ; flush when the cursor passes this
out_file:   resq 1
g_invoices: resq 1
g_subtotal: resq 1
g_tax:      resq 1
g_total:    resq 1
best_cust:  resq 1                      ; customer record pointer of the largest invoice
best_total: resq 1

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

; read_file(ARG1 = path) -> rax = buffer (NUL-terminated), rdx = length. Dies on failure.
; Register allocation: rbx FILE*, r12 length, r13 buffer.
read_file:
    FUNC_BEGIN 0
    lea  ARG2, [mode_rb]
    CCALL fopen
    test rax, rax
    jz   .fail
    mov  rbx, rax
    mov  ARG1, rbx
    xor  ARG2d, ARG2d
    mov  ARG3d, 2                       ; SEEK_END
    CCALL fseek
    mov  ARG1, rbx
    CCALL ftell
    movsxd r12, eax                     ; long is 32-bit on Windows; files are < 2 GB
    mov  ARG1, rbx
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d                   ; SEEK_SET
    CCALL fseek
    lea  ARG1, [r12 + 1]
    CCALL malloc
    test rax, rax
    jz   .nomem
    mov  r13, rax
    mov  ARG1, r13
    mov  ARG2d, 1
    mov  ARG3, r12
    mov  ARG4, rbx
    CCALL fread
    mov  byte [r13 + r12], 0
    mov  ARG1, rbx
    CCALL fclose
    mov  rax, r13
    mov  rdx, r12
    FUNC_END
.fail:
    lea  ARG1, [err_open]
    call die
.nomem:
    lea  ARG1, [err_mem]
    call die

; split_line: in rsi = line start, r8 = buffer end. Fills fptr/flen with the comma-separated
; fields of the line (a trailing '\r' is dropped) and returns rsi = start of the next line,
; eax = number of fields. Leaf; clobbers rax, rcx, rdx, r9, r10.
split_line:
    xor  eax, eax                       ; fields so far
    lea  r9, [fptr]
    lea  r10, [flen]
.field:
    mov  rdx, rsi                       ; field start
.scan:
    cmp  rsi, r8
    jae  .last
    movzx ecx, byte [rsi]
    cmp  cl, ','
    je   .comma
    cmp  cl, 10
    je   .newline
    inc  rsi
    jmp  .scan
.comma:
    cmp  eax, MAX_FIELDS
    jae  .skip_comma
    mov  [r9 + rax * 8], rdx
    mov  rcx, rsi
    sub  rcx, rdx
    mov  [r10 + rax * 8], rcx
    inc  eax
.skip_comma:
    inc  rsi
    jmp  .field
.newline:
    mov  rcx, rsi
    inc  rsi                            ; past '\n'
    jmp  .store_last
.last:
    mov  rcx, rsi
.store_last:
    cmp  rcx, rdx                       ; drop one trailing '\r'
    je   .no_cr
    cmp  byte [rcx - 1], 13
    jne  .no_cr
    dec  rcx
.no_cr:
    cmp  eax, MAX_FIELDS
    jae  .done
    mov  [r9 + rax * 8], rdx
    sub  rcx, rdx
    mov  [r10 + rax * 8], rcx
    inc  eax
.done:
    ret

; parse_uint: in rsi = text, rcx = length. Returns rax = value and edx = 0, or edx = 1 if the
; text is empty, longer than 18 digits or not all digits. Leaf; clobbers rax, rcx, rdx, r9.
parse_uint:
    xor  eax, eax
    mov  edx, 1
    test rcx, rcx
    jz   .done
    cmp  rcx, 18
    ja   .done
    xor  r9d, r9d
.digit:
    movzx edx, byte [rsi + r9]
    sub  edx, '0'
    cmp  edx, 9
    ja   .bad
    imul rax, rax, 10
    add  rax, rdx
    inc  r9
    cmp  r9, rcx
    jb   .digit
    xor  edx, edx
    ret
.bad:
    mov  edx, 1
.done:
    ret

; cust_number: in rsi = text, rcx = length. Returns eax = the number of a "C" + 6 digits id, or
; -1 if the text has another form. Leaf; clobbers rax, rcx, rdx, r9.
cust_number:
    cmp  rcx, 7
    jne  .bad
    cmp  byte [rsi], 'C'
    jne  .bad
    inc  rsi
    mov  ecx, 6
    call parse_uint
    dec  rsi
    test edx, edx
    jnz  .bad
    ret
.bad:
    mov  eax, -1
    ret

; sku_key: in rsi = text, rcx = length. Returns rax = key of an [A-Z]{3}-[0-9]{4} SKU
; ((l1 * 26 + l2) * 26 + l3) * 10000 + digits, or -1 if the text has another form.
; Leaf; clobbers rax, rcx, rdx, r9, r11.
sku_key:
    cmp  rcx, 8
    jne  .bad
    cmp  byte [rsi + 3], '-'
    jne  .bad
    xor  eax, eax
    xor  r9d, r9d
.letter:
    movzx edx, byte [rsi + r9]
    sub  edx, 'A'
    cmp  edx, 25
    ja   .bad
    imul eax, eax, 26
    add  eax, edx
    inc  r9d
    cmp  r9d, 3
    jb   .letter
    imul rax, rax, 10000
    mov  r11, rax                       ; (parse_uint clobbers r9)
    add  rsi, 4
    mov  ecx, 4
    call parse_uint
    sub  rsi, 4
    test edx, edx
    jnz  .bad
    add  rax, r11
    ret
.bad:
    mov  rax, -1
    ret

; prod_slot: in rax = SKU key. Returns rcx = slot in prod_tab holding that key, or the empty
; slot where it belongs. Leaf; clobbers rcx, rdx, r9, r10.
prod_slot:
    mov  rcx, 0x9E3779B97F4A7C15
    imul rcx, rax
    shr  rcx, 50                        ; 14 bits = PROD_SLOTS
    lea  r9, [prod_tab]
    mov  r10, [prods]
.probe:
    mov  edx, [r9 + rcx * 4]
    test edx, edx
    jz   .found
    dec  edx
    shl  rdx, 5                         ; * P_SIZE
    cmp  [r10 + rdx + P_KEY], rax
    je   .found
    inc  ecx
    and  ecx, PROD_SLOTS - 1
    jmp  .probe
.found:
    ret

; ---- output: rdi is the write cursor into out_buf --------------------------------------------

; flush_out: in rdi = cursor. Writes the buffer to the output file; returns rax = out_buf (the
; new cursor; the caller moves it to rdi). Clobbers the caller-saved registers.
flush_out:
    FUNC_BEGIN 0
    mov  r12, [out_buf]
    mov  r13, rdi
    sub  r13, r12
    mov  ARG1, r12
    mov  ARG2d, 1
    mov  ARG3, r13
    mov  ARG4, [out_file]
    CCALL fwrite
    cmp  rax, r13
    jne  .fail
    mov  rax, r12
    FUNC_END
.fail:
    lea  ARG1, [err_out]
    call die

%macro ENSURE_ROOM 0                     ; flush if the cursor is near the end of the buffer
    cmp  rdi, [out_lim]
    jb   %%ok
    call flush_out
    mov  rdi, rax
%%ok:
%endmacro

%macro PUT_STR 2                         ; PUT_STR label, length: copy constant text
    lea  rsi, [%1]
    mov  ecx, %2
    rep  movsb
%endmacro

%macro PUT_BAR 0
    mov  byte [rdi], '|'
    inc  rdi
%endmacro

; put_uint: in rax = value, rdi = cursor. Writes the decimal digits; advances rdi.
; Leaf; clobbers rax, rcx, rdx, r8, r9.
put_uint:
    sub  rsp, 24                        ; digit scratch (20 digits at most)
    lea  r8, [rsp + 24]                 ; fill backwards from the end
    mov  r9, 0xCCCCCCCCCCCCCCCD         ; ceil(2^67 / 10)
.digit:
    mov  rcx, rax
    mul  r9
    shr  rdx, 3                         ; rdx = value / 10
    lea  rax, [rdx + rdx * 4]
    add  rax, rax
    sub  rcx, rax                       ; remainder
    add  cl, '0'
    dec  r8
    mov  [r8], cl
    mov  rax, rdx
    test rax, rax
    jnz  .digit
    lea  rcx, [rsp + 24]
.copy:
    mov  al, [r8]
    mov  [rdi], al
    inc  rdi
    inc  r8
    cmp  r8, rcx
    jb   .copy
    add  rsp, 24
    ret

; put_fixed: in rax = value, r10 = 100 or 10000, r11 = 2 or 4 (its digits), rdi = cursor.
; Writes <value div r10>.<value mod r10, r11 digits>. Leaf; clobbers rax, rcx, rdx, r8, r9.
put_fixed:
    xor  edx, edx
    div  r10
    push rdx
    call put_uint
    pop  rax
    mov  byte [rdi], '.'
    inc  rdi
    lea  rdi, [rdi + r11]               ; fraction digits, filled from the right
    mov  r8, rdi
    mov  rcx, r11
    mov  r9d, 10
.frac:
    xor  edx, edx
    div  r9
    add  dl, '0'
    dec  r8
    mov  [r8], dl
    dec  rcx
    jnz  .frac
    ret

%macro PUT_CENTS 1                       ; PUT_CENTS value
    mov  rax, %1
    mov  r10d, 100
    mov  r11d, 2
    call put_fixed
%endmacro

; ---- main --------------------------------------------------------------------------------------

; Register allocation in main (per phase, documented at each phase):
;   loading:  rsi line cursor, r8 buffer end, r12-r15 per-record values
;   orders:   rsi line cursor, r8 end, r12 lines array, r13 lines used, r14 capacity, r15 customer
;   output:   rdi cursor, rbx customer number, r12 customer record, r13 line index, r14/r15 taxable
main:
    FUNC_BEGIN 48                       ; locals: [rsp+LOCALS] invoice subtotal etc.
    cmp  ARG1d, 7
    jge  .args_ok
    lea  ARG1, [err_usage]
    call die
.args_ok:
    mov  [args], ARG2

    ; ---- customers: customer_id,name,region ------------------------------------------------
    mov  ARG1d, CUST_SLOTS
    mov  ARG2d, 4
    CCALL calloc
    test rax, rax
    jz   .nomem
    mov  [cust_tab], rax
    mov  rax, [args]
    mov  ARG1, [rax + 8]
    call read_file
    mov  r14, rax                       ; buffer
    mov  r15, rdx                       ; length
    mov  r12, rdx                       ; a record line has at least 8 bytes
    shr  r12, 3
    add  r12, 16
    imul ARG1, r12, C_SIZE
    CCALL malloc
    test rax, rax
    jz   .nomem
    mov  [custs], rax
    mov  rsi, r14
    lea  r8, [r14 + r15]
    call split_line                     ; header
    xor  r13d, r13d                     ; customers
.cust_loop:
    cmp  rsi, r8
    jae  .cust_done
    call split_line
    cmp  eax, 3
    jb   .cust_loop
    mov  r12, [custs]
    imul r14, r13, C_SIZE
    add  r14, r12                       ; r14 = record
    mov  rax, [fptr]
    mov  [r14 + C_ID], rax
    mov  rax, [fptr + 8]
    mov  [r14 + C_NAME], rax
    mov  rax, [flen + 8]
    mov  [r14 + C_NLEN], eax
    mov  rax, [fptr + 16]
    mov  [r14 + C_RPTR], rax
    movzx ecx, byte [rax]
    movzx edx, byte [rax + 1]
    sub  ecx, 'A'
    sub  edx, 'A'
    imul ecx, ecx, 26
    add  ecx, edx
    mov  [r14 + C_REG], ecx
    mov  qword [r14 + C_HEAD], 0        ; head and tail
    push rsi
    mov  rsi, [fptr]
    mov  rcx, [flen]
    call cust_number
    pop  rsi
    test eax, eax
    js   .cust_loop
    inc  r13d
    mov  rcx, [cust_tab]
    mov  [rcx + rax * 4], r13d          ; index + 1
    jmp  .cust_loop
.cust_done:
    mov  [n_custs], r13

    ; ---- products: sku,description,unit_price,tax_class --------------------------------------
    mov  rax, [args]
    mov  ARG1, [rax + 16]
    call read_file
    mov  r14, rax                       ; buffer
    mov  r15, rdx
    mov  ARG1, rdx                      ; at most length / 16 records, 32 bytes each
    add  ARG1, 64
    add  ARG1, ARG1
    CCALL malloc
    test rax, rax
    jz   .nomem
    mov  [prods], rax
    mov  rsi, r14
    lea  r8, [r14 + r15]
    call split_line                     ; header
    xor  r13d, r13d                     ; products
.prod_loop:
    cmp  rsi, r8
    jae  .prod_done
    call split_line
    cmp  eax, 4
    jb   .prod_loop
    mov  r12, r13
    shl  r12, 5
    add  r12, [prods]                   ; r12 = record
    push rsi
    mov  rsi, [fptr]
    mov  [r12 + P_SKU], rsi
    mov  rcx, [flen]
    call sku_key
    mov  [r12 + P_KEY], rax
    ; unit price "digits.dddd" -> integer ten-thousandths
    mov  rsi, [fptr + 16]
    mov  rcx, [flen + 16]
    sub  rcx, 5                         ; integer part
    call parse_uint
    imul r14, rax, 10000
    mov  rsi, [fptr + 16]
    add  rsi, [flen + 16]
    sub  rsi, 4
    mov  ecx, 4
    call parse_uint
    add  rax, r14
    mov  [r12 + P_PRICE], rax
    mov  rax, [fptr + 24]
    xor  ecx, ecx
    cmp  byte [rax], 'R'
    sete cl
    mov  [r12 + P_CLASS], ecx
    pop  rsi
    mov  rax, [r12 + P_KEY]
    call prod_slot
    lea  r9, [prod_tab]
    inc  r13d
    mov  [r9 + rcx * 4], r13d           ; index + 1
    jmp  .prod_loop
.prod_done:
    mov  [n_prods], r13

    ; ---- tax: region,class,rate_bp ---------------------------------------------------------
    mov  rax, [args]
    mov  ARG1, [rax + 32]
    call read_file
    mov  rsi, rax
    lea  r8, [rax + rdx]
    call split_line                     ; header
.tax_loop:
    cmp  rsi, r8
    jae  .tax_done
    call split_line
    cmp  eax, 3
    jb   .tax_loop
    mov  rax, [fptr]
    movzx r12d, byte [rax]
    movzx ecx, byte [rax + 1]
    sub  r12d, 'A'
    sub  ecx, 'A'
    imul r12d, r12d, 26
    add  r12d, ecx
    add  r12d, r12d                     ; [region][class]
    mov  rax, [fptr + 8]
    cmp  byte [rax], 'R'
    jne  .tax_std
    inc  r12d
.tax_std:
    push rsi
    mov  rsi, [fptr + 16]
    mov  rcx, [flen + 16]
    call parse_uint
    pop  rsi
    lea  rcx, [rates]
    mov  [rcx + r12 * 8], rax
    jmp  .tax_loop
.tax_done:

    ; ---- discounts: min_qty,discount_bp -----------------------------------------------------
    mov  rax, [args]
    mov  ARG1, [rax + 40]
    call read_file
    mov  rsi, rax
    lea  r8, [rax + rdx]
    call split_line                     ; header
    xor  r12d, r12d
.disc_loop:
    cmp  rsi, r8
    jae  .disc_done
    call split_line
    cmp  eax, 2
    jb   .disc_loop
    cmp  r12d, 16
    jae  .disc_loop
    push rsi
    mov  rsi, [fptr]
    mov  rcx, [flen]
    call parse_uint
    lea  rcx, [tier_min]
    mov  [rcx + r12 * 8], rax
    mov  rsi, [fptr + 8]
    mov  rcx, [flen + 8]
    call parse_uint
    lea  rcx, [tier_bp]
    mov  [rcx + r12 * 8], rax
    pop  rsi
    inc  r12d
    jmp  .disc_loop
.disc_done:
    mov  [tiers], r12

    ; ---- orders: order_id,date,customer_id,sku,qty ------------------------------------------
    ; r12 lines array, r13 lines used, r14 buffer start, r15 buffer length
    mov  rax, [args]
    mov  ARG1, [rax + 24]
    call read_file
    mov  r14, rax
    mov  r15, rdx
    xor  r13d, r13d                     ; count the lines to size the record array
    mov  rcx, r14
    lea  rdx, [r14 + r15]
.count:
    cmp  rcx, rdx
    jae  .counted
    cmp  byte [rcx], 10
    jne  .count_next
    inc  r13
.count_next:
    inc  rcx
    jmp  .count
.counted:
    lea  rax, [r13 + 1]
    imul ARG1, rax, L_SIZE
    CCALL malloc
    test rax, rax
    jz   .nomem
    mov  r12, rax
    mov  [lines], rax
    mov  rsi, r14
    lea  r8, [r14 + r15]
    call split_line                     ; header
    xor  r13d, r13d
.order_loop:
    cmp  rsi, r8
    jae  .orders_done
    call split_line
    cmp  eax, 5
    jb   .order_loop
    push rsi
    ; customer
    mov  rsi, [fptr + 16]
    mov  rcx, [flen + 16]
    call cust_number
    test eax, eax
    js   .reject
    mov  rcx, [cust_tab]
    mov  r15d, [rcx + rax * 4]
    test r15d, r15d
    jz   .reject
    dec  r15d                           ; r15 = customer index
    ; product
    mov  rsi, [fptr + 24]
    mov  rcx, [flen + 24]
    call sku_key
    test rax, rax
    js   .reject
    call prod_slot
    lea  r9, [prod_tab]
    mov  r10d, [r9 + rcx * 4]
    test r10d, r10d
    jz   .reject
    dec  r10d                           ; r10 = product index
    ; quantity 1..999
    mov  rsi, [fptr + 32]
    mov  rcx, [flen + 32]
    call parse_uint
    test edx, edx
    jnz  .reject
    test rax, rax
    jz   .reject
    cmp  rax, 999
    ja   .reject
    ; accepted: fill the record
    lea  rbx, [r13 + r13 * 4]
    lea  rbx, [r12 + rbx * 8]           ; rbx = line record
    mov  rcx, [fptr]
    mov  [rbx + L_ORD], rcx
    mov  rcx, [flen]
    mov  [rbx + L_OLEN], ecx
    mov  dword [rbx + L_NEXT], 0
    mov  [rbx + L_PROD], r10d
    mov  [rbx + L_QTY], eax
    ; discount: the tier with the largest min_qty <= qty
    xor  r9d, r9d                       ; best min_qty + 1 so far (0 = none)
    xor  r11d, r11d                     ; its bp
    mov  rcx, [tiers]
    lea  rdx, [tier_min]
.tier:
    test rcx, rcx
    jz   .tier_done
    dec  rcx
    mov  rsi, [rdx + rcx * 8]
    cmp  rsi, rax
    ja   .tier
    inc  rsi
    cmp  rsi, r9
    jbe  .tier
    mov  r9, rsi
    lea  rsi, [tier_bp]
    mov  r11, [rsi + rcx * 8]
    jmp  .tier
.tier_done:
    mov  [rbx + L_BP], r11d
    ; gross4 = qty * price4; discount4 = (gross4 * bp + 5000) / 10000;
    ; amount = (gross4 - discount4 + 50) / 100
    mov  rcx, r10
    shl  rcx, 5
    add  rcx, [prods]
    imul rax, [rcx + P_PRICE]
    mov  r9, rax                        ; gross4
    imul rax, r11
    add  rax, 5000
    xor  edx, edx
    mov  ecx, 10000
    div  rcx
    sub  r9, rax
    lea  rax, [r9 + 50]
    xor  edx, edx
    mov  ecx, 100
    div  rcx
    mov  [rbx + L_AMT], rax
    ; append to the customer's list
    imul rcx, r15, C_SIZE
    add  rcx, [custs]
    lea  edx, [r13d + 1]
    mov  eax, [rcx + C_TAIL]
    test eax, eax
    jz   .first_line
    dec  eax
    lea  rax, [rax + rax * 4]
    mov  [r12 + rax * 8 + L_NEXT], edx
    jmp  .linked
.first_line:
    mov  [rcx + C_HEAD], edx
.linked:
    mov  [rcx + C_TAIL], edx
    inc  r13
    pop  rsi
    jmp  .order_loop
.reject:
    inc  qword [n_rejected]
    pop  rsi
    jmp  .order_loop
.orders_done:
    mov  [n_lines], r13

    ; ---- output ----------------------------------------------------------------------------
    mov  rax, [args]
    mov  ARG1, [rax + 48]
    lea  ARG2, [mode_wb]
    CCALL fopen
    test rax, rax
    jz   .out_fail
    mov  [out_file], rax
    mov  ARG1d, OUT_SIZE
    CCALL malloc
    test rax, rax
    jz   .nomem
    mov  [out_buf], rax
    lea  rcx, [rax + OUT_SIZE - OUT_MARGIN]
    mov  [out_lim], rcx
    mov  rdi, rax
    xor  ebx, ebx                       ; customer number
.cust_out:
    cmp  ebx, CUST_SLOTS
    jae  .grand
    mov  rcx, [cust_tab]
    mov  eax, [rcx + rbx * 4]
    inc  ebx
    test eax, eax
    jz   .cust_out
    dec  eax
    imul r12, rax, C_SIZE
    add  r12, [custs]                   ; r12 = customer record
    mov  r13d, [r12 + C_HEAD]
    test r13d, r13d
    jz   .cust_out
    ENSURE_ROOM
    inc  qword [g_invoices]
    PUT_STR s_invoice, 8
    mov  rax, [g_invoices]
    call put_uint
    PUT_BAR
    mov  rsi, [r12 + C_ID]
    mov  ecx, 7
    rep  movsb
    PUT_BAR
    mov  rsi, [r12 + C_NAME]
    mov  ecx, [r12 + C_NLEN]
    rep  movsb
    PUT_BAR
    mov  rsi, [r12 + C_RPTR]
    movsw
    mov  byte [rdi], 10
    inc  rdi
    xor  r14d, r14d                     ; taxable S
    xor  r15d, r15d                     ; taxable R
.line_out:
    ENSURE_ROOM
    dec  r13d
    lea  rax, [r13 + r13 * 4]
    mov  rcx, [lines]
    lea  r13, [rcx + rax * 8]           ; r13 = line record (index restored below)
    PUT_STR s_line, 5
    mov  rsi, [r13 + L_ORD]
    mov  ecx, [r13 + L_OLEN]
    rep  movsb
    PUT_BAR
    mov  eax, [r13 + L_PROD]
    shl  rax, 5
    add  rax, [prods]
    mov  [rsp + LOCALS], rax            ; product record
    mov  rsi, [rax + P_SKU]
    mov  ecx, 8
    rep  movsb
    PUT_BAR
    mov  eax, [r13 + L_QTY]
    call put_uint
    PUT_BAR
    mov  rax, [rsp + LOCALS]
    mov  rax, [rax + P_PRICE]
    mov  r10d, 10000
    mov  r11d, 4
    call put_fixed
    PUT_BAR
    mov  eax, [r13 + L_BP]
    call put_uint
    PUT_BAR
    PUT_CENTS [r13 + L_AMT]
    mov  byte [rdi], 10
    inc  rdi
    mov  rax, [r13 + L_AMT]
    mov  rcx, [rsp + LOCALS]
    cmp  dword [rcx + P_CLASS], 0
    jne  .class_r
    add  r14, rax
    jmp  .next_line
.class_r:
    add  r15, rax
.next_line:
    mov  r13d, [r13 + L_NEXT]
    test r13d, r13d
    jnz  .line_out

    ; totals: subtotal, tax per class, total
    ENSURE_ROOM
    lea  rax, [r14 + r15]
    mov  [rsp + LOCALS + 8], rax        ; subtotal
    PUT_STR s_subtotal, 9
    PUT_CENTS [rsp + LOCALS + 8]
    mov  byte [rdi], 10
    inc  rdi
    mov  eax, [r12 + C_REG]
    lea  rcx, [rates]
    shl  rax, 4                         ; 16 bytes per region
    add  rcx, rax
    mov  [rsp + LOCALS + 16], rcx       ; &rates[region][0]
    PUT_STR s_tax_s, 6
    mov  rcx, [rsp + LOCALS + 16]
    mov  rax, [rcx]
    call put_uint
    PUT_BAR
    PUT_CENTS r14
    PUT_BAR
    mov  rcx, [rsp + LOCALS + 16]
    mov  rax, r14
    imul rax, [rcx]
    add  rax, 5000
    xor  edx, edx
    mov  ecx, 10000
    div  rcx
    mov  r14, rax                       ; tax S
    PUT_CENTS r14
    mov  byte [rdi], 10
    inc  rdi
    PUT_STR s_tax_r, 6
    mov  rcx, [rsp + LOCALS + 16]
    mov  rax, [rcx + 8]
    call put_uint
    PUT_BAR
    PUT_CENTS r15
    PUT_BAR
    mov  rcx, [rsp + LOCALS + 16]
    mov  rax, r15
    imul rax, [rcx + 8]
    add  rax, 5000
    xor  edx, edx
    mov  ecx, 10000
    div  rcx
    mov  r15, rax                       ; tax R
    PUT_CENTS r15
    mov  byte [rdi], 10
    inc  rdi
    add  r14, r15                       ; tax
    mov  r15, [rsp + LOCALS + 8]
    add  r15, r14                       ; total
    PUT_STR s_total, 6
    PUT_CENTS r15
    mov  byte [rdi], 10
    inc  rdi
    PUT_STR s_end, 4
    mov  rax, [rsp + LOCALS + 8]
    add  [g_subtotal], rax
    add  [g_tax], r14
    add  [g_total], r15
    cmp  r15, [best_total]              ; ids ascend, so ties keep the first (lowest) one
    jbe  .cust_out
    mov  [best_total], r15
    mov  [best_cust], r12
    jmp  .cust_out

.grand:
    ENSURE_ROOM
    PUT_STR s_grand, 6
    mov  rax, [g_invoices]
    call put_uint
    PUT_BAR
    mov  rax, [n_lines]
    call put_uint
    PUT_BAR
    PUT_CENTS [g_subtotal]
    PUT_BAR
    PUT_CENTS [g_tax]
    PUT_BAR
    PUT_CENTS [g_total]
    mov  byte [rdi], 10
    inc  rdi
    call flush_out
    mov  ARG1, [out_file]
    CCALL fclose
    test eax, eax
    jnz  .out_fail

    ; ---- summary on stdout -------------------------------------------------------------------
    lea  ARG1, [fmt_count]
    lea  ARG2, [k_customers]
    mov  ARG3, [n_custs]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_count]
    lea  ARG2, [k_invoices]
    mov  ARG3, [g_invoices]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_count]
    lea  ARG2, [k_lines]
    mov  ARG3, [n_lines]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_count]
    lea  ARG2, [k_rejected]
    mov  ARG3, [n_rejected]
    xor  eax, eax
    CCALL printf
    lea  r12, [k_subtotal]
    mov  r13, [g_subtotal]
    call .print_money
    lea  r12, [k_tax]
    mov  r13, [g_tax]
    call .print_money
    lea  r12, [k_total]
    mov  r13, [g_total]
    call .print_money
    mov  r12, [best_cust]
    test r12, r12
    jz   .finish
    lea  ARG1, [fmt_large]
    mov  ARG2d, 7
    mov  ARG3, [r12 + C_ID]
    xor  eax, eax
    CCALL printf
    mov  rax, [best_total]
    xor  edx, edx
    mov  ecx, 100
    div  rcx
    lea  ARG1, [fmt_cents]
    mov  ARG3, rdx
    mov  ARG2, rax
    xor  eax, eax
    CCALL printf
.finish:
    xor  eax, eax
    FUNC_END
.nomem:
    lea  ARG1, [err_mem]
    call die
.out_fail:
    lea  ARG1, [err_out]
    call die

; .print_money: printf("%s=%lld.%02lld\n", r12, r13 / 100, r13 % 100). A local helper that calls
; the C runtime, so it reserves the Windows shadow space again (see README).
.print_money:
    sub  rsp, 40
    mov  rax, r13
    xor  edx, edx
    mov  ecx, 100
    div  rcx
    mov  ARG4, rdx
    mov  ARG3, rax
    mov  ARG2, r12
    lea  ARG1, [fmt_money]
    xor  eax, eax
    CCALL printf
    add  rsp, 40
    ret
