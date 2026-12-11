; Task: orders-api - JSON REST service for orders with a status workflow and an append-only
; journal that is replayed on start-up.
;
; Approach:
;   * HTTP: a blocking accept loop on the C runtime's BSD socket API, as in the http task
;     (Winsock 2 on Windows). One request at a time, which the spec allows: so ids are dense and
;     the journal follows the changes without any lock. The request is read up to the blank
;     line, Content-Length (case-insensitive) decides how much body follows, the answer goes out
;     in one send() with "Connection: close". Accepted sockets get a 5 s receive timeout, so a
;     silent client cannot stall the server.
;   * JSON: a hand-written RFC 8259 parser into a small tree (48-byte nodes in one growing
;     array; children linked by index). Strings are decoded in place (all escapes, \uXXXX with
;     surrogate pairs) and raw bytes are checked as UTF-8; numbers remember whether they were
;     written as integers (no fraction or exponent), so 2.0 and 2e0 are not integers. A member
;     lookup returns the last member with the key (a repeated key's last value wins, as in
;     Python's json). NaN and Infinity are accepted as (non-integer) numbers like Python's json.
;   * State: the customer ids in an open-addressing hash table whose entries also hold each
;     customer's order ids (ascending); orders in an array indexed by id - 1 with their lines
;     (8-byte SKU + quantity) in a separate allocation.
;   * Journal: replayed line by line with the same parser (a last line without "\n" is ignored),
;     then opened for appending; every change writes its line and fflush()es it before the
;     response is sent.
;
; Assembly notes: the C runtime provides sockets, fopen/fread/fwrite/fflush, realloc and atoll;
; parsing, validation, routing and all output formatting are written here.

%include "abi.inc"

CEXTERN atoll, socket, setsockopt, bind, listen, accept, recv, send, realloc, calloc, free
CEXTERN fopen, fread, fwrite, fflush, fclose, fputs, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
    CEXTERN WSAStartup, WSACleanup, closesocket
    %define CLOSE_SOCKET closesocket
    SEND_FLAGS   equ 0
    SOL_SOCKET   equ 0xFFFF
    SO_RCVTIMEO  equ 0x1006
    %macro SOCKET_RESULT 0              ; SOCKET is already 64 bits
    %endmacro
    %macro SSIZE_RESULT 0               ; int -> 64-bit
        movsxd rax, eax
    %endmacro
%else
    CEXTERN stderr
    CEXTERN close
    %define CLOSE_SOCKET close
    SEND_FLAGS   equ 0x4000             ; MSG_NOSIGNAL
    SOL_SOCKET   equ 1
    SO_REUSEADDR equ 2
    SO_RCVTIMEO  equ 20
    %macro SOCKET_RESULT 0              ; int -> 64-bit
        movsxd rax, eax
    %endmacro
    %macro SSIZE_RESULT 0
    %endmacro
%endif

AF_INET     equ 2
SOCK_STREAM equ 1
BIG_INT     equ 0x8000000000000000      ; an integer too long for 64 bits (matches nothing)

; JSON node
J_TYPE   equ 0                          ; dword: J_*
J_ISINT  equ 4                          ; dword: number written as an integer
J_VAL    equ 8                          ; qword: integer value / string pointer
J_LEN    equ 16                         ; qword: string length / number of children
J_KEY    equ 24                         ; qword: member key pointer
J_KEYLEN equ 32                         ; qword
J_CHILD  equ 40                         ; dword: first child, -1 if none
J_NEXT   equ 44                         ; dword: next sibling, -1 at the end
J_SIZE   equ 48

J_NULL   equ 0
J_FALSE  equ 1
J_TRUE   equ 2
J_NUMBER equ 3
J_STRING equ 4
J_ARRAY  equ 5
J_OBJECT equ 6

MAX_DEPTH equ 1000

; Customer hash table entry
CU_KEY   equ 0                          ; qword: customer id
CU_USED  equ 8                          ; qword: 1 if the slot holds a customer
CU_LIST  equ 16                         ; qword: int32 order ids, ascending
CU_N     equ 24                         ; dword
CU_CAP   equ 28                         ; dword
CU_SIZE  equ 32

; Order record, indexed by id - 1
O_CUST   equ 0                          ; qword
O_LINES  equ 8                          ; qword: lines, 16 bytes each (8-byte SKU, qword qty)
O_NLINES equ 16                         ; dword
O_TOTAL  equ 20                         ; dword
O_STATUS equ 24                         ; dword: 0 new, 1 paid, 2 shipped, 3 cancelled
O_USED   equ 28                         ; dword
O_SIZE   equ 32

; Growing byte buffer { pointer, length, capacity }
B_PTR    equ 0
B_LEN    equ 8
B_CAP    equ 16

section RODATA
mode_rb:        db "rb", 0
mode_ab:        db "ab", 0
status_names:   db "new", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0       ; 16 bytes each
                db "paid", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
                db "shipped", 0, 0, 0, 0, 0, 0, 0, 0, 0
                db "cancelled", 0, 0, 0, 0, 0, 0, 0
k_customers:    db "customers", 0
k_id:           db "id", 0
k_customer_id:  db "customer_id", 0
k_lines:        db "lines", 0
k_sku:          db "sku", 0
k_qty:          db "qty", 0
k_status:       db "status", 0
k_op:           db "op", 0
k_order:        db "order", 0
k_limit:        db "limit", 0
s_create:       db "create", 0
m_get:          db "GET", 0
m_post:         db "POST", 0
m_patch:        db "PATCH", 0
p_shutdown:     db "/shutdown", 0
p_orders:       db "/orders", 0
p_orders_slash: db "/orders/", 0
p_customers:    db "/customers/", 0
st_200:         db "200 OK", 0
st_201:         db "201 Created", 0
st_400:         db "400 Bad Request", 0
st_404:         db "404 Not Found", 0
st_409:         db "409 Conflict", 0
st_422:         db "422 Unprocessable Entity", 0
e_bad_request:  db "bad_request", 0
e_not_found:    db "not_found", 0
e_unknown_cust: db "unknown_customer", 0
e_invalid_lines: db "invalid_lines", 0
e_invalid_sku:  db "invalid_sku", 0
e_invalid_qty:  db "invalid_qty", 0
e_transition:   db "invalid_transition", 0
ct_json:        db "application/json", 0
ct_text:        db "text/plain", 0
h_http:         db "HTTP/1.1 ", 0
h_type:         db 13, 10, "Content-Type: ", 0
h_length:       db 13, 10, "Content-Length: ", 0
h_crlf:         db 13, 10, 0
h_location:     db "Location: /orders/", 0
h_close:        db "Connection: close", 13, 10, 13, 10, 0
h_content_len:  db "content-length:"
j_error1:       db '{"error":"', 0
j_error2:       db '"}', 0
j_id:           db '{"id":', 0
j_customer:     db ',"customer_id":', 0
j_status:       db ',"status":"', 0
j_lines:        db '","lines":[', 0
j_sku:          db '{"sku":"', 0
j_qty:          db '","qty":', 0
j_total:        db '],"total_qty":', 0
j_close:        db '}', 0
j_comma:        db ',', 0
j_list1:        db '{"customer_id":', 0
j_list2:        db ',"orders":[', 0
j_list3:        db ']}', 0
j_op_create:    db '{"op":"create","order":', 0
j_op_status:    db '{"op":"status","id":', 0
j_op_status2:   db '"}', 10, 0
j_newline:      db '}', 10, 0
t_bye:          db "bye", 0
err_mem:        db "orders-api: out of memory", 10, 0
err_net:        db "orders-api: cannot listen on the port", 10, 0
err_customers:  db "orders-api: cannot read the customers file", 10, 0
err_journal:    db "orders-api: cannot open the journal", 10, 0
err_usage:      db "usage: orders-api port customers.json journal.jsonl", 10, 0

section .bss
alignb 8
jp:         resq 1                      ; parser cursor
jend:       resq 1
jnodes:     resq 1
jn:         resq 1
jcap:       resq 1
jdepth:     resq 1
cust_tab:   resq 1
cust_mask:  resq 1
orders:     resq 1
order_cap:  resq 1                      ; records allocated
next_id:    resq 1
journal:    resq 1                      ; FILE*
client:     resq 1                      ; current connection
stop:       resq 1
req:        resq 3                      ; request bytes
req_hdr:    resq 1                      ; offset of the body
req_body_len: resq 1
method:     resq 2                      ; spans: pointer, length
target:     resq 2
body_out:   resq 3                      ; response body
resp:       resq 3                      ; whole response
jline:      resq 3                      ; journal line
wsadata:    resb 512

section .text
global main

; JNODE reg, idx32 : reg = address of JSON node idx32.
%macro JNODE 2
    movsxd %1, %2
    imul %1, %1, J_SIZE
    add  %1, [jnodes]
%endmacro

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

; xrealloc(ARG1 = pointer or 0, ARG2 = bytes) -> rax; dies when out of memory.
xrealloc:
    FUNC_BEGIN 0
    CCALL realloc
    test rax, rax
    jz   .fail
    FUNC_END
.fail:
    lea  ARG1, [err_mem]
    call die

; ---- byte buffers -----------------------------------------------------------------------------

; buf_put(ARG1 = buffer, ARG2 = bytes, ARG3 = count): append, doubling the capacity.
; Register allocation: rbx buffer, r12 source, r13 count.
buf_put:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  rax, [rbx + B_LEN]
    add  rax, r13
    cmp  rax, [rbx + B_CAP]
    jbe  .room
    mov  rcx, [rbx + B_CAP]
.double:
    test rcx, rcx
    jnz  .twice
    mov  ecx, 4096
    jmp  .fits
.twice:
    add  rcx, rcx
.fits:
    cmp  rax, rcx
    ja   .double
    mov  [rbx + B_CAP], rcx
    mov  ARG2, rcx
    mov  ARG1, [rbx + B_PTR]
    call xrealloc
    mov  [rbx + B_PTR], rax
.room:
    mov  rdi, [rbx + B_PTR]
    add  rdi, [rbx + B_LEN]
    mov  rsi, r12
    mov  rcx, r13
    rep  movsb
    add  [rbx + B_LEN], r13
    FUNC_END

; buf_lit(ARG1 = buffer, ARG2 = NUL-terminated text): append the text.
buf_lit:
    FUNC_BEGIN 0
    xor  eax, eax
.length:
    cmp  byte [ARG2 + rax], 0
    je   .counted
    inc  rax
    jmp  .length
.counted:
    mov  ARG3, rax
    call buf_put
    FUNC_END

; buf_int(ARG1 = buffer, ARG2 = signed integer): append it in decimal.
; Register allocation: rbx buffer; locals: 24 digit bytes.
buf_int:
    FUNC_BEGIN 32
    mov  rbx, ARG1
    mov  rax, ARG2
    lea  r8, [rsp + LOCALS + 24]        ; digits right to left
    mov  r9, rax
    test rax, rax
    jns  .digits
    neg  rax
.digits:
    xor  edx, edx
    mov  ecx, 10
    div  rcx
    add  dl, '0'
    dec  r8
    mov  [r8], dl
    test rax, rax
    jnz  .digits
    test r9, r9
    jns  .put
    dec  r8
    mov  byte [r8], '-'
.put:
    lea  rax, [rsp + LOCALS + 24]       ; (ARG3 is r8 on Windows)
    sub  rax, r8
    mov  ARG2, r8
    mov  ARG3, rax
    mov  ARG1, rbx
    call buf_put
    FUNC_END

; ---- JSON ---------------------------------------------------------------------------------------

; new_jnode(ARG1d = type) -> eax = node index (value 0, no children, no sibling).
new_jnode:
    FUNC_BEGIN 0
    mov  ebx, ARG1d
    mov  rax, [jn]
    cmp  rax, [jcap]
    jb   .room
    mov  rax, [jcap]
    add  rax, rax
    jnz  .grow
    mov  eax, 1024
.grow:
    mov  [jcap], rax
    imul ARG2, rax, J_SIZE
    mov  ARG1, [jnodes]
    call xrealloc
    mov  [jnodes], rax
.room:
    mov  rax, [jn]
    imul rdx, rax, J_SIZE
    add  rdx, [jnodes]
    mov  [rdx + J_TYPE], ebx
    mov  dword [rdx + J_ISINT], 0
    mov  qword [rdx + J_VAL], 0
    mov  qword [rdx + J_LEN], 0
    mov  qword [rdx + J_KEY], 0
    mov  qword [rdx + J_KEYLEN], 0
    mov  dword [rdx + J_CHILD], -1
    mov  dword [rdx + J_NEXT], -1
    inc  qword [jn]
    FUNC_END

; skip_ws - internal: advance [jp] over JSON whitespace. Clobbers rax, rcx.
skip_ws:
    mov  rax, [jp]
    mov  rcx, [jend]
.next:
    cmp  rax, rcx
    jae  .done
    cmp  byte [rax], ' '
    je   .skip
    cmp  byte [rax], 9
    je   .skip
    cmp  byte [rax], 10
    je   .skip
    cmp  byte [rax], 13
    jne  .done
.skip:
    inc  rax
    jmp  .next
.done:
    mov  [jp], rax
    ret

; HEX_DIGIT dst, scratch : shift the next hex digit at [rsi] into dst (rsi advanced), or jump to
; .bad (in the function that uses it) if it is not a hex digit.
%macro HEX_DIGIT 2
    movzx %2, byte [rsi]
    inc  rsi
    shl  %1, 4
    sub  %2, '0'
    cmp  %2, 9
    jbe  %%digit
    or   %2, 0x20                       ; 'A'-'0' | 0x20 = 'a'-'0'
    sub  %2, 'a' - '0'
    cmp  %2, 5
    ja   .bad
    add  %2, 10
%%digit:
    or   %1, %2
%endmacro

; hex4 - internal: rsi = 4 hex digits (r9 = end) -> ecx = their value, rsi advanced; CF set if
; they are not 4 hex digits. Clobbers rax, rcx.
hex4:
    lea  rax, [rsi + 4]
    cmp  rax, r9
    ja   .bad
    xor  ecx, ecx
%rep 4
    HEX_DIGIT ecx, eax
%endrep
    clc
    ret
.bad:
    stc
    ret

; parse_string - internal: [jp] at '"'. Decodes the string in place -> rax = text, rdx = length,
; [jp] past the closing quote; rax = 0 if it is not a valid string.
; Register allocation: rsi read cursor, rdi write cursor, r8 start, r9 end, r10/r11 UTF-8 checks.
; Clobbers rax, rcx, rdx, rsi, rdi, r8-r11.
parse_string:
    mov  rsi, [jp]
    inc  rsi
    mov  rdi, rsi
    mov  r8, rsi
    mov  r9, [jend]
.char:
    cmp  rsi, r9
    jae  .bad
    movzx eax, byte [rsi]
    cmp  eax, '"'
    je   .end
    cmp  eax, '\'
    je   .escape
    cmp  eax, 0x20
    jb   .bad                           ; control characters must be escaped
    cmp  eax, 0x80
    jae  .utf8
    mov  [rdi], al
    inc  rsi
    inc  rdi
    jmp  .char
.end:
    inc  rsi
    mov  [jp], rsi
    mov  rax, r8
    mov  rdx, rdi
    sub  rdx, r8
    ret
.bad:
    xor  eax, eax
    ret

.utf8:                                  ; r10 = continuation bytes, dl/dh = range of the 2nd
    mov  edx, 0xBF80                    ; dl = 0x80, dh = 0xBF
    cmp  eax, 0xC2
    jb   .bad
    mov  r10d, 1
    cmp  eax, 0xE0
    jb   .check
    mov  r10d, 2
    cmp  eax, 0xE0
    jne  .not_e0
    mov  dl, 0xA0
.not_e0:
    cmp  eax, 0xF0                      ; (ED A0..BF, encoded surrogates, pass as in Python's
    jb   .check                         ;  json, which decodes bytes with "surrogatepass")
    mov  r10d, 3
    cmp  eax, 0xF0
    jne  .not_f0
    mov  dl, 0x90
.not_f0:
    cmp  eax, 0xF4
    jb   .check
    ja   .bad
    mov  dh, 0x8F
.check:
    lea  rcx, [rsi + r10]
    cmp  rcx, r9
    jae  .bad
    movzx ecx, byte [rsi + 1]
    cmp  cl, dl
    jb   .bad
    cmp  cl, dh
    ja   .bad
    mov  r11d, 2
.continuation:
    cmp  r11, r10
    ja   .copy
    movzx ecx, byte [rsi + r11]
    and  ecx, 0xC0
    cmp  ecx, 0x80
    jne  .bad
    inc  r11
    jmp  .continuation
.copy:
    lea  rcx, [r10 + 1]
.copy_byte:
    mov  al, [rsi]
    mov  [rdi], al
    inc  rsi
    inc  rdi
    dec  rcx
    jnz  .copy_byte
    jmp  .char

.escape:
    inc  rsi
    cmp  rsi, r9
    jae  .bad
    movzx eax, byte [rsi]
    inc  rsi
    cmp  eax, '"'
    je   .store
    cmp  eax, '\'
    je   .store
    cmp  eax, '/'
    je   .store
    mov  ecx, 8
    cmp  eax, 'b'
    je   .store_cl
    mov  ecx, 12
    cmp  eax, 'f'
    je   .store_cl
    mov  ecx, 10
    cmp  eax, 'n'
    je   .store_cl
    mov  ecx, 13
    cmp  eax, 'r'
    je   .store_cl
    mov  ecx, 9
    cmp  eax, 't'
    je   .store_cl
    cmp  eax, 'u'
    jne  .bad
    call hex4
    jc   .bad
    mov  edx, ecx
    and  edx, 0xFC00
    cmp  edx, 0xD800                    ; a high surrogate followed by \u + a low one: one code
    jne  .encode
    lea  rax, [rsi + 6]
    cmp  rax, r9
    ja   .encode
    cmp  word [rsi], '\u'
    jne  .encode
    mov  r10d, ecx
    push rsi
    add  rsi, 2
    call hex4
    jc   .lone
    mov  edx, ecx
    and  edx, 0xFC00
    cmp  edx, 0xDC00
    jne  .lone
    add  rsp, 8                         ; keep the advanced cursor
    sub  r10d, 0xD800
    shl  r10d, 10
    lea  ecx, [r10 + rcx - 0xDC00 + 0x10000]
    jmp  .encode
.lone:                                  ; not a pair: the high surrogate alone
    pop  rsi
    mov  ecx, r10d
.encode:                                ; ecx = code point -> UTF-8 (lone surrogates as 3 bytes)
    cmp  ecx, 0x80
    jb   .store_cl
    cmp  ecx, 0x800
    jb   .two
    cmp  ecx, 0x10000
    jb   .three
    mov  eax, ecx
    shr  eax, 18
    or   al, 0xF0
    mov  [rdi], al
    mov  eax, ecx
    shr  eax, 12
    and  al, 0x3F
    or   al, 0x80
    mov  [rdi + 1], al
    mov  eax, ecx
    shr  eax, 6
    and  al, 0x3F
    or   al, 0x80
    mov  [rdi + 2], al
    and  cl, 0x3F
    or   cl, 0x80
    mov  [rdi + 3], cl
    add  rdi, 4
    jmp  .char
.three:
    mov  eax, ecx
    shr  eax, 12
    or   al, 0xE0
    mov  [rdi], al
    mov  eax, ecx
    shr  eax, 6
    and  al, 0x3F
    or   al, 0x80
    mov  [rdi + 1], al
    and  cl, 0x3F
    or   cl, 0x80
    mov  [rdi + 2], cl
    add  rdi, 3
    jmp  .char
.two:
    mov  eax, ecx
    shr  eax, 6
    or   al, 0xC0
    mov  [rdi], al
    and  cl, 0x3F
    or   cl, 0x80
    mov  [rdi + 1], cl
    add  rdi, 2
    jmp  .char
.store_cl:
    mov  eax, ecx
.store:
    mov  [rdi], al
    inc  rdi
    jmp  .char

; literal - internal: does the text at [jp] start with the NUL-terminated rdx? If so, advance
; [jp] past it and clear CF; else set CF. Clobbers rax, rcx, rdx.
literal:
    mov  rax, [jp]
.char:
    movzx ecx, byte [rdx]
    test ecx, ecx
    jz   .match
    cmp  rax, [jend]
    jae  .no
    cmp  cl, [rax]
    jne  .no
    inc  rax
    inc  rdx
    jmp  .char
.match:
    mov  [jp], rax
    clc
    ret
.no:
    stc
    ret

section RODATA
l_true:     db "true", 0
l_false:    db "false", 0
l_null:     db "null", 0
l_nan:      db "NaN", 0
l_inf:      db "Infinity", 0
section .text

; parse_value() -> eax = node index of the value at [jp], or -1 if it is not valid JSON.
; Register allocation: ebx the node, r12d the last child, r13/r14 the member key, r15 flags.
parse_value:
    FUNC_BEGIN 0
    call skip_ws
    mov  rsi, [jp]
    cmp  rsi, [jend]
    jae  .fail
    movzx eax, byte [rsi]
    cmp  eax, '{'
    je   .object
    cmp  eax, '['
    je   .array
    cmp  eax, '"'
    je   .string
    cmp  eax, '-'
    je   .number
    lea  ecx, [rax - '0']
    cmp  ecx, 9
    jbe  .number
    mov  ebx, J_TRUE
    lea  rdx, [l_true]
    cmp  eax, 't'
    je   .literal
    mov  ebx, J_FALSE
    lea  rdx, [l_false]
    cmp  eax, 'f'
    je   .literal
    mov  ebx, J_NULL
    lea  rdx, [l_null]
    cmp  eax, 'n'
    je   .literal
    mov  ebx, J_NUMBER
    lea  rdx, [l_nan]
    cmp  eax, 'N'
    je   .literal
    lea  rdx, [l_inf]
    cmp  eax, 'I'
    je   .literal
.fail:
    mov  eax, -1
    FUNC_END
.literal:
    call literal
    jc   .fail
    mov  ARG1d, ebx
    call new_jnode
    FUNC_END

.string:
    call parse_string
    test rax, rax
    jz   .fail
    mov  r13, rax
    mov  r14, rdx
    mov  ARG1d, J_STRING
    call new_jnode
    JNODE rdx, eax
    mov  [rdx + J_VAL], r13
    mov  [rdx + J_LEN], r14
    FUNC_END

.number:                                ; -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?
    xor  r12d, r12d                     ; negative
    cmp  byte [rsi], '-'
    jne  .int_part
    mov  r12d, 1
    inc  rsi
    mov  [jp], rsi
    lea  rdx, [l_inf]                   ; -Infinity
    call literal
    jnc  .not_int_node
    mov  rsi, [jp]
.int_part:
    mov  rdx, [jend]
    cmp  rsi, rdx
    jae  .fail
    xor  r13d, r13d                     ; value
    xor  r14d, r14d                     ; digits
    movzx eax, byte [rsi]
    sub  eax, '0'
    cmp  eax, 9
    ja   .fail
    test eax, eax
    jnz  .digits
    inc  rsi                            ; a single 0
    mov  r14d, 1
    jmp  .fraction
.digits:
    cmp  rsi, rdx
    jae  .fraction
    movzx eax, byte [rsi]
    sub  eax, '0'
    cmp  eax, 9
    ja   .fraction
    inc  r14
    cmp  r14, 18
    ja   .skip_digit
    imul r13, r13, 10
    add  r13, rax
.skip_digit:
    inc  rsi
    jmp  .digits
.fraction:
    mov  r15d, 1                        ; integer so far
    cmp  rsi, rdx
    jae  .number_done
    cmp  byte [rsi], '.'
    jne  .exponent
    xor  r15d, r15d
    inc  rsi
    call .some_digits
    jc   .fail
.exponent:
    cmp  rsi, rdx
    jae  .number_done
    movzx eax, byte [rsi]
    or   eax, 0x20
    cmp  eax, 'e'
    jne  .number_done
    xor  r15d, r15d
    inc  rsi
    cmp  rsi, rdx
    jae  .fail
    cmp  byte [rsi], '+'
    je   .sign
    cmp  byte [rsi], '-'
    jne  .exp_digits
.sign:
    inc  rsi
.exp_digits:
    call .some_digits
    jc   .fail
.number_done:
    mov  [jp], rsi
    cmp  r14, 18
    jbe  .fits
    mov  r13, BIG_INT
    jmp  .make_number
.fits:
    test r12d, r12d
    jz   .make_number
    neg  r13
.make_number:
    mov  ARG1d, J_NUMBER
    call new_jnode
    JNODE rdx, eax
    mov  [rdx + J_ISINT], r15d
    mov  [rdx + J_VAL], r13
    FUNC_END
.not_int_node:
    mov  ARG1d, J_NUMBER
    call new_jnode
    FUNC_END
; (local leaf) .some_digits: one or more digits at rsi (rdx = end); CF set if none.
.some_digits:
    mov  rcx, rsi
.more:
    cmp  rsi, rdx
    jae  .counted
    movzx eax, byte [rsi]
    sub  eax, '0'
    cmp  eax, 9
    ja   .counted
    inc  rsi
    jmp  .more
.counted:
    cmp  rsi, rcx
    je   .none
    clc
    ret
.none:
    stc
    ret

.array:
.object:
    inc  qword [jdepth]
    cmp  qword [jdepth], MAX_DEPTH
    ja   .fail
    xor  r15d, r15d                     ; r15 = 1 for an object
    cmp  byte [rsi], '{'
    jne  .container
    mov  r15d, 1
.container:
    inc  qword [jp]
    lea  ARG1d, [r15 + J_ARRAY]         ; J_ARRAY or J_OBJECT
    call new_jnode
    mov  ebx, eax
    mov  r12d, -1
    call skip_ws
    mov  rsi, [jp]
    cmp  rsi, [jend]
    jae  .fail
    movzx eax, byte [rsi]
    cmp  eax, ']'
    je   .empty_close
    cmp  eax, '}'
    jne  .element
.empty_close:                           ; "]" closes only an array, "}" only an object
    shl  r15d, 5                        ; ']' = 0x5D, '}' = 0x7D = ']' + 0x20
    lea  ecx, [r15 + ']']
    shr  r15d, 5
    cmp  eax, ecx
    jne  .fail
    inc  qword [jp]
    jmp  .container_done
.element:
    test r15d, r15d
    jz   .value
    call skip_ws                        ; member: "key" :
    mov  rsi, [jp]
    cmp  rsi, [jend]
    jae  .fail
    cmp  byte [rsi], '"'
    jne  .fail
    call parse_string
    test rax, rax
    jz   .fail
    mov  r13, rax
    mov  r14, rdx
    call skip_ws
    mov  rsi, [jp]
    cmp  rsi, [jend]
    jae  .fail
    cmp  byte [rsi], ':'
    jne  .fail
    inc  qword [jp]
.value:
    call parse_value
    test eax, eax
    js   .fail
    JNODE rcx, eax
    test r15d, r15d
    jz   .link
    mov  [rcx + J_KEY], r13
    mov  [rcx + J_KEYLEN], r14
.link:
    test r12d, r12d
    js   .first
    JNODE rdx, r12d
    mov  [rdx + J_NEXT], eax
    jmp  .linked
.first:
    JNODE rdx, ebx
    mov  [rdx + J_CHILD], eax
.linked:
    mov  r12d, eax
    JNODE rdx, ebx
    inc  qword [rdx + J_LEN]
    call skip_ws
    mov  rsi, [jp]
    cmp  rsi, [jend]
    jae  .fail
    movzx eax, byte [rsi]
    inc  qword [jp]
    cmp  eax, ','
    je   .element
    shl  r15d, 5
    lea  ecx, [r15 + ']']
    shr  r15d, 5
    cmp  eax, ecx
    jne  .fail
.container_done:
    dec  qword [jdepth]
    mov  eax, ebx
    FUNC_END

; json_parse(ARG1 = text, ARG2 = length) -> eax = root node, or -1 if the text is not one JSON
; value (whitespace around it allowed; a UTF-8 byte order mark is skipped). Strings are decoded
; in place, so the text is modified. The previous tree is discarded.
json_parse:
    FUNC_BEGIN 0
    add  ARG2, ARG1
    mov  [jend], ARG2
    mov  qword [jn], 0
    mov  qword [jdepth], 0
    lea  rax, [ARG1 + 3]                ; byte order mark EF BB BF
    cmp  rax, ARG2
    ja   .no_bom
    cmp  word [ARG1], 0xBBEF
    jne  .no_bom
    cmp  byte [ARG1 + 2], 0xBF
    jne  .no_bom
    add  ARG1, 3
.no_bom:
    mov  [jp], ARG1
    call parse_value
    test eax, eax
    js   .fail
    mov  ebx, eax
    call skip_ws
    mov  rax, [jp]
    cmp  rax, [jend]
    jne  .fail
    mov  eax, ebx
    FUNC_END
.fail:
    mov  eax, -1
    FUNC_END

; obj_get(ARG1d = object node, ARG2 = NUL-terminated key) -> eax = the LAST member with that
; key, or -1. Leaf; clobbers rax, rcx, rdx, r8-r11.
obj_get:
    push rbx
    movsxd r8, ARG1d
    mov  r10, ARG2
    mov  r9d, -1
    JNODE r11, r8d
    cmp  dword [r11 + J_TYPE], J_OBJECT
    jne  .done
    mov  r8d, [r11 + J_CHILD]
.member:
    test r8d, r8d
    js   .done
    JNODE r11, r8d
    mov  rax, [r11 + J_KEY]
    mov  rcx, [r11 + J_KEYLEN]
    xor  edx, edx
.char:
    cmp  rdx, rcx
    jae  .key_end
    movzx ebx, byte [r10 + rdx]
    test ebx, ebx
    jz   .next
    cmp  bl, [rax + rdx]
    jne  .next
    inc  rdx
    jmp  .char
.key_end:
    cmp  byte [r10 + rcx], 0
    jne  .next
    mov  r9d, r8d
.next:
    mov  r8d, [r11 + J_NEXT]
    jmp  .member
.done:
    mov  eax, r9d
    pop  rbx
    ret

; int_member(ARG1d = object, ARG2 = key) -> CF clear and rax = the value if the member exists
; and is a JSON integer, else CF set. Leaf; clobbers rax, rcx, rdx, r8-r11.
int_member:
    call obj_get
    test eax, eax
    js   .no
    JNODE rcx, eax
    cmp  dword [rcx + J_TYPE], J_NUMBER
    jne  .no
    cmp  dword [rcx + J_ISINT], 0
    je   .no
    mov  rax, [rcx + J_VAL]
    clc
    ret
.no:
    stc
    ret

; string_member(ARG1d = object, ARG2 = key) -> CF clear, rax = text, rdx = length if the member
; exists and is a string, else CF set. Leaf; clobbers rax, rcx, rdx, r8-r11.
string_member:
    call obj_get
    test eax, eax
    js   .no
    JNODE rcx, eax
    cmp  dword [rcx + J_TYPE], J_STRING
    jne  .no
    mov  rax, [rcx + J_VAL]
    mov  rdx, [rcx + J_LEN]
    clc
    ret
.no:
    stc
    ret

; status_index - internal: rax = text, rdx = length -> eax = 0..3 for new/paid/shipped/
; cancelled, -1 otherwise. Clobbers rax, rcx, rdx, r8, r9.
status_index:
    cmp  rdx, 10
    jae  .none
    lea  r8, [status_names]
    xor  r9d, r9d
.name:
    xor  ecx, ecx
.char:
    cmp  rcx, rdx
    jae  .end
    push rdx
    movzx edx, byte [rax + rcx]
    cmp  dl, [r8 + rcx]
    pop  rdx
    jne  .next
    cmp  byte [r8 + rcx], 0             ; (a NUL in the text must not match the padding)
    je   .next
    inc  rcx
    jmp  .char
.end:
    cmp  rcx, 15
    jae  .next
    cmp  byte [r8 + rcx], 0
    jne  .next
    mov  eax, r9d
    ret
.next:
    add  r8, 16
    inc  r9d
    cmp  r9d, 4
    jb   .name
.none:
    mov  eax, -1
    ret

; ---- customers and orders -----------------------------------------------------------------------

; cust_find - internal: rax = customer id -> rax = its table entry, or 0. Clobbers rcx, rdx, r8.
cust_find:
    mov  r8, rax
    mov  rcx, 0x9E3779B97F4A7C15
    imul rax, rcx
    shr  rax, 32
    mov  rdx, [cust_tab]
.probe:
    and  rax, [cust_mask]
    imul rcx, rax, CU_SIZE
    add  rcx, rdx
    cmp  qword [rcx + CU_USED], 0
    je   .absent
    cmp  [rcx + CU_KEY], r8
    je   .found
    inc  rax
    jmp  .probe
.found:
    mov  rax, rcx
    ret
.absent:
    xor  eax, eax
    ret

; read_file(ARG1 = path) -> rax = buffer, rdx = length; rax = 0 if the file cannot be opened.
; Register allocation: rbx FILE*, r12 buffer, r13 length, r14 capacity.
read_file:
    FUNC_BEGIN 0
    lea  ARG2, [mode_rb]
    CCALL fopen
    test rax, rax
    jz   .done
    mov  rbx, rax
    xor  r12d, r12d
    xor  r13d, r13d
    xor  r14d, r14d
.read:
    cmp  r13, r14
    jb   .room
    lea  r14, [r14 * 2 + 65536]
    mov  ARG1, r12
    mov  ARG2, r14
    call xrealloc
    mov  r12, rax
.room:
    lea  ARG1, [r12 + r13]
    mov  ARG2d, 1
    mov  ARG3, r14
    sub  ARG3, r13
    mov  ARG4, rbx
    CCALL fread
    add  r13, rax
    test rax, rax
    jnz  .read
    mov  ARG1, rbx
    CCALL fclose
    mov  rax, r12
    mov  rdx, r13
.done:
    FUNC_END

; load_customers(ARG1 = path): the ids of {"customers":[{"id":...}, ...]} into the hash table.
; Register allocation: rbx array node, r12 element, r13 capacity.
load_customers:
    FUNC_BEGIN 0
    call read_file
    test rax, rax
    jz   .bad
    mov  ARG1, rax
    mov  ARG2, rdx
    call json_parse
    test eax, eax
    js   .bad
    mov  ARG1d, eax
    lea  ARG2, [k_customers]
    call obj_get
    test eax, eax
    js   .bad
    mov  ebx, eax
    JNODE rax, ebx
    cmp  dword [rax + J_TYPE], J_ARRAY
    jne  .bad
    mov  rcx, [rax + J_LEN]             ; slots: a power of two >= 2 x customers
    lea  rcx, [rcx * 2 + 16]
    mov  r13d, 16
.slots:
    cmp  r13, rcx
    jae  .sized
    add  r13, r13
    jmp  .slots
.sized:
    lea  rax, [r13 - 1]
    mov  [cust_mask], rax
    mov  ARG1, r13
    mov  ARG2d, CU_SIZE
    CCALL calloc
    test rax, rax
    jz   .bad
    mov  [cust_tab], rax
    JNODE rax, ebx
    mov  r12d, [rax + J_CHILD]
.customer:
    test r12d, r12d
    js   .done
    mov  ARG1d, r12d
    lea  ARG2, [k_id]
    call int_member
    jc   .next
    mov  r8, rax                        ; insert (a repeated id stays one entry)
    mov  rcx, 0x9E3779B97F4A7C15
    imul rax, rcx
    shr  rax, 32
.probe:
    and  rax, [cust_mask]
    imul rcx, rax, CU_SIZE
    add  rcx, [cust_tab]
    cmp  qword [rcx + CU_USED], 0
    je   .insert
    cmp  [rcx + CU_KEY], r8
    je   .next
    inc  rax
    jmp  .probe
.insert:
    mov  [rcx + CU_KEY], r8
    mov  qword [rcx + CU_USED], 1
.next:
    JNODE rax, r12d
    mov  r12d, [rax + J_NEXT]
    jmp  .customer
.done:
    FUNC_END
.bad:
    lea  ARG1, [err_customers]
    call die

; apply_create(ARG1 = id, ARG2 = customer id, ARG3 = lines (16 bytes each), ARG4d = count):
; store a new order with status new, add it to its customer's list and advance next_id.
; Register allocation: rbx id, r12 customer, r13 lines, r14 count, r15 record.
apply_create:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  r14d, ARG4d
    test rbx, rbx
    jle  .done
    cmp  rbx, [order_cap]               ; make room for index id - 1
    jbe  .room
    mov  rax, [order_cap]
.grow:
    lea  rax, [rax * 2 + 1024]
    cmp  rbx, rax
    ja   .grow
    mov  r15, rax
    mov  ARG1, [orders]
    imul ARG2, rax, O_SIZE
    call xrealloc
    mov  [orders], rax
    imul rdi, [order_cap], O_SIZE       ; zero the new records
    add  rdi, rax
    mov  rcx, r15
    sub  rcx, [order_cap]
    imul rcx, rcx, O_SIZE
    xor  eax, eax
    rep  stosb
    mov  [order_cap], r15
.room:
    lea  r15, [rbx - 1]
    imul r15, r15, O_SIZE
    add  r15, [orders]
    mov  [r15 + O_CUST], r12
    mov  [r15 + O_LINES], r13
    mov  [r15 + O_NLINES], r14d
    xor  eax, eax                       ; total_qty
    xor  ecx, ecx
.total:
    cmp  ecx, r14d
    jae  .totalled
    mov  rdx, rcx
    shl  rdx, 4
    add  eax, [r13 + rdx + 8]
    inc  ecx
    jmp  .total
.totalled:
    mov  [r15 + O_TOTAL], eax
    mov  dword [r15 + O_STATUS], 0
    mov  dword [r15 + O_USED], 1
    lea  rax, [rbx + 1]
    cmp  rax, [next_id]
    jbe  .listed_id
    mov  [next_id], rax
.listed_id:
    mov  rax, r12                       ; append the id to the customer's list
    call cust_find
    test rax, rax
    jz   .done
    mov  r15, rax
    mov  eax, [r15 + CU_N]
    cmp  eax, [r15 + CU_CAP]
    jb   .append
    mov  eax, [r15 + CU_CAP]
    lea  eax, [rax * 2 + 8]
    mov  [r15 + CU_CAP], eax
    lea  ARG2, [rax * 4]
    mov  ARG1, [r15 + CU_LIST]
    call xrealloc
    mov  [r15 + CU_LIST], rax
.append:
    mov  eax, [r15 + CU_N]
    mov  rcx, [r15 + CU_LIST]
    mov  [rcx + rax * 4], ebx
    inc  dword [r15 + CU_N]
.done:
    FUNC_END

; order_record - internal: rax = id -> rax = its record, or 0 if there is no such order.
; Clobbers rcx.
order_record:
    test rax, rax
    jle  .none
    cmp  rax, [order_cap]
    ja   .none
    dec  rax
    imul rax, rax, O_SIZE
    add  rax, [orders]
    cmp  dword [rax + O_USED], 0
    je   .none
    ret
.none:
    xor  eax, eax
    ret

; lines_from_json(ARG1d = lines array node) -> rax = a new array of 16-byte lines (SKU, qty),
; rdx = count. The array has been validated (objects with a string sku and an integer qty).
; Register allocation: rbx element, r12 lines, r13 count.
lines_from_json:
    FUNC_BEGIN 0
    JNODE rax, ARG1d
    mov  ebx, [rax + J_CHILD]
    mov  r13, [rax + J_LEN]
    xor  ARG1d, ARG1d
    mov  rax, r13
    shl  rax, 4
    lea  ARG2, [rax + 16]
    call xrealloc
    mov  r12, rax
    xor  r14d, r14d
.line:
    test ebx, ebx
    js   .done
    mov  ARG1d, ebx
    lea  ARG2, [k_sku]
    call string_member
    mov  r15, r14
    shl  r15, 4
    add  r15, r12
    mov  qword [r15], 0
    jc   .sku_copied
    cmp  rdx, 8
    ja   .sku_copied
    mov  rcx, rdx                       ; (always 8 bytes once validated)
    mov  rsi, rax
    mov  rdi, r15
    rep  movsb
.sku_copied:
    mov  ARG1d, ebx
    lea  ARG2, [k_qty]
    call int_member
    mov  [r15 + 8], rax
    inc  r14
    JNODE rax, ebx
    mov  ebx, [rax + J_NEXT]
    jmp  .line
.done:
    mov  rax, r12
    mov  rdx, r13
    FUNC_END

; replay(ARG1 = journal path): apply every complete line of the journal, if it exists.
; Register allocation: rbx line start, r12 end of the data, r13 line end, r14 root, r15 order.
replay:
    FUNC_BEGIN 0
    call read_file
    test rax, rax
    jz   .done
    mov  rbx, rax
    lea  r12, [rax + rdx]
.line:
    mov  r13, rbx
.find_newline:
    cmp  r13, r12
    jae  .done                          ; (a last line without "\n" is ignored)
    cmp  byte [r13], 10
    je   .have_line
    inc  r13
    jmp  .find_newline
.have_line:
    mov  ARG1, rbx
    mov  ARG2, r13
    sub  ARG2, rbx
    call json_parse
    test eax, eax
    js   .next
    mov  r14d, eax
    mov  ARG1d, r14d
    lea  ARG2, [k_op]
    call string_member
    jc   .next
    cmp  rdx, 6
    jne  .status_op
    cmp  dword [rax], 'crea'
    jne  .status_op
    cmp  word [rax + 4], 'te'
    jne  .status_op
    mov  ARG1d, r14d                    ; {"op":"create","order":{...}}
    lea  ARG2, [k_order]
    call obj_get
    test eax, eax
    js   .next
    mov  r15d, eax
    mov  ARG1d, r15d
    lea  ARG2, [k_lines]
    call obj_get
    test eax, eax
    js   .next
    mov  ARG1d, eax
    call lines_from_json
    push rdx
    push rax
    mov  ARG1d, r15d
    lea  ARG2, [k_customer_id]
    call int_member
    mov  r14, rax
    mov  ARG1d, r15d
    lea  ARG2, [k_id]
    call int_member
    pop  r8                             ; lines
    pop  r9                             ; count
    mov  ARG1, rax
    mov  ARG2, r14
    mov  ARG3, r8
    mov  ARG4d, r9d
    call apply_create
    mov  ARG1d, r15d                    ; the status as written (normally "new")
    lea  ARG2, [k_status]
    call string_member
    jc   .next
    call status_index
    test eax, eax
    js   .next
    mov  r14d, eax
    mov  ARG1d, r15d
    lea  ARG2, [k_id]
    call int_member
    call order_record
    test rax, rax
    jz   .next
    mov  [rax + O_STATUS], r14d
    jmp  .next
.status_op:                             ; {"op":"status","id":7,"status":"paid"}
    mov  ARG1d, r14d
    lea  ARG2, [k_status]
    call string_member
    jc   .next
    call status_index
    test eax, eax
    js   .next
    mov  r15d, eax
    mov  ARG1d, r14d
    lea  ARG2, [k_id]
    call int_member
    jc   .next
    call order_record
    test rax, rax
    jz   .next
    mov  [rax + O_STATUS], r15d
.next:
    lea  rbx, [r13 + 1]
    jmp  .line
.done:
    FUNC_END

; put_order(ARG1 = buffer, ARG2 = id): the order's JSON.
; Register allocation: rbx buffer, r12 id, r13 record, r14 line index, r15 line.
put_order:
    FUNC_BEGIN 16
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  rax, r12
    call order_record
    mov  r13, rax
    mov  ARG1, rbx
    lea  ARG2, [j_id]
    call buf_lit
    mov  ARG1, rbx
    mov  ARG2, r12
    call buf_int
    mov  ARG1, rbx
    lea  ARG2, [j_customer]
    call buf_lit
    mov  ARG1, rbx
    mov  ARG2, [r13 + O_CUST]
    call buf_int
    mov  ARG1, rbx
    lea  ARG2, [j_status]
    call buf_lit
    mov  eax, [r13 + O_STATUS]
    shl  eax, 4
    lea  ARG2, [status_names]
    add  ARG2, rax
    mov  ARG1, rbx
    call buf_lit
    mov  ARG1, rbx
    lea  ARG2, [j_lines]
    call buf_lit
    xor  r14d, r14d
.line:
    cmp  r14d, [r13 + O_NLINES]
    jae  .lines_done
    test r14d, r14d
    jz   .first
    mov  ARG1, rbx
    lea  ARG2, [j_comma]
    call buf_lit
.first:
    mov  r15, r14
    shl  r15, 4
    add  r15, [r13 + O_LINES]
    mov  ARG1, rbx
    lea  ARG2, [j_sku]
    call buf_lit
    mov  ARG1, rbx
    mov  ARG2, r15
    mov  ARG3d, 8
    call buf_put
    mov  ARG1, rbx
    lea  ARG2, [j_qty]
    call buf_lit
    mov  ARG1, rbx
    mov  ARG2, [r15 + 8]
    call buf_int
    mov  ARG1, rbx
    lea  ARG2, [j_close]
    call buf_lit
    inc  r14d
    jmp  .line
.lines_done:
    mov  ARG1, rbx
    lea  ARG2, [j_total]
    call buf_lit
    mov  ARG1, rbx
    mov  ARG2d, [r13 + O_TOTAL]
    call buf_int
    mov  ARG1, rbx
    lea  ARG2, [j_close]
    call buf_lit
    FUNC_END

; write_journal: append jline to the journal and flush it to the operating system.
write_journal:
    FUNC_BEGIN 0
    mov  ARG1, [jline + B_PTR]
    mov  ARG2d, 1
    mov  ARG3, [jline + B_LEN]
    mov  ARG4, [journal]
    CCALL fwrite
    mov  ARG1, [journal]
    CCALL fflush
    FUNC_END

; ---- HTTP ---------------------------------------------------------------------------------------

; span_is(ARG1 = text, ARG2 = length, ARG3 = NUL-terminated literal) -> eax = 1 if equal.
; span_starts: the same, but the text only has to start with the literal.
; Leaf; clobbers rax, rcx, r8-r11.
span_starts:
    mov  r11d, 1
    jmp  span_compare
span_is:
    xor  r11d, r11d
span_compare:
    mov  r10, ARG3
    mov  r9, ARG2
    mov  r8, ARG1
    xor  eax, eax
.char:
    movzx ecx, byte [r10 + rax]
    test ecx, ecx
    jz   .literal_end
    cmp  rax, r9
    jae  .no
    cmp  cl, [r8 + rax]
    jne  .no
    inc  rax
    jmp  .char
.literal_end:
    test r11d, r11d
    jnz  .yes
    cmp  rax, r9
    jne  .no
.yes:
    mov  eax, 1
    ret
.no:
    xor  eax, eax
    ret

; path_id - internal: rsi = text, rcx = length -> rax = the decimal id (1-18 ASCII digits), or
; -1. Clobbers rax, rdx, r8.
path_id:
    mov  rax, -1
    test rcx, rcx
    jz   .done
    cmp  rcx, 18
    ja   .done
    xor  eax, eax
    xor  r8d, r8d
.digit:
    movzx edx, byte [rsi + r8]
    sub  edx, '0'
    cmp  edx, 9
    ja   .bad
    imul rax, rax, 10
    add  rax, rdx
    inc  r8
    cmp  r8, rcx
    jb   .digit
.done:
    ret
.bad:
    mov  rax, -1
    ret

; send_all(ARG1 = bytes, ARG2 = count): send everything to the client (errors end it).
; Register allocation: rbx cursor, r12 bytes left.
send_all:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
.send:
    test r12, r12
    jz   .done
    mov  ARG1, [client]
    mov  ARG2, rbx
    mov  ARG3, r12
    mov  ARG4d, SEND_FLAGS
    CCALL send
    SSIZE_RESULT
    test rax, rax
    jle  .done
    add  rbx, rax
    sub  r12, rax
    jmp  .send
.done:
    FUNC_END

; respond(ARG1 = status line, ARG2 = content type, ARG3 = Location order id or 0): send the
; head and body_out in one piece. Register allocation: rbx status, r12 type, r13 location.
respond:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  qword [resp + B_LEN], 0
    %macro RESP_LIT 1
        lea  ARG1, [resp]
        lea  ARG2, [%1]
        call buf_lit
    %endmacro
    RESP_LIT h_http
    lea  ARG1, [resp]
    mov  ARG2, rbx
    call buf_lit
    RESP_LIT h_type
    lea  ARG1, [resp]
    mov  ARG2, r12
    call buf_lit
    RESP_LIT h_length
    lea  ARG1, [resp]
    mov  ARG2, [body_out + B_LEN]
    call buf_int
    RESP_LIT h_crlf
    test r13, r13
    jz   .no_location
    RESP_LIT h_location
    lea  ARG1, [resp]
    mov  ARG2, r13
    call buf_int
    RESP_LIT h_crlf
.no_location:
    RESP_LIT h_close
    lea  ARG1, [resp]
    mov  ARG2, [body_out + B_PTR]
    mov  ARG3, [body_out + B_LEN]
    call buf_put
    mov  ARG1, [resp + B_PTR]
    mov  ARG2, [resp + B_LEN]
    call send_all
    FUNC_END

; error(ARG1 = status line, ARG2 = code): {"error":"<code>"}.
error:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  qword [body_out + B_LEN], 0
    lea  ARG1, [body_out]
    lea  ARG2, [j_error1]
    call buf_lit
    lea  ARG1, [body_out]
    mov  ARG2, r12
    call buf_lit
    lea  ARG1, [body_out]
    lea  ARG2, [j_error2]
    call buf_lit
    mov  ARG1, rbx
    lea  ARG2, [ct_json]
    xor  ARG3d, ARG3d
    call respond
    FUNC_END

; ERROR status, code : answer with an error and return from the handler (FUNC_END).
%macro ERROR 2
    lea  ARG1, [%1]
    lea  ARG2, [%2]
    call error
    FUNC_END
%endmacro

; read_request() -> eax = 1 once the request line, headers and body are in req, 0 if the client
; went away first. Sets method, target, req_hdr and req_body_len.
; Register allocation: rbx search start, r12 header end, r13 bytes needed.
read_request:
    FUNC_BEGIN 16
    mov  qword [req + B_LEN], 0
    xor  ebx, ebx
.receive:
    call recv_more
    test eax, eax
    jz   .gone
    mov  rcx, [req + B_PTR]             ; look for "\r\n\r\n"
    mov  rdx, [req + B_LEN]
.find:
    lea  rax, [rbx + 4]
    cmp  rax, rdx
    ja   .receive
    cmp  dword [rcx + rbx], 0x0A0D0A0D
    je   .headers
    inc  rbx
    jmp  .find
.headers:
    lea  r12, [rbx + 4]
    mov  [req_hdr], r12
    mov  rsi, [req + B_PTR]
    mov  [rsp + LOCALS], rsi            ; (the body may move the buffer: see .complete)             ; request line: METHOD SP target SP version
    mov  [method], rsi
    xor  ecx, ecx
.method:
    cmp  rcx, rbx
    jae  .malformed
    cmp  byte [rsi + rcx], ' '
    je   .method_end
    inc  rcx
    jmp  .method
.method_end:
    mov  [method + 8], rcx
    lea  rdx, [rsi + rcx + 1]
    mov  [target], rdx
    xor  ecx, ecx
.target:
    lea  rax, [rdx + rcx]
    sub  rax, rsi
    cmp  rax, rbx
    jae  .target_end
    cmp  byte [rdx + rcx], ' '
    je   .target_end
    cmp  byte [rdx + rcx], 13
    je   .target_end
    inc  rcx
    jmp  .target
.target_end:
    mov  [target + 8], rcx
    xor  r13d, r13d                     ; Content-Length, case-insensitive (the first one)
    xor  ecx, ecx
.header_line:                           ; rcx = offset of a line start
    cmp  rcx, rbx
    jae  .have_length
    cmp  byte [rsi + rcx], 10
    jne  .next_char
    inc  rcx
    lea  rax, [rcx + 15]
    cmp  rax, rbx
    ja   .have_length
    xor  edx, edx
    lea  r9, [rsi + rcx]
.name:
    movzx eax, byte [r9 + rdx]
    lea  r8d, [rax - 'A']
    cmp  r8d, 25
    ja   .lower
    or   eax, 0x20
.lower:
    lea  r8, [h_content_len]
    cmp  al, [r8 + rdx]
    jne  .header_line
    inc  rdx
    cmp  rdx, 15
    jb   .name
    add  rcx, 15
.spaces:
    cmp  byte [rsi + rcx], ' '
    je   .space
    cmp  byte [rsi + rcx], 9
    jne  .length
.space:
    inc  rcx
    jmp  .spaces
.length:
    movzx eax, byte [rsi + rcx]
    sub  eax, '0'
    cmp  eax, 9
    ja   .have_length
    imul r13, r13, 10
    add  r13, rax
    inc  rcx
    jmp  .length
.next_char:
    inc  rcx
    jmp  .header_line
.have_length:
    mov  [req_body_len], r13
    add  r13, r12                       ; bytes needed in all
.body:
    cmp  [req + B_LEN], r13
    jae  .complete
    call recv_more
    test eax, eax
    jz   .gone
    jmp  .body
.complete:
    mov  rax, [req + B_PTR]             ; rebase method and target if the buffer moved
    sub  rax, [rsp + LOCALS]
    add  [method], rax
    add  [target], rax
    mov  eax, 1
    FUNC_END
.malformed:
    mov  qword [method + 8], 0
    mov  qword [target + 8], 0
    jmp  .have_length
.gone:
    xor  eax, eax
    FUNC_END

; recv_more() -> eax = 1 if more bytes arrived in req, 0 at the end or on an error.
recv_more:
    FUNC_BEGIN 0
    mov  rax, [req + B_CAP]
    sub  rax, [req + B_LEN]
    cmp  rax, 4096
    jae  .room
    mov  rax, [req + B_CAP]
    lea  rax, [rax * 2 + 65536]
    mov  [req + B_CAP], rax
    mov  ARG2, rax
    mov  ARG1, [req + B_PTR]
    call xrealloc
    mov  [req + B_PTR], rax
.room:
    mov  ARG2, [req + B_PTR]
    add  ARG2, [req + B_LEN]
    mov  ARG3, [req + B_CAP]
    sub  ARG3, [req + B_LEN]
    mov  ARG1, [client]
    xor  ARG4d, ARG4d
    CCALL recv
    SSIZE_RESULT
    test rax, rax
    jle  .end
    add  [req + B_LEN], rax
    mov  eax, 1
    FUNC_END
.end:
    xor  eax, eax
    FUNC_END

; ---- routes -------------------------------------------------------------------------------------

; handle_request: route the request in req and answer it.
handle_request:
    FUNC_BEGIN 0
    mov  qword [body_out + B_LEN], 0
    mov  ARG1, [method]
    mov  ARG2, [method + 8]
    lea  ARG3, [m_get]
    call span_is
    test eax, eax
    jnz  .get
    mov  ARG1, [method]
    mov  ARG2, [method + 8]
    lea  ARG3, [m_post]
    call span_is
    test eax, eax
    jnz  .post
    mov  ARG1, [method]
    mov  ARG2, [method + 8]
    lea  ARG3, [m_patch]
    call span_is
    test eax, eax
    jnz  .patch
    ERROR st_404, e_not_found           ; any other method (its body has been read)
.get:
    call do_get
    FUNC_END
.post:
    call do_post
    FUNC_END
.patch:
    call do_patch
    FUNC_END

; do_get: /shutdown, /orders/<id>, /customers/<id>/orders?limit=N.
; Register allocation: rbx path, r12 path length, r13 query, r14 query length, r15 id / entry.
do_get:
    FUNC_BEGIN 16
    mov  rbx, [target]                  ; path and query
    mov  rcx, [target + 8]
    xor  r12d, r12d
.find_query:
    cmp  r12, rcx
    jae  .no_query
    cmp  byte [rbx + r12], '?'
    je   .query
    inc  r12
    jmp  .find_query
.no_query:
    xor  r14d, r14d
    lea  r13, [rbx + r12]
    jmp  .split
.query:
    lea  r13, [rbx + r12 + 1]
    mov  r14, rcx
    sub  r14, r12
    dec  r14
.split:
    mov  ARG1, rbx
    mov  ARG2, r12
    lea  ARG3, [p_shutdown]
    call span_is
    test eax, eax
    jnz  .shutdown
    mov  ARG1, rbx
    mov  ARG2, r12
    lea  ARG3, [p_orders_slash]
    call span_starts
    test eax, eax
    jnz  .order
    mov  ARG1, rbx
    mov  ARG2, r12
    lea  ARG3, [p_customers]
    call span_starts
    test eax, eax
    jnz  .customer
.not_found:
    ERROR st_404, e_not_found

.shutdown:
    lea  ARG1, [body_out]
    lea  ARG2, [t_bye]
    call buf_lit
    lea  ARG1, [st_200]
    lea  ARG2, [ct_text]
    xor  ARG3d, ARG3d
    call respond
    mov  qword [stop], 1
    FUNC_END

.order:                                 ; /orders/<id>
    lea  rsi, [rbx + 8]
    lea  rcx, [r12 - 8]
    call path_id
    mov  r15, rax
    call order_record
    test rax, rax
    jz   .not_found
    mov  ARG2, r15
    lea  ARG1, [body_out]
    call put_order
    lea  ARG1, [st_200]
    lea  ARG2, [ct_json]
    xor  ARG3d, ARG3d
    call respond
    FUNC_END

.customer:                              ; /customers/<id>/orders
    lea  rsi, [rbx + 11]
    lea  rdx, [r12 - 11]
    xor  ecx, ecx
.id_end:
    cmp  rcx, rdx
    jae  .not_found
    cmp  byte [rsi + rcx], '/'
    je   .id_ended
    inc  rcx
    jmp  .id_end
.id_ended:
    mov  [rsp + LOCALS], rcx
    sub  rdx, rcx                       ; the rest must be exactly "/orders"
    lea  ARG1, [rsi + rcx]
    mov  ARG2, rdx
    lea  ARG3, [p_orders]
    call span_is
    test eax, eax
    jz   .not_found
    lea  rsi, [rbx + 11]
    mov  rcx, [rsp + LOCALS]
    call path_id
    mov  [rsp + LOCALS + 8], rax        ; customer id
    cmp  rax, -1
    je   .not_found
    call cust_find
    test rax, rax
    jz   .not_found                     ; unknown customer: before limit
    mov  r15, rax
    mov  ARG1, r13
    mov  ARG2, r14
    call parse_limit
    test rax, rax
    js   .bad_limit
    mov  r14, rax                       ; limit
    lea  ARG1, [body_out]               ; {"customer_id":N,"orders":[...]} highest id first
    lea  ARG2, [j_list1]
    call buf_lit
    lea  ARG1, [body_out]
    mov  ARG2, [rsp + LOCALS + 8]
    call buf_int
    lea  ARG1, [body_out]
    lea  ARG2, [j_list2]
    call buf_lit
    mov  r12d, [r15 + CU_N]             ; index after the next one to print
    xor  r13d, r13d                     ; printed
.list:
    test r12d, r12d
    jz   .listed
    cmp  r13, r14
    jae  .listed
    test r13, r13
    jz   .first
    lea  ARG1, [body_out]
    lea  ARG2, [j_comma]
    call buf_lit
.first:
    dec  r12d
    mov  rax, [r15 + CU_LIST]
    mov  ARG2d, [rax + r12 * 4]
    lea  ARG1, [body_out]
    call put_order
    inc  r13
    jmp  .list
.listed:
    lea  ARG1, [body_out]
    lea  ARG2, [j_list3]
    call buf_lit
    lea  ARG1, [st_200]
    lea  ARG2, [ct_json]
    xor  ARG3d, ARG3d
    call respond
    FUNC_END
.bad_limit:
    ERROR st_400, e_bad_request

; url_byte - internal: rsi = cursor, rdx = end (rsi < rdx) -> eax = the next decoded byte of a
; query component ('+' is a space, %XX a byte; a bad % stays as is), rsi advanced.
; Clobbers rax, rcx, r8.
url_byte:
    movzx eax, byte [rsi]
    inc  rsi
    cmp  eax, '+'
    jne  .not_plus
    mov  eax, ' '
    ret
.not_plus:
    cmp  eax, '%'
    jne  .done
    lea  rcx, [rsi + 2]
    cmp  rcx, rdx
    ja   .done
    push rsi                            ; (a bad %XX: the '%' alone)
    xor  r8d, r8d
%rep 2
    HEX_DIGIT r8d, ecx
%endrep
    add  rsp, 8
    mov  eax, r8d
    ret
.bad:
    pop  rsi
    mov  eax, '%'
.done:
    ret

; parse_limit(ARG1 = query, ARG2 = length) -> rax = the limit (default 10), or -1 if the last
; "limit" value is not a decimal integer 1-100. Pairs split at '&', key and value at the first
; '=' (no '=': an empty value), both URL-decoded; empty pairs are skipped.
; Register allocation: rbx pair start, r12 query end, r13/r14 the last limit value (start, end),
; r15 1 once a limit was seen.
parse_limit:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    lea  r12, [ARG1 + ARG2]
    xor  r15d, r15d
.pair:
    cmp  rbx, r12
    jae  .pairs_done
    mov  r9, rbx                        ; r9 = pair end ('&' or the end)
.pair_end:
    cmp  r9, r12
    jae  .have_pair
    cmp  byte [r9], '&'
    je   .have_pair
    inc  r9
    jmp  .pair_end
.have_pair:
    cmp  r9, rbx
    je   .next_pair                     ; empty
    mov  r10, rbx                       ; r10 = key end ('=' or the pair end)
.key_end:
    cmp  r10, r9
    jae  .have_key
    cmp  byte [r10], '='
    je   .have_key
    inc  r10
    jmp  .key_end
.have_key:
    mov  rsi, rbx                       ; decoded key == "limit"?
    mov  rdx, r10
    lea  r11, [k_limit]
.key_char:
    cmp  rsi, rdx
    jae  .key_done
    cmp  byte [r11], 0
    je   .next_pair
    call url_byte
    cmp  al, [r11]
    jne  .next_pair
    inc  r11
    jmp  .key_char
.key_done:
    cmp  byte [r11], 0
    jne  .next_pair
    mov  r15d, 1
    lea  r13, [r10 + 1]                 ; the value: after '=', or empty
    cmp  r10, r9
    jb   .value
    mov  r13, r9
.value:
    mov  r14, r9
.next_pair:
    lea  rbx, [r9 + 1]
    jmp  .pair
.pairs_done:
    mov  eax, 10
    test r15d, r15d
    jz   .done
    mov  rsi, r13                       ; decimal digits, value saturated above 100
    mov  rdx, r14
    xor  r9d, r9d
    xor  r10d, r10d                     ; digits
.digit:
    cmp  rsi, rdx
    jae  .digits_done
    call url_byte
    sub  eax, '0'
    cmp  eax, 9
    ja   .bad
    inc  r10
    imul r9, r9, 10
    add  r9, rax
    cmp  r9, 1000
    jbe  .digit
    mov  r9d, 1000
    jmp  .digit
.digits_done:
    test r10, r10
    jz   .bad
    test r9, r9
    jz   .bad
    cmp  r9, 100
    ja   .bad
    mov  rax, r9
.done:
    FUNC_END
.bad:
    mov  rax, -1
    FUNC_END

; do_post: POST /orders - validate, create, journal, 201.
; Register allocation: rbx root, r12 lines array, r13 customer id, r14 element, r15 count.
do_post:
    FUNC_BEGIN 0
    mov  ARG1, [target]
    mov  ARG2, [target + 8]
    lea  ARG3, [p_orders]
    call span_is
    test eax, eax
    jnz  .route_ok
    ERROR st_404, e_not_found
.route_ok:
    mov  ARG1, [req + B_PTR]            ; 400: not JSON, not an object, wrong member types
    add  ARG1, [req_hdr]
    mov  ARG2, [req_body_len]
    call json_parse
    test eax, eax
    js   .bad_request
    mov  ebx, eax
    JNODE rax, ebx
    cmp  dword [rax + J_TYPE], J_OBJECT
    jne  .bad_request
    mov  ARG1d, ebx
    lea  ARG2, [k_customer_id]
    call int_member
    jc   .bad_request
    mov  r13, rax
    mov  ARG1d, ebx
    lea  ARG2, [k_lines]
    call obj_get
    test eax, eax
    js   .bad_request
    mov  r12d, eax
    JNODE rax, r12d
    cmp  dword [rax + J_TYPE], J_ARRAY
    jne  .bad_request
    mov  r15, [rax + J_LEN]
    mov  r14d, [rax + J_CHILD]
.check_line:
    test r14d, r14d
    js   .types_ok
    JNODE rax, r14d
    cmp  dword [rax + J_TYPE], J_OBJECT
    jne  .bad_request
    mov  ARG1d, r14d
    lea  ARG2, [k_sku]
    call string_member
    jc   .bad_request
    mov  ARG1d, r14d
    lea  ARG2, [k_qty]
    call int_member
    jc   .bad_request
    JNODE rax, r14d
    mov  r14d, [rax + J_NEXT]
    jmp  .check_line
.types_ok:
    mov  rax, r13                       ; 422s, in the spec's order
    call cust_find
    test rax, rax
    jnz  .customer_ok
    ERROR st_422, e_unknown_cust
.customer_ok:
    test r15, r15
    jz   .bad_lines
    cmp  r15, 50
    jbe  .lines_ok
.bad_lines:
    ERROR st_422, e_invalid_lines
.lines_ok:
    JNODE rax, r12d
    mov  r14d, [rax + J_CHILD]
.check_values:
    test r14d, r14d
    js   .valid
    mov  ARG1d, r14d                    ; sku: ^[A-Z]{3}-[0-9]{4}$
    lea  ARG2, [k_sku]
    call string_member
    cmp  rdx, 8
    jne  .bad_sku
    xor  ecx, ecx
.sku_letter:
    movzx edx, byte [rax + rcx]
    sub  edx, 'A'
    cmp  edx, 25
    ja   .bad_sku
    inc  ecx
    cmp  ecx, 3
    jb   .sku_letter
    cmp  byte [rax + 3], '-'
    jne  .bad_sku
    mov  ecx, 4
.sku_digit:
    movzx edx, byte [rax + rcx]
    sub  edx, '0'
    cmp  edx, 9
    ja   .bad_sku
    inc  ecx
    cmp  ecx, 8
    jb   .sku_digit
    mov  ARG1d, r14d                    ; qty: 1..999
    lea  ARG2, [k_qty]
    call int_member
    cmp  rax, 1
    jl   .bad_qty
    cmp  rax, 999
    jg   .bad_qty
    JNODE rax, r14d
    mov  r14d, [rax + J_NEXT]
    jmp  .check_values
.bad_sku:
    ERROR st_422, e_invalid_sku
.bad_qty:
    ERROR st_422, e_invalid_qty
.bad_request:
    ERROR st_400, e_bad_request

.valid:                                 ; create: next id, apply, journal, answer
    mov  ARG1d, r12d
    call lines_from_json
    mov  ARG4d, edx
    mov  ARG3, rax
    mov  rbx, [next_id]
    mov  ARG2, r13
    mov  ARG1, rbx
    call apply_create
    mov  qword [jline + B_LEN], 0
    lea  ARG1, [jline]
    lea  ARG2, [j_op_create]
    call buf_lit
    lea  ARG1, [jline]
    mov  ARG2, rbx
    call put_order
    lea  ARG1, [jline]
    lea  ARG2, [j_newline]
    call buf_lit
    call write_journal
    lea  ARG1, [body_out]
    mov  ARG2, rbx
    call put_order
    lea  ARG1, [st_201]
    lea  ARG2, [ct_json]
    mov  ARG3, rbx
    call respond
    FUNC_END

; do_patch: PATCH /orders/<id> {"status":"..."} - 404, 400, 409 or the change.
; Register allocation: rbx id, r12 record, r13 new status.
do_patch:
    FUNC_BEGIN 0
    mov  ARG1, [target]
    mov  ARG2, [target + 8]
    lea  ARG3, [p_orders_slash]
    call span_starts
    test eax, eax
    jz   .not_found
    mov  rsi, [target]
    add  rsi, 8
    mov  rcx, [target + 8]
    sub  rcx, 8
    call path_id
    mov  rbx, rax
    call order_record
    test rax, rax
    jz   .not_found
    mov  r12, rax
    mov  ARG1, [req + B_PTR]
    add  ARG1, [req_hdr]
    mov  ARG2, [req_body_len]
    call json_parse
    test eax, eax
    js   .bad_request
    mov  ARG1d, eax
    lea  ARG2, [k_status]
    call string_member                  ; (a non-object has no members)
    jc   .bad_request
    call status_index
    test eax, eax
    js   .bad_request
    mov  r13d, eax
    mov  eax, [r12 + O_STATUS]          ; new->paid, paid->shipped, new->cancelled
    shl  eax, 2
    or   eax, r13d
    cmp  eax, (0 << 2) | 1
    je   .allowed
    cmp  eax, (1 << 2) | 2
    je   .allowed
    cmp  eax, (0 << 2) | 3
    je   .allowed
    ERROR st_409, e_transition
.allowed:
    mov  [r12 + O_STATUS], r13d
    mov  qword [jline + B_LEN], 0
    lea  ARG1, [jline]
    lea  ARG2, [j_op_status]
    call buf_lit
    lea  ARG1, [jline]
    mov  ARG2, rbx
    call buf_int
    lea  ARG1, [jline]
    lea  ARG2, [j_status]
    call buf_lit
    mov  eax, r13d
    shl  eax, 4
    lea  ARG2, [status_names]
    add  ARG2, rax
    lea  ARG1, [jline]
    call buf_lit
    lea  ARG1, [jline]
    lea  ARG2, [j_op_status2]
    call buf_lit
    call write_journal
    lea  ARG1, [body_out]
    mov  ARG2, rbx
    call put_order
    lea  ARG1, [st_200]
    lea  ARG2, [ct_json]
    xor  ARG3d, ARG3d
    call respond
    FUNC_END
.not_found:
    ERROR st_404, e_not_found
.bad_request:
    ERROR st_400, e_bad_request

; ---- main ---------------------------------------------------------------------------------------

; Register allocation: rbx argv, r12 listening socket, r13 port.
; Locals: +0 the 5th setsockopt argument (Windows), +16 struct sockaddr_in / option values.
main:
    FUNC_BEGIN 48
    cmp  ARG1d, 4
    jge  .args_ok
    lea  ARG1, [err_usage]
    call die
.args_ok:
    mov  rbx, ARG2
    mov  ARG1, [rbx + 8]
    CCALL atoll
    mov  r13, rax
%ifidn __OUTPUT_FORMAT__, win64
    mov  ARG1d, 0x0202
    lea  ARG2, [wsadata]
    CCALL WSAStartup
    test eax, eax
    jnz  .net_fail
%endif
    mov  ARG1, [rbx + 16]
    call load_customers
    mov  qword [next_id], 1
    mov  ARG1, [rbx + 24]
    call replay
    mov  ARG1, [rbx + 24]
    lea  ARG2, [mode_ab]
    CCALL fopen
    test rax, rax
    jz   .journal_fail
    mov  [journal], rax

    mov  ARG1d, AF_INET
    mov  ARG2d, SOCK_STREAM
    xor  ARG3d, ARG3d
    CCALL socket
    SOCKET_RESULT
    cmp  rax, -1
    je   .net_fail
    mov  r12, rax
%ifidn __OUTPUT_FORMAT__, elf64
    mov  dword [rsp + LOCALS + 16], 1   ; SO_REUSEADDR (a restart binds while TIME_WAIT lasts)
    mov  edi, r12d
    mov  esi, SOL_SOCKET
    mov  edx, SO_REUSEADDR
    lea  rcx, [rsp + LOCALS + 16]
    mov  r8d, 4
    CCALL setsockopt
%endif
    mov  word [rsp + LOCALS + 16], AF_INET
    mov  eax, r13d
    xchg al, ah                         ; htons
    mov  word [rsp + LOCALS + 18], ax
    mov  dword [rsp + LOCALS + 20], 0x0100007F
    mov  qword [rsp + LOCALS + 24], 0
    mov  ARG1, r12
    lea  ARG2, [rsp + LOCALS + 16]
    mov  ARG3d, 16
    CCALL bind
    test eax, eax
    jnz  .net_fail
    mov  ARG1, r12
    mov  ARG2d, 512
    CCALL listen
    test eax, eax
    jnz  .net_fail

.accept:
    mov  ARG1, r12
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d
    CCALL accept
    SOCKET_RESULT
    cmp  rax, -1
    je   .accept
    mov  [client], rax
%ifidn __OUTPUT_FORMAT__, win64         ; 5 s receive timeout
    mov  dword [rsp + LOCALS + 16], 5000
    mov  ARG1, rax
    mov  ARG2d, SOL_SOCKET
    mov  ARG3d, SO_RCVTIMEO
    lea  ARG4, [rsp + LOCALS + 16]
    mov  qword [rsp + 32], 4            ; 5th argument
    CCALL setsockopt
%else
    mov  qword [rsp + LOCALS + 16], 5   ; struct timeval { 5, 0 }
    mov  qword [rsp + LOCALS + 24], 0
    mov  edi, eax
    mov  esi, SOL_SOCKET
    mov  edx, SO_RCVTIMEO
    lea  rcx, [rsp + LOCALS + 16]
    mov  r8d, 16
    CCALL setsockopt
%endif
    call read_request
    test eax, eax
    jz   .close
    call handle_request
.close:
    mov  ARG1, [client]
    CCALL CLOSE_SOCKET
    cmp  qword [stop], 0
    je   .accept

    mov  ARG1, [journal]
    CCALL fclose
    mov  ARG1, r12
    CCALL CLOSE_SOCKET
%ifidn __OUTPUT_FORMAT__, win64
    CCALL WSACleanup
%endif
    xor  eax, eax
    FUNC_END
.net_fail:
    lea  ARG1, [err_net]
    call die
.journal_fail:
    lea  ARG1, [err_journal]
    call die
