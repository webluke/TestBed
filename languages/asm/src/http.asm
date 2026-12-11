; Task: http - minimal HTTP/1.1 server on 127.0.0.1:<port>, one connection at a time.
;
; Approach: a classic blocking accept loop on the C runtime's BSD socket API (assembly has no
; library of its own; on Windows that API is Winsock 2, ws2_32). For each connection:
;   1. recv() until the blank line that ends the request headers ("\r\n\r\n"),
;   2. route on the request path: "/", "/json" or "/json?n=K", "/shutdown", anything else 404,
;   3. build status line, headers (with Content-Length) and body in ONE buffer and send() it,
;      so the response leaves in a single write (no Nagle / delayed-ACK stalls),
;   4. shutdown() the sending side and close the socket ("Connection: close").
; The JSON body and all decimal numbers are formatted by the helpers at the end of this file
; (no sprintf). A connection that closes without sending anything (the harness's readiness
; probe) is simply closed.
;
; Socket API differences handled here (on top of the ABI macros in abi.inc):
;                      Windows (Winsock)               Linux (POSIX)
;   start-up           WSAStartup / WSACleanup         -
;   close a socket     closesocket                     close
;   socket handle      64-bit SOCKET                   32-bit int (sign-extended here)
;   recv/send return   32-bit int (sign-extended)      64-bit ssize_t
;   send flags         0                               MSG_NOSIGNAL (no SIGPIPE on a reset peer)
;   SO_REUSEADDR       not set (it means "steal the port" on Windows)   set, so a restart can
;                                                      bind while old connections sit in TIME_WAIT

%include "abi.inc"

CEXTERN atoll, socket, setsockopt, bind, listen, accept, recv, send, shutdown

AF_INET     equ 2
SOCK_STREAM equ 1
SHUT_WR     equ 1                       ; = SD_SEND on Windows
REQ_MAX     equ 8192                    ; request bytes we keep (only the request line matters)
BODY_MAX    equ 65536                   ; JSON body buffer: n = 1000 needs about 26 KB
MAX_N       equ 1000                    ; the spec's range for /json?n=K

%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN WSAStartup, WSACleanup, closesocket
    %define CLOSE_SOCKET closesocket
    SEND_FLAGS equ 0
    %macro SOCKET_RESULT 0              ; SOCKET is already 64 bits
    %endmacro
    %macro SSIZE_RESULT 0               ; int -> 64-bit
        movsxd rax, eax
    %endmacro
%else
    CEXTERN close
    %define CLOSE_SOCKET close
    SEND_FLAGS   equ 0x4000             ; MSG_NOSIGNAL
    SOL_SOCKET   equ 1
    SO_REUSEADDR equ 2
    %macro SOCKET_RESULT 0              ; int -> 64-bit, so -1 compares equal everywhere
        movsxd rax, eax
    %endmacro
    %macro SSIZE_RESULT 0               ; ssize_t is already 64 bits
    %endmacro
%endif

section RODATA
path_root:     db "/"
path_json:     db "/json"
path_json_n:   db "/json?n="
path_shutdown: db "/shutdown"

status_200:    db "200 OK", 0
status_404:    db "404 Not Found", 0
type_text:     db "text/plain", 0
type_json:     db "application/json", 0
body_hello:    db "Hello, World!"
body_hello_len equ $ - body_hello
body_bye:      db "bye"
body_bye_len   equ $ - body_bye
body_404:      db "Not Found"
body_404_len   equ $ - body_404

head_1:        db "HTTP/1.1 ", 0
head_2:        db 13, 10, "Content-Type: ", 0
head_3:        db 13, 10, "Content-Length: ", 0
head_4:        db 13, 10, "Connection: close", 13, 10, 13, 10, 0

json_1:        db '{"n":', 0
json_2:        db ',"sum":', 0
json_3:        db ',"items":[', 0
json_item_1:   db '{"id":', 0
json_item_2:   db ',"sq":', 0
json_4:        db ']}', 0

section .bss
alignb 16
wsadata:   resb 512                     ; WSADATA (about 400 bytes on Win64)
request:   resb REQ_MAX
body:      resb BODY_MAX
response:  resb BODY_MAX + 256

section .text
global main

; Locals
%define addr       rsp + LOCALS + 0     ; struct sockaddr_in (16 bytes)
%define optval     dword [rsp + LOCALS + 16]
%define body_p     qword [rsp + LOCALS + 24]
%define body_len   qword [rsp + LOCALS + 32]
%define type_p     qword [rsp + LOCALS + 40]
%define status_p   qword [rsp + LOCALS + 48]

; Register allocation in main:
;   r12  listening socket       r13  client socket       r14  request bytes / send cursor
;   r15  1 after /shutdown      rbx  scratch kept across calls (port, n, bytes left to send)
main:
    FUNC_BEGIN 64

    mov  rax, ARG2
    mov  ARG1, [rax + 8]
    CCALL atoll
    mov  rbx, rax                       ; port

%ifidn __OUTPUT_FORMAT__, win64
    mov  ARG1d, 0x0202                  ; WSAStartup(MAKEWORD(2,2), &wsadata)
    lea  ARG2, [wsadata]
    CCALL WSAStartup
    test eax, eax
    jnz  .fail
%endif

    ; s = socket(AF_INET, SOCK_STREAM, 0)
    mov  ARG1d, AF_INET
    mov  ARG2d, SOCK_STREAM
    xor  ARG3d, ARG3d
    CCALL socket
    SOCKET_RESULT
    cmp  rax, -1
    je   .fail
    mov  r12, rax

%ifidn __OUTPUT_FORMAT__, elf64
    mov  optval, 1                      ; setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, 4)
    mov  ARG1, r12
    mov  ARG2d, SOL_SOCKET
    mov  ARG3d, SO_REUSEADDR
    lea  ARG4, [rsp + LOCALS + 16]
    mov  r8d, 4                         ; 5th System V argument
    CCALL setsockopt
%endif

    ; bind(s, {AF_INET, htons(port), 127.0.0.1}, 16); listen(s, 128)
    mov  word [addr], AF_INET
    mov  eax, ebx
    xchg al, ah                         ; htons: port in network byte order
    mov  word [addr + 2], ax
    mov  dword [addr + 4], 0x0100007F   ; bytes 127, 0, 0, 1
    mov  qword [addr + 8], 0
    mov  ARG1, r12
    lea  ARG2, [addr]
    mov  ARG3d, 16
    CCALL bind
    test eax, eax
    jnz  .fail
    mov  ARG1, r12
    mov  ARG2d, 128
    CCALL listen
    test eax, eax
    jnz  .fail
    xor  r15d, r15d

    ; ---- accept loop ---------------------------------------------------------------------
.accept:
    mov  ARG1, r12
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d
    CCALL accept
    SOCKET_RESULT
    cmp  rax, -1
    je   .accept
    mov  r13, rax

    ; Read until "\r\n\r\n" (or the buffer is full, or the peer stops sending).
    xor  r14d, r14d
.recv_more:
    mov  ARG1, r13
    lea  ARG2, [request]
    add  ARG2, r14
    mov  ARG3d, REQ_MAX
    sub  ARG3, r14
    xor  ARG4d, ARG4d
    CCALL recv
    SSIZE_RESULT
    test rax, rax
    jle  .request_read
    add  r14, rax
    lea  rcx, [request]                 ; search for the end of the headers
    lea  rdx, [rcx + r14 - 3]
.find_end:
    cmp  rcx, rdx
    jae  .not_yet
    cmp  dword [rcx], 0x0A0D0A0D        ; "\r\n\r\n" read as a little-endian dword
    je   .request_read
    inc  rcx
    jmp  .find_end
.not_yet:
    cmp  r14, REQ_MAX
    jb   .recv_more
.request_read:
    test r14, r14
    jz   .close                         ; nothing received (e.g. a readiness probe)

    ; ---- route ---------------------------------------------------------------------------
    ; The path runs from after the first space to the next space or CR.
    lea  rsi, [request]
    lea  rdx, [rsi + r14]               ; (RIP-relative addressing cannot take an index)
.find_path:
    cmp  rsi, rdx
    jae  .not_found
    cmp  byte [rsi], ' '
    je   .path_start
    inc  rsi
    jmp  .find_path
.path_start:
    inc  rsi
    mov  rcx, rsi
.find_path_end:
    cmp  rcx, rdx
    jae  .path_end
    cmp  byte [rcx], ' '
    je   .path_end
    cmp  byte [rcx], 13
    je   .path_end
    inc  rcx
    jmp  .find_path_end
.path_end:
    sub  rcx, rsi                       ; rsi = path, rcx = its length
    mov  r8, rsi
    mov  r9, rcx

    lea  rdi, [path_root]               ; "/"
    mov  r10d, 1
    call path_equals
    je   .route_root
    lea  rdi, [path_shutdown]           ; "/shutdown"
    mov  r10d, 9
    call path_equals
    je   .route_shutdown
    lea  rdi, [path_json]               ; "/json" (n = 0)
    mov  r10d, 5
    call path_equals
    jne  .try_json_n
    xor  ebx, ebx
    jmp  .route_json
.try_json_n:
    cmp  r9, 8                          ; "/json?n=" followed by digits
    jbe  .not_found
    lea  rdi, [path_json_n]
    mov  rsi, r8
    mov  ecx, 8
    repe cmpsb
    jne  .not_found
    xor  ebx, ebx                       ; n = decimal digits up to the end of the path
    lea  rdx, [r8 + r9]
.digit:
    cmp  rsi, rdx
    jae  .route_json
    movzx eax, byte [rsi]
    sub  eax, '0'
    cmp  eax, 9
    ja   .not_found
    imul rbx, rbx, 10
    add  rbx, rax
    inc  rsi
    jmp  .digit

.route_root:
    lea  rax, [body_hello]
    mov  body_p, rax
    mov  body_len, body_hello_len
    jmp  .text_200
.route_shutdown:
    mov  r15d, 1
    lea  rax, [body_bye]
    mov  body_p, rax
    mov  body_len, body_bye_len
.text_200:
    lea  rax, [type_text]
    mov  type_p, rax
    lea  rax, [status_200]
    mov  status_p, rax
    jmp  .respond
.not_found:
    lea  rax, [body_404]
    mov  body_p, rax
    mov  body_len, body_404_len
    lea  rax, [type_text]
    mov  type_p, rax
    lea  rax, [status_404]
    mov  status_p, rax
    jmp  .respond

    ; {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]}   rbx = n, r10 = i, r11 = sum
.route_json:
    cmp  rbx, MAX_N
    jbe  .n_ok
    mov  ebx, MAX_N                     ; keep the body inside its buffer
.n_ok:
    xor  r11d, r11d                     ; S = sum of i*i for i < n
    xor  r10d, r10d
.sum_sq:
    cmp  r10, rbx
    jae  .sum_done
    mov  rax, r10
    imul rax, r10
    add  r11, rax
    inc  r10
    jmp  .sum_sq
.sum_done:
    lea  rdi, [body]
    lea  rsi, [json_1]
    call append_cstr
    mov  rax, rbx
    call append_uint
    lea  rsi, [json_2]
    call append_cstr
    mov  rax, r11
    call append_uint
    lea  rsi, [json_3]
    call append_cstr
    xor  r10d, r10d
.item:
    cmp  r10, rbx
    jae  .items_done
    test r10, r10
    jz   .first_item
    mov  byte [rdi], ','
    inc  rdi
.first_item:
    lea  rsi, [json_item_1]
    call append_cstr
    mov  rax, r10
    call append_uint
    lea  rsi, [json_item_2]
    call append_cstr
    mov  rax, r10
    imul rax, r10
    call append_uint
    mov  byte [rdi], '}'
    inc  rdi
    inc  r10
    jmp  .item
.items_done:
    lea  rsi, [json_4]
    call append_cstr
    lea  rax, [body]
    mov  body_p, rax
    sub  rdi, rax
    mov  body_len, rdi
    lea  rax, [type_json]
    mov  type_p, rax
    lea  rax, [status_200]
    mov  status_p, rax

    ; ---- build "status line + headers + body" in one buffer and send it ---------------
.respond:
    lea  rdi, [response]
    lea  rsi, [head_1]
    call append_cstr
    mov  rsi, status_p
    call append_cstr
    lea  rsi, [head_2]
    call append_cstr
    mov  rsi, type_p
    call append_cstr
    lea  rsi, [head_3]
    call append_cstr
    mov  rax, body_len
    call append_uint
    lea  rsi, [head_4]
    call append_cstr
    mov  rsi, body_p                    ; append the body
    mov  rcx, body_len
    rep  movsb
    lea  r14, [response]                ; r14 = send cursor, rbx = bytes left
    mov  rbx, rdi
    sub  rbx, r14
.send_more:
    mov  ARG1, r13
    mov  ARG2, r14
    mov  ARG3, rbx
    mov  ARG4d, SEND_FLAGS
    CCALL send
    SSIZE_RESULT
    test rax, rax
    jle  .sent                          ; peer gone: give up on this connection
    add  r14, rax
    sub  rbx, rax
    jnz  .send_more
.sent:
    mov  ARG1, r13
    mov  ARG2d, SHUT_WR
    CCALL shutdown

.close:
    mov  ARG1, r13
    CCALL CLOSE_SOCKET
    test r15d, r15d
    jz   .accept

    ; ---- /shutdown: stop listening and exit 0 -------------------------------------------
    mov  ARG1, r12
    CCALL CLOSE_SOCKET
%ifidn __OUTPUT_FORMAT__, win64
    CCALL WSACleanup
%endif
    xor  eax, eax
    FUNC_END

.fail:
    mov  eax, 1
    FUNC_END

; path_equals - internal helper: is the request path equal to a literal?
;   in:  r8 = path, r9 = path length, rdi = literal, r10 = literal length
;   out: ZF set (je) if equal          clobbers rcx, rsi, rdi
path_equals:
    cmp  r9, r10
    jne  .done                          ; different lengths: ZF clear
    mov  rsi, r8
    mov  rcx, r10
    repe cmpsb                          ; ZF set if all bytes matched
.done:
    ret

; append_cstr - copy a zero-terminated string (without the terminator).
;   in:  rdi = destination, rsi = source      out: rdi = end of the copied text
;   clobbers rax, rsi
append_cstr:
    mov  al, [rsi]
    test al, al
    jz   .done
    mov  [rdi], al
    inc  rdi
    inc  rsi
    jmp  append_cstr
.done:
    ret

; append_uint - write an unsigned integer in decimal.
;   in:  rdi = destination, rax = value       out: rdi = end of the digits
;   clobbers rax, rcx, rdx, r9
;   Digits come out least significant first, so they are pushed and then popped in order.
append_uint:
    mov  ecx, 10
    xor  r9d, r9d
.divide:
    xor  edx, edx
    div  rcx                            ; rax = value / 10, rdx = next digit
    add  edx, '0'
    push rdx
    inc  r9
    test rax, rax
    jnz  .divide
.emit:
    pop  rax
    mov  [rdi], al
    inc  rdi
    dec  r9
    jnz  .emit
    ret
