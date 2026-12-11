; Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
; urlencoded posts, 303 after a save, 422 with the errors).
;
; Approach:
;   * HTTP: the blocking accept loop of orders-api (and the http task): one request at a time,
;     which the spec allows, so a save never races a read. The request is read up to the blank
;     line, Content-Length (case-insensitive) decides how much body follows, every answer goes out
;     in one send() with "Connection: close". Accepted sockets get a 5 s receive timeout.
;   * Customers: the file is parsed with orders-api's hand-written RFC 8259 parser; the strings
;     are decoded in place and the records point into the file buffer. Ids are 1..N (the data
;     spec), so the records are an array indexed by id - 1. A save copies the four strings into
;     one new allocation for the record (freeing the one from an earlier save).
;   * Query strings and form bodies: pairs split on '&', key and value on the first '=' (no '=':
;     an empty value), '+' -> space and %XX -> byte; the last value of a repeated key wins.
;     Decoded values are kept as the UTF-8 bytes they are (code points are counted as the bytes
;     that are not 10xxxxxx continuation bytes).
;   * Pages: appended to a growing buffer with literal pieces; every data text goes through an
;     HTML escaper (& < > " ' -> &amp; &lt; &gt; &quot; &#x27;, as Python's html.escape).
;
; Assembly notes: the C runtime provides sockets, fopen/fread, realloc and free; parsing,
; routing, validation and the HTML are written here.

%include "abi.inc"

CEXTERN atoll, socket, setsockopt, bind, listen, accept, recv, send, realloc, calloc, free
CEXTERN fopen, fread, fclose, fputs, exit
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

; Growing byte buffer { pointer, length, capacity }
B_PTR    equ 0
B_LEN    equ 8
B_CAP    equ 16

; Customer record, indexed by id - 1: the four texts as (pointer, length)
C_NAME   equ 0
C_EMAIL  equ 16
C_PHONE  equ 32
C_NOTES  equ 48
C_LIMIT  equ 64                         ; qword
C_ACTIVE equ 72                         ; dword
C_OWN    equ 80                         ; qword: allocation holding the texts after a save, or 0
C_SIZE   equ 96

; The six form values shown on an edit page (texts as pointer, length), in form key order
V_NAME   equ 0
V_EMAIL  equ 16
V_PHONE  equ 32
V_CREDIT equ 48
V_NOTES  equ 64
V_ACTIVE equ 80                         ; qword: 0 or 1

PAGE_SIZE equ 50

section RODATA
mode_rb:        db "rb", 0
k_customers:    db "customers", 0
k_id:           db "id", 0
k_name:         db "name", 0
k_email:        db "email", 0
k_phone:        db "phone", 0
k_credit_limit: db "credit_limit", 0
k_active:       db "active", 0
k_notes:        db "notes", 0
k_page:         db "page", 0
k_saved:        db "saved", 0
form_keys:      db "name", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0     ; 16 bytes each, V_* order
                db "email", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
                db "phone", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
                db "credit_limit", 0, 0, 0, 0
                db "notes", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
m_get:          db "GET", 0
m_post:         db "POST", 0
p_root:         db "/", 0
p_shutdown:     db "/shutdown", 0
p_customers:    db "/customers/", 0
p_edit:         db "/edit", 0
st_200:         db "200 OK", 0
st_404:         db "404 Not Found", 0
st_422:         db "422 Unprocessable Entity", 0
ct_html:        db "text/html; charset=utf-8", 0
ct_text:        db "text/plain", 0
h_http:         db "HTTP/1.1 ", 0
h_type:         db 13, 10, "Content-Type: ", 0
h_length:       db 13, 10, "Content-Length: ", 0
h_close:        db 13, 10, "Connection: close", 13, 10, 13, 10, 0
h_303:          db "HTTP/1.1 303 See Other", 13, 10, "Location: /customers/", 0
h_303_end:      db "/edit?saved=1", 13, 10, "Content-Length: 0", 13, 10
                db "Connection: close", 13, 10, 13, 10, 0
h_content_len:  db "content-length:"
t_bye:          db "bye", 0
t_not_found:    db "Not Found", 0
ent_amp:        db "&amp;", 0
ent_lt:         db "&lt;", 0
ent_gt:         db "&gt;", 0
ent_quot:       db "&quot;", 0
ent_apos:       db "&#x27;", 0
t_yes:          db "yes", 0
t_no:           db "no", 0

list_1:  db '<!DOCTYPE html>', 10, '<html><head><meta charset="utf-8"><title>Customers</title></head><body>', 10
         db '<h1>Customers</h1>', 10, '<table data-page="', 0
list_2:  db '" data-pages="', 0
list_3:  db '" data-total="', 0
list_4:  db '">', 10, '<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>', 10, 0
row_1:   db '<tr data-id="', 0
row_2:   db '"><td data-field="name">', 0
row_3:   db '</td><td data-field="email">', 0
row_4:   db '</td><td data-field="credit_limit">', 0
row_5:   db '</td><td data-field="active">', 0
row_6:   db '</td><td><a href="/customers/', 0
row_7:   db '/edit">Edit</a></td></tr>', 10, 0
list_5:  db '</table>', 10, '<p>', 0
nav_1:   db '<a href="/?page=', 0
nav_2:   db '">Previous</a>', 0
nav_sp:  db ' ', 0
nav_3:   db '">Next</a>', 0
list_6:  db '</p>', 10, '</body></html>', 10, 0

edit_1:  db '<!DOCTYPE html>', 10, '<html><head><meta charset="utf-8"><title>Edit customer ', 0
edit_2:  db '</title></head><body>', 10, '<h1>Customer ', 0
edit_3:  db '</h1>', 10, 0
edit_saved: db '<p data-saved="1">Saved</p>', 10, 0
errs_1:  db '<ul data-errors="', 0
errs_2:  db '">', 10, 0
err_name_li:   db '<li data-error="name">Name must be 1 to 100 characters.</li>', 10, 0
err_email_li:  db '<li data-error="email">Email must look like name@example.com.</li>', 10, 0
err_credit_li: db '<li data-error="credit_limit">Credit limit must be a whole number from 0 to 1000000.</li>', 10, 0
errs_3:  db '</ul>', 10, 0
form_1:  db '<form method="post" action="/customers/', 0
form_2:  db '">', 10, '<label>Name <input type="text" name="name" value="', 0
form_3:  db '"></label><br>', 10, '<label>Email <input type="text" name="email" value="', 0
form_4:  db '"></label><br>', 10, '<label>Phone <input type="text" name="phone" value="', 0
form_5:  db '"></label><br>', 10, '<label>Credit limit <input type="text" name="credit_limit" value="', 0
form_6:  db '"></label><br>', 10, '<label><input type="checkbox" name="active" value="1"', 0
form_checked: db ' checked', 0
form_7:  db '> Active</label><br>', 10, '<label>Notes <textarea name="notes">', 0
form_8:  db '</textarea></label><br>', 10, '<button type="submit">Save</button>', 10, '</form>', 10
         db '<p><a href="/">Back to the list</a></p>', 10, '</body></html>', 10, 0

err_mem:        db "biz-web: out of memory", 10, 0
err_net:        db "biz-web: cannot listen on the port", 10, 0
err_customers:  db "biz-web: cannot read the customers file", 10, 0
err_usage:      db "usage: biz-web port customers.json", 10, 0

section .bss
alignb 8
jp:         resq 1                      ; JSON parser cursor
jend:       resq 1
jnodes:     resq 1
jn:         resq 1
jcap:       resq 1
jdepth:     resq 1
custs:      resq 1                      ; records
ncust:      resq 1
client:     resq 1                      ; current connection
stop:       resq 1
req:        resq 3                      ; request bytes
req_hdr:    resq 1                      ; offset of the body
req_body_len: resq 1
method:     resq 2                      ; spans: pointer, length
target:     resq 2
body_out:   resq 3                      ; response body
resp:       resq 3                      ; whole response
form:       resq 3                      ; decoded query / form values
numbuf:     resq 3                      ; a credit limit as text
view:       resq 12                     ; the values an edit page shows (V_*)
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

; ---- buffers for pages ----------------------------------------------------------------------------

; LIT label : append a NUL-terminated literal to body_out.
%macro LIT 1
    lea  ARG1, [body_out]
    lea  ARG2, [%1]
    call buf_lit
%endmacro

; NUM value : append a decimal integer to body_out (value: a register other than ARG1, or memory).
%macro NUM 1
    mov  ARG2, %1
    lea  ARG1, [body_out]
    call buf_int
%endmacro

; ESC base, offset : append the text span at [base + offset] HTML-escaped to body_out.
%macro ESC 2
    mov  ARG3, [%1 + %2 + 8]
    mov  ARG2, [%1 + %2]
    lea  ARG1, [body_out]
    call buf_esc
%endmacro

; buf_esc(ARG1 = buffer, ARG2 = text, ARG3 = length): append the text HTML-escaped (& < > " ').
; Register allocation: rbx buffer, r12 cursor, r13 end, r14 start of the plain run, r15 entity.
buf_esc:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    lea  r13, [ARG2 + ARG3]
    mov  r12, ARG2
    mov  r14, r12
.byte:
    cmp  r12, r13
    jae  .end
    movzx eax, byte [r12]
    lea  r15, [ent_amp]
    cmp  eax, '&'
    je   .entity
    lea  r15, [ent_lt]
    cmp  eax, '<'
    je   .entity
    lea  r15, [ent_gt]
    cmp  eax, '>'
    je   .entity
    lea  r15, [ent_quot]
    cmp  eax, '"'
    je   .entity
    lea  r15, [ent_apos]
    cmp  eax, "'"
    je   .entity
    inc  r12
    jmp  .byte
.entity:
    mov  ARG3, r12                      ; the plain run, then the entity
    sub  ARG3, r14
    mov  ARG2, r14
    mov  ARG1, rbx
    call buf_put
    mov  ARG2, r15
    mov  ARG1, rbx
    call buf_lit
    inc  r12
    mov  r14, r12
    jmp  .byte
.end:
    mov  ARG3, r12
    sub  ARG3, r14
    mov  ARG2, r14
    mov  ARG1, rbx
    call buf_put
    FUNC_END

; ---- customers ------------------------------------------------------------------------------------

; STR_FIELD key, offset : record field from the string member (r12d = object, r13 = record).
%macro STR_FIELD 2
    mov  ARG1d, r12d
    lea  ARG2, [%1]
    call string_member
    jc   %%missing
    mov  [r13 + %2], rax
    mov  [r13 + %2 + 8], rdx
%%missing:
%endmacro

; load_customers(ARG1 = path): {"customers":[{...}, ...]} into the records.
; Register allocation: rbx array node, r12 element, r13 record, r14 count.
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
    mov  r14, [rax + J_LEN]
    mov  [ncust], r14
    lea  ARG1, [r14 + 1]
    mov  ARG2d, C_SIZE
    CCALL calloc
    test rax, rax
    jz   .bad
    mov  [custs], rax
    JNODE rax, ebx
    mov  r12d, [rax + J_CHILD]
.customer:
    test r12d, r12d
    js   .done
    mov  ARG1d, r12d
    lea  ARG2, [k_id]
    call int_member
    jc   .next
    cmp  rax, 1                         ; ids are 1..N
    jl   .next
    cmp  rax, r14
    jg   .next
    dec  rax
    imul r13, rax, C_SIZE
    add  r13, [custs]
    STR_FIELD k_name, C_NAME
    STR_FIELD k_email, C_EMAIL
    STR_FIELD k_phone, C_PHONE
    STR_FIELD k_notes, C_NOTES
    mov  ARG1d, r12d
    lea  ARG2, [k_credit_limit]
    call int_member
    jc   .no_limit
    mov  [r13 + C_LIMIT], rax
.no_limit:
    mov  ARG1d, r12d
    lea  ARG2, [k_active]
    call obj_get
    test eax, eax
    js   .next
    JNODE rcx, eax
    xor  eax, eax
    cmp  dword [rcx + J_TYPE], J_TRUE
    sete al
    mov  [r13 + C_ACTIVE], eax
.next:
    JNODE rax, r12d
    mov  r12d, [rax + J_NEXT]
    jmp  .customer
.done:
    FUNC_END
.bad:
    lea  ARG1, [err_customers]
    call die

; find_customer - internal: rsi = id text, rcx = length -> rax = the record, rdx = the id; rax = 0
; if the text is not a decimal id of a customer. Clobbers rax, rdx, r8.
find_customer:
    call path_id
    cmp  rax, 1
    jl   .none
    cmp  rax, [ncust]
    jg   .none
    mov  rdx, rax
    dec  rax
    imul rax, rax, C_SIZE
    add  rax, [custs]
    ret
.none:
    xor  eax, eax
    ret

; digits_value - internal: rsi = text, rcx = length -> rax = its value if it is one or more ASCII
; digits (saturated at 10^9), else -1. Clobbers rax, rdx, r8.
digits_value:
    mov  rax, -1
    test rcx, rcx
    jz   .done
    xor  eax, eax
    xor  r8d, r8d
.digit:
    movzx edx, byte [rsi + r8]
    sub  edx, '0'
    cmp  edx, 9
    ja   .bad
    imul rax, rax, 10
    add  rax, rdx
    cmp  rax, 1000000000
    jbe  .next
    mov  eax, 1000000000
.next:
    inc  r8
    cmp  r8, rcx
    jb   .digit
.done:
    ret
.bad:
    mov  rax, -1
    ret

; view_from_record(ARG1 = record): the record's values into view (the credit limit as text).
view_from_record:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    movups xmm0, [rbx + C_NAME]
    movups [view + V_NAME], xmm0
    movups xmm0, [rbx + C_EMAIL]
    movups [view + V_EMAIL], xmm0
    movups xmm0, [rbx + C_PHONE]
    movups [view + V_PHONE], xmm0
    movups xmm0, [rbx + C_NOTES]
    movups [view + V_NOTES], xmm0
    mov  eax, [rbx + C_ACTIVE]
    mov  [view + V_ACTIVE], rax
    mov  qword [numbuf + B_LEN], 0
    mov  ARG2, [rbx + C_LIMIT]
    lea  ARG1, [numbuf]
    call buf_int
    mov  rax, [numbuf + B_PTR]
    mov  [view + V_CREDIT], rax
    mov  rax, [numbuf + B_LEN]
    mov  [view + V_CREDIT + 8], rax
    FUNC_END

; COPY_TEXT v, c : copy view text v to rdi and point record field c (rbx) at the copy.
%macro COPY_TEXT 2
    mov  [rbx + %2], rdi
    mov  rcx, [view + %1 + 8]
    mov  [rbx + %2 + 8], rcx
    mov  rsi, [view + %1]
    rep  movsb
%endmacro

; store_view(ARG1 = record): save the (valid) values in view into the record.
; Register allocation: rbx record, r12 the new text allocation.
store_view:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  rax, [view + V_NAME + 8]
    add  rax, [view + V_EMAIL + 8]
    add  rax, [view + V_PHONE + 8]
    add  rax, [view + V_NOTES + 8]
    lea  ARG2, [rax + 1]
    xor  ARG1d, ARG1d
    call xrealloc
    mov  r12, rax
    mov  rdi, rax
    COPY_TEXT V_NAME, C_NAME
    COPY_TEXT V_EMAIL, C_EMAIL
    COPY_TEXT V_PHONE, C_PHONE
    COPY_TEXT V_NOTES, C_NOTES
    mov  ARG1, [rbx + C_OWN]            ; free the texts of an earlier save
    mov  [rbx + C_OWN], r12
    test ARG1, ARG1
    jz   .owned
    CCALL free
.owned:
    mov  rsi, [view + V_CREDIT]
    mov  rcx, [view + V_CREDIT + 8]
    call digits_value
    mov  [rbx + C_LIMIT], rax
    mov  eax, [view + V_ACTIVE]
    mov  [rbx + C_ACTIVE], eax
    FUNC_END

; validate() -> eax = the failing fields of view: 1 name, 2 email, 4 credit_limit.
; Leaf; clobbers rax, rcx, rdx, rsi, r8-r11.
validate:
    xor  r9d, r9d
    mov  rsi, [view + V_NAME]           ; name: 1..100 code points
    mov  rcx, [view + V_NAME + 8]
    xor  edx, edx
    xor  r8d, r8d
.code_point:
    cmp  r8, rcx
    jae  .counted
    movzx eax, byte [rsi + r8]
    and  eax, 0xC0
    cmp  eax, 0x80                      ; continuation bytes are not code points
    je   .continuation
    inc  rdx
.continuation:
    inc  r8
    jmp  .code_point
.counted:
    cmp  rdx, 1
    jb   .bad_name
    cmp  rdx, 100
    jbe  .email
.bad_name:
    or   r9d, 1
.email:                                 ; one '@', not first; a '.' inside the domain
    mov  rsi, [view + V_EMAIL]
    mov  rcx, [view + V_EMAIL + 8]
    xor  edx, edx                       ; '@' count
    mov  r10, -1                        ; first '@'
    xor  r8d, r8d
.at:
    cmp  r8, rcx
    jae  .ats_counted
    cmp  byte [rsi + r8], '@'
    jne  .at_next
    inc  edx
    cmp  r10, -1
    jne  .at_next
    mov  r10, r8
.at_next:
    inc  r8
    jmp  .at
.ats_counted:
    cmp  edx, 1
    jne  .bad_email
    cmp  r10, 1
    jl   .bad_email
    lea  r8, [r10 + 2]                  ; domain[1:-1]: bytes at+2 .. len-2 ('.' is one byte,
    lea  r11, [rcx - 1]                 ;  so code points and bytes give the same answer)
.dot:
    cmp  r8, r11
    jge  .bad_email
    cmp  byte [rsi + r8], '.'
    je   .credit
    inc  r8
    jmp  .dot
.bad_email:
    or   r9d, 2
.credit:                                ; 1-7 ASCII digits, at most 1000000
    mov  rsi, [view + V_CREDIT]
    mov  rcx, [view + V_CREDIT + 8]
    cmp  rcx, 1
    jb   .bad_credit
    cmp  rcx, 7
    ja   .bad_credit
    xor  eax, eax
    xor  r8d, r8d
.credit_digit:
    movzx edx, byte [rsi + r8]
    sub  edx, '0'
    cmp  edx, 9
    ja   .bad_credit
    imul eax, eax, 10
    add  eax, edx
    inc  r8
    cmp  r8, rcx
    jb   .credit_digit
    cmp  eax, 1000000
    jbe  .done
.bad_credit:
    or   r9d, 4
.done:
    mov  eax, r9d
    ret

; ---- pages ----------------------------------------------------------------------------------------

; list_page(ARG1 = page, ARG2 = pages): the list page into body_out.
; Register allocation: rbx page, r12 pages, r13 index, r14 end index, r15 record.
list_page:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  qword [body_out + B_LEN], 0
    LIT  list_1
    NUM  rbx
    LIT  list_2
    NUM  r12
    LIT  list_3
    NUM  [ncust]
    LIT  list_4
    lea  r13, [rbx - 1]
    imul r13, r13, PAGE_SIZE
    lea  r14, [r13 + PAGE_SIZE]
    cmp  r14, [ncust]
    jbe  .row
    mov  r14, [ncust]
.row:
    cmp  r13, r14
    jae  .rows_done
    imul r15, r13, C_SIZE
    add  r15, [custs]
    LIT  row_1
    lea  rax, [r13 + 1]
    NUM  rax
    LIT  row_2
    ESC  r15, C_NAME
    LIT  row_3
    ESC  r15, C_EMAIL
    LIT  row_4
    NUM  [r15 + C_LIMIT]
    LIT  row_5
    lea  rax, [t_no]
    lea  rcx, [t_yes]
    cmp  dword [r15 + C_ACTIVE], 0
    cmovne rax, rcx
    mov  ARG2, rax
    lea  ARG1, [body_out]
    call buf_lit
    LIT  row_6
    lea  rax, [r13 + 1]
    NUM  rax
    LIT  row_7
    inc  r13
    jmp  .row
.rows_done:
    LIT  list_5
    cmp  rbx, 1
    jbe  .no_previous
    LIT  nav_1
    lea  rax, [rbx - 1]
    NUM  rax
    LIT  nav_2
.no_previous:
    cmp  rbx, r12
    jae  .no_next
    cmp  rbx, 1                         ; (the links are separated by a space, as in Python)
    jbe  .first_link
    LIT  nav_sp
.first_link:
    LIT  nav_1
    lea  rax, [rbx + 1]
    NUM  rax
    LIT  nav_3
.no_next:
    LIT  list_6
    FUNC_END

; edit_page(ARG1 = id, ARG2d = 1 for the saved notice, ARG3d = error mask): the edit page for the
; values in view into body_out. Register allocation: rbx id, r12d saved, r13d errors.
edit_page:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12d, ARG2d
    mov  r13d, ARG3d
    mov  qword [body_out + B_LEN], 0
    LIT  edit_1
    NUM  rbx
    LIT  edit_2
    NUM  rbx
    LIT  edit_3
    test r12d, r12d
    jz   .not_saved
    LIT  edit_saved
.not_saved:
    test r13d, r13d
    jz   .no_errors
    LIT  errs_1
    mov  eax, r13d                      ; the number of errors: bits set in the mask
    and  eax, 1
    mov  ecx, r13d
    shr  ecx, 1
    and  ecx, 1
    add  eax, ecx
    mov  ecx, r13d
    shr  ecx, 2
    add  eax, ecx
    NUM  rax
    LIT  errs_2
    test r13d, 1
    jz   .name_ok
    LIT  err_name_li
.name_ok:
    test r13d, 2
    jz   .email_ok
    LIT  err_email_li
.email_ok:
    test r13d, 4
    jz   .credit_ok
    LIT  err_credit_li
.credit_ok:
    LIT  errs_3
.no_errors:
    LIT  form_1
    NUM  rbx
    LIT  form_2
    ESC  view, V_NAME
    LIT  form_3
    ESC  view, V_EMAIL
    LIT  form_4
    ESC  view, V_PHONE
    LIT  form_5
    ESC  view, V_CREDIT
    LIT  form_6
    cmp  qword [view + V_ACTIVE], 0
    je   .unchecked
    LIT  form_checked
.unchecked:
    LIT  form_7
    ESC  view, V_NOTES
    LIT  form_8
    FUNC_END

; ---- responses ------------------------------------------------------------------------------------

; respond(ARG1 = status line, ARG2 = content type): send the head and body_out in one piece.
; Register allocation: rbx status, r12 type.
respond:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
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
    RESP_LIT h_close
    lea  ARG1, [resp]
    mov  ARG2, [body_out + B_PTR]
    mov  ARG3, [body_out + B_LEN]
    call buf_put
    mov  ARG1, [resp + B_PTR]
    mov  ARG2, [resp + B_LEN]
    call send_all
    FUNC_END

; not_found: 404 text/plain "Not Found".
not_found:
    FUNC_BEGIN 0
    mov  qword [body_out + B_LEN], 0
    LIT  t_not_found
    lea  ARG1, [st_404]
    lea  ARG2, [ct_text]
    call respond
    FUNC_END

; redirect(ARG1 = id): 303 to /customers/<id>/edit?saved=1 with an empty body.
redirect:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  qword [resp + B_LEN], 0
    RESP_LIT h_303
    lea  ARG1, [resp]
    mov  ARG2, rbx
    call buf_int
    RESP_LIT h_303_end
    mov  ARG1, [resp + B_PTR]
    mov  ARG2, [resp + B_LEN]
    call send_all
    FUNC_END

; ---- query strings and forms ----------------------------------------------------------------------

; qs_find(ARG1 = text, ARG2 = length, ARG3 = NUL-terminated key) -> rax = start of the raw value
; of the LAST pair with that key, rdx = its end; rax = 0 if there is none. Pairs split at '&'
; (empty ones skipped), key and value at the first '=' (no '=': an empty value); keys are
; URL-decoded before the comparison.
; Register allocation: rbx pair start, r12 end, r13 key, r14/r15 the value, edi found.
qs_find:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    lea  r12, [ARG1 + ARG2]
    mov  r13, ARG3
    xor  edi, edi
.pair:
    cmp  rbx, r12
    jae  .done
    mov  r9, rbx                        ; r9 = pair end
.pair_end:
    cmp  r9, r12
    jae  .have_pair
    cmp  byte [r9], '&'
    je   .have_pair
    inc  r9
    jmp  .pair_end
.have_pair:
    cmp  r9, rbx
    je   .next_pair
    mov  r10, rbx                       ; r10 = key end
.key_end:
    cmp  r10, r9
    jae  .have_key
    cmp  byte [r10], '='
    je   .have_key
    inc  r10
    jmp  .key_end
.have_key:
    mov  rsi, rbx
    mov  rdx, r10
    mov  r11, r13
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
    mov  edi, 1
    lea  r14, [r10 + 1]
    cmp  r10, r9
    jb   .value
    mov  r14, r9
.value:
    mov  r15, r9
.next_pair:
    lea  rbx, [r9 + 1]
    jmp  .pair
.done:
    xor  eax, eax
    test edi, edi
    jz   .absent
    mov  rax, r14
    mov  rdx, r15
.absent:
    FUNC_END

; qs_decode(ARG1 = buffer, ARG2 = raw value start, ARG3 = end): append the URL-decoded value.
; Register allocation: rbx buffer, r12 start, r13 end, r14 old length.
qs_decode:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  r14, [rbx + B_LEN]
    mov  ARG3, r13                      ; room: the decoded value is never longer
    sub  ARG3, r12
    mov  ARG2, r12
    mov  ARG1, rbx
    call buf_put
    mov  rdi, [rbx + B_PTR]
    add  rdi, r14
    mov  rsi, r12
    mov  rdx, r13
.byte:
    cmp  rsi, rdx
    jae  .done
    call url_byte
    mov  [rdi], al
    inc  rdi
    jmp  .byte
.done:
    sub  rdi, [rbx + B_PTR]
    mov  [rbx + B_LEN], rdi
    FUNC_END

; query_value(ARG1 = text, ARG2 = length, ARG3 = key) -> rax = 1 if the key is present, with its
; last value decoded at [form + B_PTR] (form is reset), rdx = its length; rax = 0 if it is absent.
; (An empty value may leave the buffer unallocated: only a length > 0 may be read.)
query_value:
    FUNC_BEGIN 0
    mov  qword [form + B_LEN], 0
    call qs_find
    test rax, rax
    jz   .done
    mov  ARG3, rdx
    mov  ARG2, rax
    lea  ARG1, [form]
    call qs_decode
    mov  eax, 1
    mov  rdx, [form + B_LEN]
.done:
    FUNC_END

; ---- routes ---------------------------------------------------------------------------------------

; handle_request: route the request in req and answer it.
handle_request:
    FUNC_BEGIN 0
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
    call not_found                      ; any other method (its body has been read)
    FUNC_END
.get:
    call do_get
    FUNC_END
.post:
    call do_post
    FUNC_END

; do_get: /, /?page=N, /customers/<id>/edit[?saved=1], /shutdown.
; Register allocation: rbx path, r12 path length, r13 query, r14 query length, r15 page / record.
; Locals: +0 id text length / saved flag, +8 id.
do_get:
    FUNC_BEGIN 16
    mov  rbx, [target]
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
    lea  ARG3, [p_root]
    call span_is
    test eax, eax
    jnz  .list
    mov  ARG1, rbx
    mov  ARG2, r12
    lea  ARG3, [p_shutdown]
    call span_is
    test eax, eax
    jnz  .shutdown
    mov  ARG1, rbx
    mov  ARG2, r12
    lea  ARG3, [p_customers]
    call span_starts
    test eax, eax
    jnz  .customer
.not_found:
    call not_found
    FUNC_END

.shutdown:
    mov  qword [body_out + B_LEN], 0
    LIT  t_bye
    lea  ARG1, [st_200]
    lea  ARG2, [ct_text]
    call respond
    mov  qword [stop], 1
    FUNC_END

.list:
    mov  r15d, 1                        ; page (default 1)
    mov  ARG1, r13
    mov  ARG2, r14
    lea  ARG3, [k_page]
    call query_value
    test rax, rax
    jz   .have_page
    mov  rsi, [form + B_PTR]
    mov  rcx, rdx
    call digits_value
    test rax, rax
    js   .not_found
    mov  r15, rax
.have_page:
    mov  rax, [ncust]                   ; pages = ceil(N / 50)
    add  rax, PAGE_SIZE - 1
    xor  edx, edx
    mov  ecx, PAGE_SIZE
    div  rcx
    cmp  r15, 1
    jb   .not_found
    cmp  r15, rax
    ja   .not_found
    mov  ARG2, rax
    mov  ARG1, r15
    call list_page
    lea  ARG1, [st_200]
    lea  ARG2, [ct_html]
    call respond
    FUNC_END

.customer:                              ; /customers/<id>/edit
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
    sub  rdx, rcx                       ; the rest must be exactly "/edit"
    lea  ARG1, [rsi + rcx]
    mov  ARG2, rdx
    lea  ARG3, [p_edit]
    call span_is
    test eax, eax
    jz   .not_found
    lea  rsi, [rbx + 11]
    mov  rcx, [rsp + LOCALS]
    call find_customer
    test rax, rax
    jz   .not_found
    mov  r15, rax
    mov  [rsp + LOCALS + 8], rdx
    mov  qword [rsp + LOCALS], 0        ; saved: the last "saved" value is exactly "1"
    mov  ARG1, r13
    mov  ARG2, r14
    lea  ARG3, [k_saved]
    call query_value
    test rax, rax
    jz   .saved_known
    cmp  rdx, 1
    jne  .saved_known
    mov  rax, [form + B_PTR]
    cmp  byte [rax], '1'
    jne  .saved_known
    mov  qword [rsp + LOCALS], 1
.saved_known:
    mov  ARG1, r15
    call view_from_record
    xor  ARG3d, ARG3d
    mov  ARG2, [rsp + LOCALS]
    mov  ARG1, [rsp + LOCALS + 8]
    call edit_page
    lea  ARG1, [st_200]
    lea  ARG2, [ct_html]
    call respond
    FUNC_END

; do_post: POST /customers/<id> - decode the form, validate, save and redirect, or 422.
; Register allocation: r12 field index, r13 value offset, r14 field offset, r15 record.
; Locals: +0 id.
do_post:
    FUNC_BEGIN 16
    mov  ARG1, [target]                 ; the whole target (a query is not allowed)
    mov  ARG2, [target + 8]
    lea  ARG3, [p_customers]
    call span_starts
    test eax, eax
    jz   .not_found
    mov  rsi, [target]
    add  rsi, 11
    mov  rcx, [target + 8]
    sub  rcx, 11
    call find_customer
    test rax, rax
    jz   .not_found
    mov  r15, rax
    mov  [rsp + LOCALS], rdx
    mov  qword [form + B_LEN], 0        ; the five texts, decoded one after the other
    xor  r12d, r12d
.field:
    mov  rax, r12
    shl  rax, 4
    lea  ARG3, [form_keys]
    add  ARG3, rax
    mov  ARG1, [req + B_PTR]
    add  ARG1, [req_hdr]
    mov  ARG2, [req_body_len]
    call qs_find
    mov  r13, [form + B_LEN]
    test rax, rax
    jz   .missing                       ; (a missing field is empty)
    mov  ARG3, rdx
    mov  ARG2, rax
    lea  ARG1, [form]
    call qs_decode
.missing:
    mov  r14, r12
    shl  r14, 4
    lea  rax, [view]
    mov  [rax + r14], r13               ; offset for now: form may still move
    mov  rcx, [form + B_LEN]
    sub  rcx, r13
    mov  [rax + r14 + 8], rcx
    inc  r12
    cmp  r12, 5
    jb   .field
    mov  rax, [form + B_PTR]
    add  [view + V_NAME], rax
    add  [view + V_EMAIL], rax
    add  [view + V_PHONE], rax
    add  [view + V_CREDIT], rax
    add  [view + V_NOTES], rax
    mov  ARG1, [req + B_PTR]            ; active: the key is present
    add  ARG1, [req_hdr]
    mov  ARG2, [req_body_len]
    lea  ARG3, [k_active]
    call qs_find
    xor  ecx, ecx
    test rax, rax
    setnz cl
    mov  [view + V_ACTIVE], rcx
    call validate
    test eax, eax
    jnz  .invalid
    mov  ARG1, r15
    call store_view
    mov  ARG1, [rsp + LOCALS]
    call redirect
    FUNC_END
.invalid:
    mov  ARG3d, eax
    xor  ARG2d, ARG2d
    mov  ARG1, [rsp + LOCALS]
    call edit_page
    lea  ARG1, [st_422]
    lea  ARG2, [ct_html]
    call respond
    FUNC_END
.not_found:
    call not_found
    FUNC_END

; ---- main -----------------------------------------------------------------------------------------

; Register allocation: rbx argv, r12 listening socket, r13 port.
; Locals: +0 the 5th setsockopt argument (Windows), +16 struct sockaddr_in / option values.
main:
    FUNC_BEGIN 48
    cmp  ARG1d, 3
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
