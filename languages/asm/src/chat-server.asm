; Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
;
; Approach (the same design as the C version): one thread and one poll() event loop over
; non-blocking sockets, on the C runtime's BSD socket API as in the http task (Winsock 2 on
; Windows: WSAPoll, ioctlsocket; Linux: poll, fcntl). Each client has an input buffer (bytes up to
; the next '\n') and an output buffer. A MSG line is formatted once and appended to the output
; buffer of every member of the room, sender included, in the order the server reads the lines;
; because one thread does everything, every receiver sees one room's messages in the same order,
; a client receives exactly the messages processed after its OK, and nothing overtakes anything.
; Output is sent right away as far as the socket takes it; the rest waits for POLLOUT, so a slow
; reader only grows its own buffer. QUIT queues BYE and closes the connection once it is sent.
; SHUTDOWN sends BYE (blocking), closes every socket and exits 0. Rooms are kept in an array
; searched linearly (the data has 20 rooms); a room's members are an array of client pointers.
;
; Socket API differences (on top of abi.inc), as in http.asm:
;                      Windows (Winsock)               Linux (POSIX)
;   poll               WSAPoll, 16-byte WSAPOLLFD      poll, 8-byte pollfd
;   POLLIN/OUT/ERR/HUP 0x300 / 0x10 / 0x1 / 0x2        0x1 / 0x4 / 0x8 / 0x10
;   non-blocking       ioctlsocket(FIONBIO)            fcntl(F_SETFL, O_NONBLOCK)
;   "would block"      WSAGetLastError() = 10035       errno = EAGAIN (11)
;   send flags         0                               MSG_NOSIGNAL (no SIGPIPE)

%include "abi.inc"

CEXTERN atoll, socket, bind, listen, accept, recv, send, realloc, calloc, free, fputs, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
    CEXTERN WSAStartup, WSACleanup, closesocket, ioctlsocket, WSAPoll, WSAGetLastError
    %define CLOSE_SOCKET closesocket
    %define POLL WSAPoll
    SEND_FLAGS  equ 0
    POLLIN      equ 0x0300              ; POLLRDNORM | POLLRDBAND
    POLLOUT     equ 0x0010
    POLLERR     equ 0x0001
    POLLHUP     equ 0x0002
    PFD_SIZE    equ 16                  ; WSAPOLLFD: SOCKET fd; short events, revents
    PFD_EVENTS  equ 8
    PFD_REVENTS equ 10
    FIONBIO     equ 0x8004667E
    WOULD_BLOCK equ 10035               ; WSAEWOULDBLOCK
    %macro SOCKET_RESULT 0              ; SOCKET is already 64 bits
    %endmacro
    %macro SSIZE_RESULT 0               ; int -> 64-bit
        movsxd rax, eax
    %endmacro
    %macro STORE_FD 2                   ; STORE_FD [pollfd], socket register
        mov  qword %1, %2
    %endmacro
%else
    CEXTERN stderr
    CEXTERN close, poll, fcntl, __errno_location
    %define CLOSE_SOCKET close
    %define POLL poll
    SEND_FLAGS  equ 0x4000              ; MSG_NOSIGNAL
    POLLIN      equ 0x0001
    POLLOUT     equ 0x0004
    POLLERR     equ 0x0008
    POLLHUP     equ 0x0010
    PFD_SIZE    equ 8                   ; struct pollfd: int fd; short events, revents
    PFD_EVENTS  equ 4
    PFD_REVENTS equ 6
    F_SETFL     equ 4
    O_NONBLOCK  equ 0x800
    WOULD_BLOCK equ 11                  ; EAGAIN
    %macro SOCKET_RESULT 0              ; int -> 64-bit, so -1 compares equal everywhere
        movsxd rax, eax
    %endmacro
    %macro SSIZE_RESULT 0               ; ssize_t is already 64 bits
    %endmacro
    %macro STORE_FD 2
        mov  dword %1, %2 %+ d
    %endmacro
%endif

AF_INET     equ 2
SOCK_STREAM equ 1
READ_CHUNK  equ 16384

; Client record (calloc'ed)
CL_SOCK    equ 0                        ; qword
CL_IN      equ 8                        ; buffer: data, len, cap
CL_INLEN   equ 16
CL_OUT     equ 32                       ; buffer: data, len, cap
CL_OUTLEN  equ 40
CL_SENT    equ 56                       ; bytes of out already sent
CL_ROOM    equ 64                       ; dword: room index, -1 before JOIN
CL_QUIT    equ 68                       ; dword: BYE queued, close once out is empty
CL_DEAD    equ 72                       ; dword: to be removed at the end of this loop iteration
CL_NAMELEN equ 76                       ; dword
CL_NAME    equ 80                       ; 32 bytes
CL_SIZE    equ 112

; Room record
RM_NAME    equ 0                        ; 32 bytes
RM_NAMELEN equ 32                       ; qword
RM_MEMBERS equ 40                       ; qword: array of client pointers
RM_N       equ 48
RM_CAP     equ 56
RM_SIZE    equ 64

section RODATA
text_ok:    db "OK", 10
text_err:   db "ERR", 10
text_bye:   db "BYE", 10
err_mem:    db "chat-server: out of memory", 10, 0
err_net:    db "chat-server: cannot listen on the port", 10, 0
err_poll:   db "chat-server: poll failed", 10, 0
err_usage:  db "usage: chat-server port", 10, 0

section .bss
alignb 8
clients:    resq 1                      ; client pointers
n_clients:  resq 1
cap_clients: resq 1
rooms:      resq 1                      ; room records
n_rooms:    resq 1
cap_rooms:  resq 1
fds:        resq 1                      ; poll array
cap_fds:    resq 1
msg_buf:    resq 1                      ; one formatted room message
msg_cap:    resq 1
shutting:   resq 1
wsadata:    resb 512
read_buf:   resb READ_CHUNK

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

; buf_append(ARG1 = buffer {data, len, cap}, ARG2 = bytes, ARG3 = count): grows by doubling.
; Register allocation: rbx buffer, r12 source, r13 count.
buf_append:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  rax, [rbx + 8]
    add  rax, r13                       ; bytes needed
    cmp  rax, [rbx + 16]
    jbe  .room
    mov  rcx, [rbx + 16]
.double:
    test rcx, rcx
    jnz  .twice
    mov  ecx, 1024
    jmp  .fits
.twice:
    add  rcx, rcx
.fits:
    cmp  rax, rcx
    ja   .double
    mov  [rbx + 16], rcx
    mov  ARG2, rcx
    mov  ARG1, [rbx]
    call xrealloc
    mov  [rbx], rax
.room:
    mov  rdi, [rbx]
    add  rdi, [rbx + 8]
    mov  rsi, r12
    mov  rcx, r13
    rep  movsb
    add  [rbx + 8], r13
    FUNC_END

; would_block() -> eax = 1 if the last socket call failed only because it would block.
would_block:
    FUNC_BEGIN 0
%ifidn __OUTPUT_FORMAT__, win64
    CCALL WSAGetLastError
%else
    CCALL __errno_location
    mov  eax, [rax]
%endif
    cmp  eax, WOULD_BLOCK
    sete al
    movzx eax, al
    FUNC_END

; set_nonblocking(ARG1 = socket, ARG2d = 1 non-blocking / 0 blocking).
set_nonblocking:
    FUNC_BEGIN 16
%ifidn __OUTPUT_FORMAT__, win64
    mov  [rsp + LOCALS], edx            ; u_long argument
    mov  edx, FIONBIO
    lea  r8, [rsp + LOCALS]
    CCALL ioctlsocket
%else
    mov  edx, esi
    shl  edx, 11                        ; 1 -> O_NONBLOCK
    mov  esi, F_SETFL
    xor  eax, eax
    CCALL fcntl
%endif
    FUNC_END

; flush_client(ARG1 = client): send as much pending output as the socket takes now.
; Register allocation: rbx client.
flush_client:
    FUNC_BEGIN 0
    mov  rbx, ARG1
.send:
    cmp  dword [rbx + CL_DEAD], 0
    jne  .check
    mov  rax, [rbx + CL_SENT]
    cmp  rax, [rbx + CL_OUTLEN]
    jae  .check
    mov  ARG2, [rbx + CL_OUT]
    add  ARG2, rax
    mov  ARG3, [rbx + CL_OUTLEN]
    sub  ARG3, rax
    mov  ARG1, [rbx + CL_SOCK]
    mov  ARG4d, SEND_FLAGS
    CCALL send
    SSIZE_RESULT
    test rax, rax
    jle  .failed
    add  [rbx + CL_SENT], rax
    jmp  .send
.failed:
    jz   .gone                          ; (flags still from the test)
    call would_block
    test eax, eax
    jnz  .done                          ; full: the rest waits for POLLOUT
.gone:
    mov  dword [rbx + CL_DEAD], 1       ; gone away: writes to it are ignored
.check:
    mov  rax, [rbx + CL_SENT]
    cmp  rax, [rbx + CL_OUTLEN]
    jne  .done
    mov  qword [rbx + CL_OUTLEN], 0
    mov  qword [rbx + CL_SENT], 0
    cmp  dword [rbx + CL_QUIT], 0
    je   .done
    mov  dword [rbx + CL_DEAD], 1       ; BYE is out: close
.done:
    FUNC_END

; reply(ARG1 = client, ARG2 = text, ARG3 = length): queue the text and send it.
reply:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    lea  ARG1, [rbx + CL_OUT]
    call buf_append
    mov  ARG1, rbx
    call flush_client
    FUNC_END

; valid_name - internal: rsi = text, rcx = length -> eax = 1 if it is 1..32 characters of
; A-Z a-z 0-9 _ -. Clobbers rax, rdx, r8, r9.
valid_name:
    xor  eax, eax
    test rcx, rcx
    jz   .no
    cmp  rcx, 32
    ja   .no
    xor  edx, edx
.char:
    cmp  rdx, rcx
    jae  .yes
    movzx r8d, byte [rsi + rdx]
    lea  r9d, [r8 - 'A']
    cmp  r9d, 25
    jbe  .ok
    lea  r9d, [r8 - 'a']
    cmp  r9d, 25
    jbe  .ok
    lea  r9d, [r8 - '0']
    cmp  r9d, 9
    jbe  .ok
    cmp  r8d, '_'
    je   .ok
    cmp  r8d, '-'
    jne  .no
.ok:
    inc  rdx
    jmp  .char
.yes:
    mov  eax, 1
.no:
    ret

; find_room(ARG1 = name, ARG2 = length) -> eax = room index, created if new.
; Register allocation: rbx index, r12 name, r13 length.
find_room:
    FUNC_BEGIN 0
    mov  r12, ARG1
    mov  r13, ARG2
    xor  ebx, ebx
.search:
    cmp  rbx, [n_rooms]
    jae  .new
    imul rdi, rbx, RM_SIZE
    add  rdi, [rooms]
    cmp  [rdi + RM_NAMELEN], r13
    jne  .next
    mov  rsi, r12
    mov  rcx, r13
    repe cmpsb
    je   .found
.next:
    inc  rbx
    jmp  .search
.found:
    mov  eax, ebx
    FUNC_END
.new:
    mov  rax, [n_rooms]
    cmp  rax, [cap_rooms]
    jb   .room
    mov  rax, [cap_rooms]
    add  rax, rax
    jnz  .grow
    mov  eax, 16
.grow:
    mov  [cap_rooms], rax
    imul ARG2, rax, RM_SIZE
    mov  ARG1, [rooms]
    call xrealloc
    mov  [rooms], rax
.room:
    imul rdi, rbx, RM_SIZE
    add  rdi, [rooms]
    mov  rdx, rdi
    xor  eax, eax
    mov  ecx, RM_SIZE
    rep  stosb
    mov  rdi, rdx
    mov  rsi, r12
    mov  rcx, r13
    rep  movsb
    mov  [rdx + RM_NAMELEN], r13
    inc  qword [n_rooms]
    mov  eax, ebx
    FUNC_END

; leave_room - internal: ARG1 = client; removes it from its room (member order does not
; matter: the last member takes its place). Clobbers rax, rcx, rdx, r8, r9, r10.
leave_room:
    mov  r9, ARG1
    movsxd rax, dword [r9 + CL_ROOM]
    test rax, rax
    js   .done
    imul rax, rax, RM_SIZE
    add  rax, [rooms]
    mov  r8, [rax + RM_MEMBERS]
    mov  rcx, [rax + RM_N]
    xor  edx, edx
.find:
    cmp  rdx, rcx
    jae  .left
    cmp  [r8 + rdx * 8], r9
    je   .remove
    inc  rdx
    jmp  .find
.remove:
    dec  rcx
    mov  [rax + RM_N], rcx
    mov  r10, [r8 + rcx * 8]
    mov  [r8 + rdx * 8], r10
.left:
    mov  dword [r9 + CL_ROOM], -1
.done:
    ret

; command(ARG1 = client, ARG2 = line, ARG3 = length without the line end).
; Register allocation: rbx client, r12 line, r13 length, r14 room record / room text,
; r15 message length / room text length; local: member index.
command:
    FUNC_BEGIN 16
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    cmp  r13, 4                         ; MSG <text>, after JOIN
    jb   .join
    cmp  dword [r12], 'MSG '
    jne  .join
    cmp  dword [rbx + CL_ROOM], 0
    jl   .join

    movsxd r14, dword [rbx + CL_ROOM]   ; "<room> <name>: <text>\n", formatted once
    imul r14, r14, RM_SIZE
    add  r14, [rooms]
    mov  r15, [r14 + RM_NAMELEN]
    mov  eax, [rbx + CL_NAMELEN]
    add  r15, rax
    add  r15, r13                       ; + 1 + 2 + (len - 4) + 1
    mov  rax, [msg_cap]
    cmp  r15, rax
    jbe  .format
    lea  rax, [r15 + 4096]
    mov  [msg_cap], rax
    mov  ARG2, rax
    mov  ARG1, [msg_buf]
    call xrealloc
    mov  [msg_buf], rax
.format:
    mov  rdi, [msg_buf]
    lea  rsi, [r14 + RM_NAME]
    mov  rcx, [r14 + RM_NAMELEN]
    rep  movsb
    mov  byte [rdi], ' '
    inc  rdi
    lea  rsi, [rbx + CL_NAME]
    mov  ecx, [rbx + CL_NAMELEN]
    rep  movsb
    mov  word [rdi], ': '
    add  rdi, 2
    lea  rsi, [r12 + 4]
    lea  rcx, [r13 - 4]
    rep  movsb
    mov  byte [rdi], 10
    mov  qword [rsp + LOCALS], 0
.member:
    mov  rax, [rsp + LOCALS]
    cmp  rax, [r14 + RM_N]
    jae  .done
    mov  rcx, [r14 + RM_MEMBERS]
    mov  r12, [rcx + rax * 8]           ; (the line is no longer needed)
    lea  ARG1, [r12 + CL_OUT]
    mov  ARG2, [msg_buf]
    mov  ARG3, r15
    call buf_append
    mov  ARG1, r12
    call flush_client
    inc  qword [rsp + LOCALS]
    jmp  .member

.join:                                  ; JOIN <room> <name>, once
    cmp  r13, 5
    jb   .quit
    cmp  dword [r12], 'JOIN'
    jne  .quit
    cmp  byte [r12 + 4], ' '
    jne  .quit
    cmp  dword [rbx + CL_ROOM], 0
    jge  .quit
    lea  r14, [r12 + 5]                 ; room text
    lea  rcx, [r13 - 5]
    xor  r15d, r15d
.find_space:
    cmp  r15, rcx
    jae  .error
    cmp  byte [r14 + r15], ' '
    je   .space
    inc  r15
    jmp  .find_space
.space:
    mov  rsi, r14
    mov  rcx, r15
    call valid_name
    test eax, eax
    jz   .error
    lea  rsi, [r14 + r15 + 1]           ; name: the rest of the line
    lea  rcx, [r12 + r13]
    sub  rcx, rsi
    call valid_name
    test eax, eax
    jz   .error
    mov  [rbx + CL_NAMELEN], ecx
    lea  rdi, [rbx + CL_NAME]
    rep  movsb
    mov  ARG1, r14
    mov  ARG2, r15
    call find_room
    mov  [rbx + CL_ROOM], eax
    imul r14, rax, RM_SIZE              ; append the client to the members
    add  r14, [rooms]
    mov  rax, [r14 + RM_N]
    cmp  rax, [r14 + RM_CAP]
    jb   .add_member
    mov  rax, [r14 + RM_CAP]
    add  rax, rax
    jnz  .grow_members
    mov  eax, 32
.grow_members:
    mov  [r14 + RM_CAP], rax
    lea  ARG2, [rax * 8]
    mov  ARG1, [r14 + RM_MEMBERS]
    call xrealloc
    mov  [r14 + RM_MEMBERS], rax
.add_member:
    mov  rax, [r14 + RM_N]
    mov  rcx, [r14 + RM_MEMBERS]
    mov  [rcx + rax * 8], rbx
    inc  qword [r14 + RM_N]
    lea  ARG2, [text_ok]
    mov  ARG3d, 3
    jmp  .reply

.quit:
    cmp  r13, 4
    jne  .shutdown
    cmp  dword [r12], 'QUIT'
    jne  .shutdown
    mov  ARG1, rbx
    call leave_room
    mov  dword [rbx + CL_QUIT], 1
    lea  ARG2, [text_bye]
    mov  ARG3d, 4
    jmp  .reply
.shutdown:
    cmp  r13, 8
    jne  .error
    mov  rax, 'SHUTDOWN'
    cmp  [r12], rax
    jne  .error
    mov  qword [shutting], 1
    lea  ARG2, [text_bye]
    mov  ARG3d, 4
    jmp  .reply
.error:
    lea  ARG2, [text_err]
    mov  ARG3d, 4
.reply:
    mov  ARG1, rbx
    call reply
.done:
    FUNC_END

; read_client(ARG1 = client): read what has arrived and run every complete line.
; Register allocation: rbx client, r12 start of the next line, r13 its '\n'.
read_client:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  ARG1, [rbx + CL_SOCK]
    lea  ARG2, [read_buf]
    mov  ARG3d, READ_CHUNK
    xor  ARG4d, ARG4d
    CCALL recv
    SSIZE_RESULT
    test rax, rax
    jg   .received
    jz   .gone
    call would_block
    test eax, eax
    jnz  .done
.gone:
    mov  dword [rbx + CL_DEAD], 1       ; disconnected without QUIT
.done:
    FUNC_END
.received:
    mov  ARG3, rax
    lea  ARG2, [read_buf]
    lea  ARG1, [rbx + CL_IN]
    call buf_append
    xor  r12d, r12d
.line:
    mov  rsi, [rbx + CL_IN]
    mov  rcx, [rbx + CL_INLEN]
    mov  rdx, r12
.find_newline:
    cmp  rdx, rcx
    jae  .keep_rest
    cmp  byte [rsi + rdx], 10
    je   .newline
    inc  rdx
    jmp  .find_newline
.newline:
    mov  r13, rdx
    mov  rax, rdx
    sub  rax, r12                       ; length
    jz   .run
    cmp  byte [rsi + rdx - 1], 13       ; "\r\n" line end
    jne  .run
    dec  rax
.run:
    lea  ARG2, [rsi + r12]
    mov  ARG3, rax
    mov  ARG1, rbx
    call command
    lea  r12, [r13 + 1]
    cmp  dword [rbx + CL_QUIT], 0
    jne  .keep_rest
    cmp  dword [rbx + CL_DEAD], 0
    jne  .keep_rest
    cmp  qword [shutting], 0
    je   .line
.keep_rest:                             ; move the unfinished line to the front
    mov  rdi, [rbx + CL_IN]
    lea  rsi, [rdi + r12]
    mov  rcx, [rbx + CL_INLEN]
    sub  rcx, r12
    mov  [rbx + CL_INLEN], rcx
    rep  movsb
    FUNC_END

; close_client(ARG1 = client): leave the room, close the socket, free everything.
close_client:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    call leave_room
    mov  ARG1, [rbx + CL_SOCK]
    CCALL CLOSE_SOCKET
    mov  ARG1, [rbx + CL_IN]
    CCALL free
    mov  ARG1, [rbx + CL_OUT]
    CCALL free
    mov  ARG1, rbx
    CCALL free
    FUNC_END

; Register allocation in main: r12 listening socket, r13 clients polled, r14 index, r15 the
; poll array; rbx client. Locals: +0 struct sockaddr_in.
main:
    FUNC_BEGIN 16
    cmp  ARG1d, 2
    jge  .args_ok
    lea  ARG1, [err_usage]
    call die
.args_ok:
    mov  rax, ARG2
    mov  ARG1, [rax + 8]
    CCALL atoll
    mov  rbx, rax                       ; port
%ifidn __OUTPUT_FORMAT__, win64
    mov  ARG1d, 0x0202                  ; WSAStartup(MAKEWORD(2,2), &wsadata)
    lea  ARG2, [wsadata]
    CCALL WSAStartup
    test eax, eax
    jnz  .net_fail
%endif
    mov  ARG1d, AF_INET
    mov  ARG2d, SOCK_STREAM
    xor  ARG3d, ARG3d
    CCALL socket
    SOCKET_RESULT
    cmp  rax, -1
    je   .net_fail
    mov  r12, rax
    mov  word [rsp + LOCALS], AF_INET   ; 127.0.0.1:port
    mov  eax, ebx
    xchg al, ah                         ; htons
    mov  word [rsp + LOCALS + 2], ax
    mov  dword [rsp + LOCALS + 4], 0x0100007F
    mov  qword [rsp + LOCALS + 8], 0
    mov  ARG1, r12
    lea  ARG2, [rsp + LOCALS]
    mov  ARG3d, 16
    CCALL bind
    test eax, eax
    jnz  .net_fail
    mov  ARG1, r12
    mov  ARG2d, 512
    CCALL listen
    test eax, eax
    jnz  .net_fail
    mov  ARG1, r12
    mov  ARG2d, 1
    call set_nonblocking

.loop:
    cmp  qword [shutting], 0
    jne  .shutdown
    mov  rax, [n_clients]               ; one pollfd per socket: the listener, then the clients
    inc  rax
    cmp  rax, [cap_fds]
    jbe  .fds_ready
    add  rax, rax
    mov  [cap_fds], rax
    imul ARG2, rax, PFD_SIZE
    mov  ARG1, [fds]
    call xrealloc
    mov  [fds], rax
.fds_ready:
    mov  r15, [fds]
    STORE_FD [r15], r12
    mov  word [r15 + PFD_EVENTS], POLLIN
    mov  word [r15 + PFD_REVENTS], 0
    mov  r13, [n_clients]
    xor  r14d, r14d
.fill:
    cmp  r14, r13
    jae  .poll
    mov  rax, [clients]
    mov  rbx, [rax + r14 * 8]
    lea  rdx, [r14 + 1]
    imul rdx, rdx, PFD_SIZE
    add  rdx, r15
    mov  r8, [rbx + CL_SOCK]
    STORE_FD [rdx], r8
    xor  ecx, ecx
    cmp  dword [rbx + CL_QUIT], 0
    jne  .no_read
    mov  ecx, POLLIN
.no_read:
    mov  rax, [rbx + CL_OUTLEN]
    cmp  rax, [rbx + CL_SENT]
    jbe  .no_write
    or   ecx, POLLOUT
.no_write:
    mov  [rdx + PFD_EVENTS], cx
    mov  word [rdx + PFD_REVENTS], 0
    inc  r14
    jmp  .fill
.poll:
    mov  ARG1, r15
    lea  ARG2, [r13 + 1]
    mov  ARG3d, -1
    CCALL POLL
    test eax, eax
    js   .poll_fail

    xor  r14d, r14d                     ; serve the clients
.serve:
    cmp  r14, r13
    jae  .accept
    cmp  qword [shutting], 0
    jne  .accept
    mov  rax, [clients]
    mov  rbx, [rax + r14 * 8]
    lea  rax, [r14 + 1]
    imul rax, rax, PFD_SIZE
    movzx eax, word [r15 + rax + PFD_REVENTS]
    mov  [rsp + LOCALS], eax            ; revents
    test eax, POLLOUT
    jz   .no_flush
    mov  ARG1, rbx
    call flush_client
.no_flush:
    mov  eax, [rsp + LOCALS]
    test eax, POLLIN | POLLHUP | POLLERR
    jz   .served
    cmp  dword [rbx + CL_QUIT], 0
    jne  .hangup
    cmp  dword [rbx + CL_DEAD], 0
    jne  .hangup
    mov  ARG1, rbx
    call read_client
    jmp  .served
.hangup:
    test eax, POLLIN
    jnz  .served
    test eax, POLLHUP | POLLERR
    jz   .served
    mov  dword [rbx + CL_DEAD], 1
.served:
    inc  r14
    jmp  .serve

.accept:                                ; accept every waiting connection
    test word [r15 + PFD_REVENTS], POLLIN
    jz   .remove
.accept_one:
    mov  ARG1, r12
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d
    CCALL accept
    SOCKET_RESULT
    cmp  rax, -1
    je   .remove
    mov  r14, rax
    mov  ARG1, r14
    mov  ARG2d, 1
    call set_nonblocking
    mov  ARG1d, 1
    mov  ARG2d, CL_SIZE
    CCALL calloc
    test rax, rax
    jz   .nomem
    mov  rbx, rax
    mov  [rbx + CL_SOCK], r14
    mov  dword [rbx + CL_ROOM], -1
    mov  rax, [n_clients]
    cmp  rax, [cap_clients]
    jb   .add_client
    mov  rax, [cap_clients]
    add  rax, rax
    jnz  .grow_clients
    mov  eax, 64
.grow_clients:
    mov  [cap_clients], rax
    lea  ARG2, [rax * 8]
    mov  ARG1, [clients]
    call xrealloc
    mov  [clients], rax
.add_client:
    mov  rax, [n_clients]
    mov  rcx, [clients]
    mov  [rcx + rax * 8], rbx
    inc  qword [n_clients]
    jmp  .accept_one

.remove:                                ; close the dead clients, keeping the others in order
    cmp  qword [shutting], 0
    jne  .loop
    xor  r14d, r14d                     ; read index
    xor  r13d, r13d                     ; write index
.compact:
    cmp  r14, [n_clients]
    jae  .compacted
    mov  rax, [clients]
    mov  rbx, [rax + r14 * 8]
    cmp  dword [rbx + CL_DEAD], 0
    je   .keep
    mov  ARG1, rbx
    call close_client
    jmp  .compact_next
.keep:
    mov  rax, [clients]
    mov  [rax + r13 * 8], rbx
    inc  r13
.compact_next:
    inc  r14
    jmp  .compact
.compacted:
    mov  [n_clients], r13
    jmp  .loop

.shutdown:                              ; deliver the pending BYE (blocking), close everything
    xor  r14d, r14d
.close_all:
    cmp  r14, [n_clients]
    jae  .closed
    mov  rax, [clients]
    mov  rbx, [rax + r14 * 8]
    cmp  dword [rbx + CL_DEAD], 0
    jne  .close_one
    mov  rax, [rbx + CL_OUTLEN]
    cmp  rax, [rbx + CL_SENT]
    jbe  .close_one
    mov  ARG1, [rbx + CL_SOCK]
    xor  ARG2d, ARG2d
    call set_nonblocking
    mov  ARG1, rbx
    call flush_client
.close_one:
    mov  ARG1, rbx
    call close_client
    inc  r14
    jmp  .close_all
.closed:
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
.poll_fail:
    lea  ARG1, [err_poll]
    call die
.nomem:
    lea  ARG1, [err_mem]
    call die
