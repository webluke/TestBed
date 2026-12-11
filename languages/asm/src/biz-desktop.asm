; Task: biz-desktop - customer records desktop client: load the records over HTTP, show them in
; a list, edit two customers in a form, validate, save them back, read the widgets back.
;
; Approach (GUI tier 3: Win32 user32, the Unicode "W" functions, as ui-list uses its list box):
;   * Window "Customers" with an 800x600 client area: a LISTBOX (bulk-filled with LB_INITSTORAGE
;     + LB_ADDSTRING while WM_SETREDRAW is off), a STATIC label for the id, four single-line EDIT
;     controls, a multi-line EDIT (ES_MULTILINE | ES_WANTRETURN) for the notes, an auto check
;     box for active and a Save button. Values go in with SetWindowTextW / BM_SETCHECK and come
;     back with GetWindowTextW / BM_GETCHECK (UTF-8 <-> UTF-16 with MultiByteToWideChar /
;     WideCharToMultiByte). The notes control uses "\r\n": "\n" becomes "\r\n" on the way in and
;     back on the way out. A list item is renamed by LB_DELETESTRING + LB_INSERTSTRING.
;   * HTTP client API (customer A and the list): WinHTTP, the Windows SDK's HTTP client
;     (WinHttpOpen with no proxy, WinHttpOpenRequest/SendRequest/ReceiveResponse/ReadData).
;   * Customer B: hand-written HTTP/1.1 requests over Winsock with "Connection: close"; the
;     response is read to the end, then the status line, Content-Length and body are taken apart.
;   * JSON: orders-api's hand-written RFC 8259 parser (strings decoded in place) and a serializer
;     for the PUT body (escapes " \ and control characters, everything else raw UTF-8).
;   * Validation: biz-web's code (code points counted as non-continuation bytes).
;   * If BENCH_HOLD_MS is set, the window stays up that long with its message loop running (a
;     thread timer) before it is destroyed - only for screenshots.
;
; Windows only: Linux's native API, Xlib, has no list control, text field or check box (a
; hand-drawn one would be a custom widget, which the task rules out), as in ui-list; the macOS
; build is not supported at all.
;
; Assembly notes: the C runtime provides fopen/fread, realloc/free and fwrite; Win32 calls with
; more than four arguments put the rest on the stack above the shadow space (ARG5...).

%include "abi.inc"

%ifnidn __OUTPUT_FORMAT__, win64
    %error "biz-desktop is implemented for Windows (Win32) only"
%endif

CEXTERN atoll, realloc, calloc, free, fopen, fread, fwrite, fclose, fputs, fflush, exit, getenv
CEXTERN __acrt_iob_func
CEXTERN WSAStartup, WSACleanup, socket, connect, send, recv, closesocket
CEXTERN WinHttpOpen, WinHttpConnect, WinHttpOpenRequest, WinHttpSendRequest
CEXTERN WinHttpReceiveResponse, WinHttpQueryHeaders, WinHttpReadData, WinHttpCloseHandle
CEXTERN GetModuleHandleW, RegisterClassW, AdjustWindowRect, CreateWindowExW, ShowWindow
CEXTERN UpdateWindow, RedrawWindow, PeekMessageW, GetMessageW, TranslateMessage
CEXTERN DispatchMessageW, SendMessageW, DestroyWindow, DefWindowProcW, LoadCursorW
CEXTERN SetWindowTextW, GetWindowTextW, GetWindowTextLengthW, SetTimer, KillTimer
CEXTERN MultiByteToWideChar, WideCharToMultiByte, GetStockObject

%define ARG5  qword [rsp + 32]          ; stack arguments of the current call
%define ARG6  qword [rsp + 40]
%define ARG7  qword [rsp + 48]
%define ARG8  qword [rsp + 56]
%define ARG9  qword [rsp + 64]
%define ARG10 qword [rsp + 72]
%define ARG11 qword [rsp + 80]
%define ARG12 qword [rsp + 88]
OUTARGS equ 64                          ; locals of functions that pass stack arguments start here

CP_UTF8              equ 65001
WM_PAINT             equ 0x000F
WM_SETFONT           equ 0x0030
WM_SETREDRAW         equ 0x000B
WM_TIMER             equ 0x0113
WS_OVERLAPPEDWINDOW  equ 0x00CF0000
WS_CHILD             equ 0x40000000
WS_VISIBLE           equ 0x10000000
WS_VSCROLL           equ 0x00200000
WS_BORDER            equ 0x00800000
WS_TABSTOP           equ 0x00010000
ES_MULTILINE         equ 0x0004
ES_AUTOVSCROLL       equ 0x0040
ES_AUTOHSCROLL       equ 0x0080
ES_WANTRETURN        equ 0x1000
BS_PUSHBUTTON        equ 0x0000
BS_AUTOCHECKBOX      equ 0x0003
LBS_NOTIFY           equ 0x0001
CW_USEDEFAULT        equ -0x80000000
SW_SHOWNORMAL        equ 1
PM_REMOVE            equ 1
COLOR_BTNFACE        equ 15
IDC_ARROW            equ 32512
DEFAULT_GUI_FONT     equ 17
RDW_ALL_NOW          equ 0x0001 | 0x0100 | 0x0080       ; INVALIDATE | UPDATENOW | ALLCHILDREN
BM_GETCHECK          equ 0x00F0
BM_SETCHECK          equ 0x00F1
LB_ADDSTRING         equ 0x0180
LB_INSERTSTRING      equ 0x0181
LB_DELETESTRING      equ 0x0182
LB_SETCURSEL         equ 0x0186
LB_GETTEXT           equ 0x0189
LB_GETTEXTLEN        equ 0x018A
LB_GETCOUNT          equ 0x018B
LB_INITSTORAGE       equ 0x01A8
WINHTTP_NO_PROXY     equ 1
WINHTTP_STATUS_NUMBER equ 19 | 0x20000000                ; QUERY_STATUS_CODE | QUERY_FLAG_NUMBER
AF_INET              equ 2
SOCK_STREAM          equ 1
IPPROTO_TCP          equ 6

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

; Customer record (from the list or B's GET): the four texts as (pointer, length)
C_NAME   equ 0
C_EMAIL  equ 16
C_PHONE  equ 32
C_NOTES  equ 48
C_LIMIT  equ 64                         ; qword
C_ACTIVE equ 72                         ; dword
C_ID     equ 80                         ; qword
C_SIZE   equ 96

; Six form values (texts as pointer, length), in this order; an edit set adds a mask of the
; values it holds (bit i = value i, active = bit 5)
V_NAME   equ 0
V_EMAIL  equ 16
V_PHONE  equ 32
V_CREDIT equ 48
V_NOTES  equ 64
V_ACTIVE equ 80                         ; qword: 0 or 1
ES_MASK  equ 88
ES_SIZE  equ 96

; WSTR32 text : a NUL-terminated UTF-16 string padded to 32 bytes.
%macro WSTR32 1
%%start:
    dw   __utf16__(%1), 0
    times 32 - ($ - %%start) db 0
%endmacro

section RODATA
mode_rb:        db "rb", 0
k_a:            db "a", 0
k_b:            db "b", 0
k_id:           db "id", 0
k_invalid:      db "invalid", 0
k_valid:        db "valid", 0
k_customers:    db "customers", 0
k_name:         db "name", 0
k_email:        db "email", 0
k_phone:        db "phone", 0
k_credit_limit: db "credit_limit", 0
k_active:       db "active", 0
k_notes:        db "notes", 0
edit_keys:      db "name", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0     ; 16 bytes each, V_* order
                db "email", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
                db "phone", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
                db "credit_limit", 0, 0, 0, 0
                db "notes", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
                db "active", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
hex_digits:     db "0123456789abcdef"
t_space:        db " ", 0
t_get:          db "GET", 0
t_put:          db "PUT", 0
rq_path:        db " /customers/", 0
rq_host:        db " HTTP/1.1", 13, 10, "Host: 127.0.0.1:", 0
rq_crlf:        db 13, 10, 0
rq_body:        db "Content-Type: application/json", 13, 10, "Content-Length: ", 0
rq_close:       db "Connection: close", 13, 10, 13, 10, 0
h_content_len:  db "content-length:"
j_id:           db '{"id":', 0
j_name:         db ',"name":', 0
j_email:        db ',"email":', 0
j_phone:        db ',"phone":', 0
j_credit:       db ',"credit_limit":', 0
j_active_true:  db ',"active":true,"notes":', 0
j_active_false: db ',"active":false,"notes":', 0
j_close:        db '}', 0
o_window:       db "window=", 0
o_customers:    db "customers=", 0
o_a_id:         db "a.id=", 0
o_a_errors:     db "a.errors=", 0
o_a_status:     db "a.status=", 0
o_b_id:         db "b.id=", 0
o_b_status:     db "b.status=", 0
o_list_a:       db "list.a=", 0
o_list_b:       db "list.b=", 0
o_form_id:      db "form.id=", 0
o_form_name:    db "form.name=", 0
o_form_email:   db "form.email=", 0
o_form_phone:   db "form.phone=", 0
o_form_credit:  db "form.credit_limit=", 0
o_form_active:  db "form.active=", 0
o_form_notes:   db "form.notes=", 0
o_true:         db "true", 0
o_false:        db "false", 0
o_newline:      db 10, 0
o_comma:        db ",", 0
hold_env:       db "BENCH_HOLD_MS", 0
err_mem:        db "biz-desktop: out of memory", 10, 0
err_usage:      db "usage: biz-desktop port edits.json", 10, 0
err_edits:      db "biz-desktop: bad edits file", 10, 0
err_http:       db "biz-desktop: WinHTTP request failed", 10, 0
err_list:       db "biz-desktop: GET /customers failed or returned a bad document", 10, 0
err_net:        db "biz-desktop: raw HTTP exchange with the records server failed", 10, 0
err_record:     db "biz-desktop: GET of customer B failed or returned a bad record", 10, 0
err_gui:        db "biz-desktop: could not create the window", 10, 0
err_paint:      db "biz-desktop: the window was not painted", 10, 0
err_a_invalid:  db "biz-desktop: customer A's invalid edit passed validation", 10, 0
err_rejected:   db "biz-desktop: a valid edit was rejected", 10, 0

align 2
w_agent:        dw __utf16__("biz-desktop"), 0
w_localhost:    dw __utf16__("127.0.0.1"), 0
w_get:          dw __utf16__("GET"), 0
w_put:          dw __utf16__("PUT"), 0
w_customers:    dw __utf16__("/customers"), 0
w_json_header:  dw __utf16__(`Content-Type: application/json\r\n`), 0
w_class:        dw __utf16__("BenchCustomers"), 0
w_title:        dw __utf16__("Customers"), 0
w_listbox:      dw __utf16__("LISTBOX"), 0
w_static:       dw __utf16__("STATIC"), 0
w_edit:         dw __utf16__("EDIT"), 0
w_button:       dw __utf16__("BUTTON"), 0
w_active:       dw __utf16__("Active"), 0
w_save:         dw __utf16__("Save"), 0
w_empty:        dw 0
w_labels:       WSTR32 "Id"
                WSTR32 "Name"
                WSTR32 "Email"
                WSTR32 "Phone"
                WSTR32 "Credit limit"
                WSTR32 "Notes"

section .bss
alignb 8
jp:         resq 1                      ; JSON parser cursor
jend:       resq 1
jnodes:     resq 1
jn:         resq 1
jcap:       resq 1
jdepth:     resq 1
port:       resq 1
a_id:       resq 1
b_id:       resq 1
a_errors:   resq 1                      ; mask of A's invalid edit
a_status:   resq 1
b_status:   resq 1
hsession:   resq 1                      ; WinHTTP
hconnect:   resq 1
custs:      resq 1                      ; records from GET /customers
ncust:      resq 1
hwin:       resq 1                      ; window and controls
hlist:      resq 1
hid:        resq 1
hname:      resq 1
hemail:     resq 1
hphone:     resq 1
hcredit:    resq 1
hnotes:     resq 1
hactive:    resq 1
hsave:      resq 1
painted:    resq 1
list_body:  resq 3                      ; GET /customers (the records point into it)
body:       resq 3                      ; other response bodies
wbuf:       resq 3                      ; UTF-16 text
tbuf:       resq 3                      ; UTF-8 scratch text
vbuf:       resq 3                      ; texts read back from the widgets
numbuf:     resq 3
putb:       resq 3                      ; PUT body
reqb:       resq 3                      ; raw request
rawin:      resq 3                      ; raw response
outb:       resq 3                      ; stdout
view:       resq 12                     ; values read back (V_*)
es_a_invalid: resq ES_SIZE / 8          ; edit sets
es_a_valid: resq ES_SIZE / 8
es_b_valid: resq ES_SIZE / 8
brec:       resq C_SIZE / 8             ; customer B as loaded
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

; ---- text helpers ---------------------------------------------------------------------------------

; buf_room(ARG1 = buffer, ARG2 = bytes): make room for that many more bytes after B_LEN.
buf_room:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  rax, [rbx + B_LEN]
    add  rax, ARG2
    cmp  rax, [rbx + B_CAP]
    jbe  .done
    lea  ARG2, [rax * 2 + 4096]
    mov  [rbx + B_CAP], ARG2
    mov  ARG1, [rbx + B_PTR]
    call xrealloc
    mov  [rbx + B_PTR], rax
.done:
    FUNC_END

; to_wide(ARG1 = UTF-8 text, ARG2 = length) -> rax = the text as NUL-terminated UTF-16 in wbuf.
; Register allocation: rbx text, r12 length.
to_wide:
    FUNC_BEGIN OUTARGS
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  qword [wbuf + B_LEN], 0
    lea  ARG2, [r12 * 2 + 2]            ; at most one UTF-16 unit per byte
    lea  ARG1, [wbuf]
    call buf_room
    xor  eax, eax
    test r12, r12
    jz   .terminate
    mov  ARG1d, CP_UTF8
    xor  ARG2d, ARG2d
    mov  ARG3, rbx
    mov  ARG4, r12
    mov  rax, [wbuf + B_PTR]
    mov  ARG5, rax
    mov  ARG6, r12
    CCALL MultiByteToWideChar
    mov  eax, eax
.terminate:
    mov  rcx, [wbuf + B_PTR]
    mov  word [rcx + rax * 2], 0
    mov  rax, rcx
    FUNC_END

; from_wide(ARG1 = buffer, ARG2 = UTF-16 units at wbuf): append them as UTF-8 -> rax = offset
; of the text in the buffer, rdx = its length. Register allocation: rbx buffer, r12 units,
; r13 offset.
from_wide:
    FUNC_BEGIN OUTARGS
    mov  rbx, ARG1
    mov  r12, ARG2
    lea  ARG2, [r12 + r12 * 2 + 1]      ; at most 3 bytes per unit
    mov  ARG1, rbx
    call buf_room
    mov  r13, [rbx + B_LEN]
    xor  eax, eax
    test r12, r12
    jz   .converted
    mov  ARG1d, CP_UTF8
    xor  ARG2d, ARG2d
    mov  ARG3, [wbuf + B_PTR]
    mov  ARG4, r12
    mov  rax, [rbx + B_PTR]
    add  rax, r13
    mov  ARG5, rax
    lea  rax, [r12 + r12 * 2 + 1]
    mov  ARG6, rax
    mov  ARG7, 0
    mov  ARG8, 0
    CCALL WideCharToMultiByte
    mov  eax, eax
.converted:
    mov  rdx, rax
    add  [rbx + B_LEN], rdx
    mov  rax, r13
    FUNC_END

; set_text(ARG1 = window, ARG2 = UTF-8 text, ARG3 = length): SetWindowTextW.
set_text:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  ARG1, ARG2
    mov  ARG2, ARG3
    call to_wide
    mov  ARG2, rax
    mov  ARG1, rbx
    CCALL SetWindowTextW
    FUNC_END

; set_number(ARG1 = window, ARG2 = integer): its decimal text into the window.
set_number:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  qword [numbuf + B_LEN], 0
    lea  ARG1, [numbuf]
    call buf_int
    mov  ARG3, [numbuf + B_LEN]
    mov  ARG2, [numbuf + B_PTR]
    mov  ARG1, rbx
    call set_text
    FUNC_END

; set_notes(ARG1 = text, ARG2 = length): into the notes control, "\n" written as "\r\n".
; Register allocation: rbx text, r12 length.
set_notes:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  qword [tbuf + B_LEN], 0
    lea  ARG2, [r12 * 2 + 1]
    lea  ARG1, [tbuf]
    call buf_room
    mov  rdi, [tbuf + B_PTR]
    xor  ecx, ecx
.byte:
    cmp  rcx, r12
    jae  .converted
    mov  al, [rbx + rcx]
    cmp  al, 10
    jne  .plain
    mov  byte [rdi], 13
    inc  rdi
.plain:
    mov  [rdi], al
    inc  rdi
    inc  rcx
    jmp  .byte
.converted:
    mov  ARG3, rdi
    sub  ARG3, [tbuf + B_PTR]
    mov  ARG2, [tbuf + B_PTR]
    mov  ARG1, [hnotes]
    call set_text
    FUNC_END

; get_text(ARG1 = window, ARG2 = buffer): append the window text as UTF-8 -> rax = offset,
; rdx = length. Register allocation: rbx window, r12 buffer, r13 length.
get_text:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  ARG1, rbx
    CCALL GetWindowTextLengthW
    mov  r13d, eax
    mov  qword [wbuf + B_LEN], 0
    lea  ARG2, [r13 * 2 + 2]
    lea  ARG1, [wbuf]
    call buf_room
    mov  ARG1, rbx
    mov  ARG2, [wbuf + B_PTR]
    lea  ARG3, [r13 + 1]
    CCALL GetWindowTextW
    mov  ARG2d, eax
    mov  ARG1, r12
    call from_wide
    FUNC_END

; SEND window, msg, wparam, lparam : rax = SendMessageW(...); the operands must not be ARG
; registers that an earlier mov of the macro overwrites.
%macro SEND 4
    mov  ARG1, %1
    mov  ARG2d, %2
    mov  ARG3, %3
    mov  ARG4, %4
    CCALL SendMessageW
%endmacro

; item_wide(ARG1 = id, ARG2 = name, ARG3 = length) -> rax = "<id> <name>" as UTF-16 in wbuf.
; Register allocation: rbx id, r12 name, r13 length.
item_wide:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  qword [tbuf + B_LEN], 0
    mov  ARG2, rbx
    lea  ARG1, [tbuf]
    call buf_int
    lea  ARG1, [tbuf]
    lea  ARG2, [t_space]
    call buf_lit
    mov  ARG3, r13
    mov  ARG2, r12
    lea  ARG1, [tbuf]
    call buf_put
    mov  ARG2, [tbuf + B_LEN]
    mov  ARG1, [tbuf + B_PTR]
    call to_wide
    FUNC_END

; set_item_text(ARG1 = id, ARG2 = name, ARG3 = length): item id - 1 becomes "<id> <name>" (a list
; box has no "set item text": delete it and insert the new text at its index) and is selected.
; Register allocation: r14 index.
set_item_text:
    FUNC_BEGIN 0
    lea  r14, [ARG1 - 1]
    call item_wide
    SEND [hlist], LB_DELETESTRING, r14, 0
    SEND [hlist], LB_INSERTSTRING, r14, [wbuf + B_PTR]
    SEND [hlist], LB_SETCURSEL, r14, 0
    FUNC_END

; item_text(ARG1 = index, ARG2 = buffer): append the item's text -> rax = offset, rdx = length.
; Register allocation: rbx index, r12 buffer, r13 length.
item_text:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    SEND [hlist], LB_GETTEXTLEN, rbx, 0
    mov  r13d, eax
    mov  qword [wbuf + B_LEN], 0
    lea  ARG2, [r13 * 2 + 2]
    lea  ARG1, [wbuf]
    call buf_room
    SEND [hlist], LB_GETTEXT, rbx, [wbuf + B_PTR]
    mov  ARG2d, eax
    mov  ARG1, r12
    call from_wide
    FUNC_END

; ---- records and edits ------------------------------------------------------------------------------

; STR_FIELD key, offset : record field from the string member (r12d = object, r13 = record);
; jumps to .bad if it is missing or not a string.
%macro STR_FIELD 2
    mov  ARG1d, r12d
    lea  ARG2, [%1]
    call string_member
    jc   .bad
    mov  [r13 + %2], rax
    mov  [r13 + %2 + 8], rdx
%endmacro

; read_record(ARG1d = object node, ARG2 = record) -> eax = 1 if it is a complete customer.
; Register allocation: r12d object, r13 record.
read_record:
    FUNC_BEGIN 0
    mov  r12d, ARG1d
    mov  r13, ARG2
    test r12d, r12d
    js   .bad
    mov  ARG1d, r12d
    lea  ARG2, [k_id]
    call int_member
    jc   .bad
    mov  [r13 + C_ID], rax
    mov  ARG1d, r12d
    lea  ARG2, [k_credit_limit]
    call int_member
    jc   .bad
    mov  [r13 + C_LIMIT], rax
    STR_FIELD k_name, C_NAME
    STR_FIELD k_email, C_EMAIL
    STR_FIELD k_phone, C_PHONE
    STR_FIELD k_notes, C_NOTES
    mov  ARG1d, r12d
    lea  ARG2, [k_active]
    call obj_get
    test eax, eax
    js   .bad
    JNODE rcx, eax
    xor  eax, eax
    cmp  dword [rcx + J_TYPE], J_TRUE
    sete al
    mov  [r13 + C_ACTIVE], eax
    mov  eax, 1
    FUNC_END
.bad:
    xor  eax, eax
    FUNC_END

; read_edits(ARG1d = object node, ARG2 = edit set): the values the object holds.
; Register allocation: ebx object, r12 set, r13d member, r14 member node, r15d key index.
read_edits:
    FUNC_BEGIN 0
    mov  ebx, ARG1d
    mov  r12, ARG2
    mov  rdi, r12
    mov  ecx, ES_SIZE
    xor  eax, eax
    rep  stosb
    test ebx, ebx
    js   .bad
    JNODE rax, ebx
    cmp  dword [rax + J_TYPE], J_OBJECT
    jne  .bad
    mov  r13d, [rax + J_CHILD]
.member:
    test r13d, r13d
    js   .done
    JNODE r14, r13d
    xor  r15d, r15d
.key:
    cmp  r15d, 6
    jae  .bad                           ; not one of the six values
    mov  ARG1, [r14 + J_KEY]
    mov  ARG2, [r14 + J_KEYLEN]
    mov  eax, r15d
    shl  eax, 4
    lea  ARG3, [edit_keys]
    add  ARG3, rax
    call span_is
    test eax, eax
    jnz  .found
    inc  r15d
    jmp  .key
.found:
    bts  dword [r12 + ES_MASK], r15d
    cmp  r15d, 5
    je   .active
    cmp  dword [r14 + J_TYPE], J_STRING
    jne  .bad
    mov  eax, r15d
    shl  eax, 4
    mov  rcx, [r14 + J_VAL]
    mov  [r12 + rax], rcx
    mov  rcx, [r14 + J_LEN]
    mov  [r12 + rax + 8], rcx
    jmp  .next
.active:
    xor  eax, eax
    cmp  dword [r14 + J_TYPE], J_TRUE
    sete al
    mov  [r12 + V_ACTIVE], rax
.next:
    mov  r13d, [r14 + J_NEXT]
    jmp  .member
.done:
    FUNC_END
.bad:
    lea  ARG1, [err_edits]
    call die

; ---- the form -----------------------------------------------------------------------------------------

; SET_TEXT window, base, offset : set_text(window, the text span at [base + offset]).
%macro SET_TEXT 3
    mov  ARG3, [%2 + %3 + 8]
    mov  ARG2, [%2 + %3]
    mov  ARG1, [%1]
    call set_text
%endmacro

; fill_form(ARG1 = record): select its item and show it in the form.
fill_form:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  rax, [rbx + C_ID]
    dec  rax
    SEND [hlist], LB_SETCURSEL, rax, 0
    mov  ARG2, [rbx + C_ID]
    mov  ARG1, [hid]
    call set_number
    SET_TEXT hname, rbx, C_NAME
    SET_TEXT hemail, rbx, C_EMAIL
    SET_TEXT hphone, rbx, C_PHONE
    mov  ARG2, [rbx + C_LIMIT]
    mov  ARG1, [hcredit]
    call set_number
    mov  eax, [rbx + C_ACTIVE]
    SEND [hactive], BM_SETCHECK, rax, 0
    mov  ARG2, [rbx + C_NOTES + 8]
    mov  ARG1, [rbx + C_NOTES]
    call set_notes
    FUNC_END

; apply_edits(ARG1 = edit set): put the values it holds into their widgets.
apply_edits:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    test dword [rbx + ES_MASK], 1
    jz   .email
    SET_TEXT hname, rbx, V_NAME
.email:
    test dword [rbx + ES_MASK], 2
    jz   .phone
    SET_TEXT hemail, rbx, V_EMAIL
.phone:
    test dword [rbx + ES_MASK], 4
    jz   .credit
    SET_TEXT hphone, rbx, V_PHONE
.credit:
    test dword [rbx + ES_MASK], 8
    jz   .notes
    SET_TEXT hcredit, rbx, V_CREDIT
.notes:
    test dword [rbx + ES_MASK], 16
    jz   .active
    mov  ARG2, [rbx + V_NOTES + 8]
    mov  ARG1, [rbx + V_NOTES]
    call set_notes
.active:
    test dword [rbx + ES_MASK], 32
    jz   .done
    SEND [hactive], BM_SETCHECK, [rbx + V_ACTIVE], 0
.done:
    FUNC_END

; READ_TEXT window, offset : the window's text into vbuf, its (offset, length) into view.
%macro READ_TEXT 2
    lea  ARG2, [vbuf]
    mov  ARG1, [%1]
    call get_text
    mov  [view + %2], rax
    mov  [view + %2 + 8], rdx
%endmacro

; read_form: the six values back from the widgets into view ("\r\n" in the notes -> "\n").
read_form:
    FUNC_BEGIN 0
    mov  qword [vbuf + B_LEN], 0
    READ_TEXT hname, V_NAME
    READ_TEXT hemail, V_EMAIL
    READ_TEXT hphone, V_PHONE
    READ_TEXT hcredit, V_CREDIT
    READ_TEXT hnotes, V_NOTES
    mov  rax, [vbuf + B_PTR]            ; offsets -> pointers (vbuf no longer moves)
    add  [view + V_NAME], rax
    add  [view + V_EMAIL], rax
    add  [view + V_PHONE], rax
    add  [view + V_CREDIT], rax
    add  [view + V_NOTES], rax
    mov  rsi, [view + V_NOTES]          ; drop each CR that comes before an LF
    mov  rdi, rsi
    mov  rdx, [view + V_NOTES + 8]
    add  rdx, rsi
.byte:
    cmp  rsi, rdx
    jae  .notes_done
    mov  al, [rsi]
    inc  rsi
    cmp  al, 13
    jne  .keep
    cmp  rsi, rdx
    jae  .keep
    cmp  byte [rsi], 10
    je   .byte
.keep:
    mov  [rdi], al
    inc  rdi
    jmp  .byte
.notes_done:
    sub  rdi, [view + V_NOTES]
    mov  [view + V_NOTES + 8], rdi
    SEND [hactive], BM_GETCHECK, 0, 0
    xor  ecx, ecx
    cmp  eax, 1                         ; BST_CHECKED
    sete cl
    mov  [view + V_ACTIVE], rcx
    FUNC_END

; ---- JSON output ----------------------------------------------------------------------------------

; buf_json_string(ARG1 = buffer, ARG2 = text, ARG3 = length): append it as a JSON string: " \ and
; control characters escaped (\b \f \n \r \t, others \u00xx), everything else raw UTF-8.
; Register allocation: rbx buffer, r12 cursor, r13 end, r14 plain run start. Locals: 8 bytes.
buf_json_string:
    FUNC_BEGIN 16
    mov  rbx, ARG1
    lea  r13, [ARG2 + ARG3]
    mov  r12, ARG2
    mov  word [rsp + LOCALS], '"'
    lea  ARG2, [rsp + LOCALS]
    mov  ARG1, rbx
    call buf_lit
    mov  r14, r12
.byte:
    cmp  r12, r13
    jae  .end
    movzx eax, byte [r12]
    cmp  eax, '"'
    je   .escape_self
    cmp  eax, '\'
    je   .escape_self
    cmp  eax, 0x20
    jb   .control
    inc  r12
    jmp  .byte
.escape_self:                           ; a backslash and the character itself
    mov  byte [rsp + LOCALS], '\'
    mov  [rsp + LOCALS + 1], al
    mov  byte [rsp + LOCALS + 2], 0
    jmp  .escape
.control:
    mov  byte [rsp + LOCALS], '\'
    mov  byte [rsp + LOCALS + 2], 0
    mov  cl, 'b'
    cmp  eax, 8
    je   .short
    mov  cl, 'f'
    cmp  eax, 12
    je   .short
    mov  cl, 'n'
    cmp  eax, 10
    je   .short
    mov  cl, 'r'
    cmp  eax, 13
    je   .short
    mov  cl, 't'
    cmp  eax, 9
    je   .short
    mov  dword [rsp + LOCALS], '\u00'
    lea  rcx, [hex_digits]
    mov  edx, eax
    shr  edx, 4
    mov  dl, [rcx + rdx]
    mov  [rsp + LOCALS + 4], dl
    and  eax, 15
    mov  al, [rcx + rax]
    mov  [rsp + LOCALS + 5], al
    mov  byte [rsp + LOCALS + 6], 0
    jmp  .escape
.short:
    mov  [rsp + LOCALS + 1], cl
.escape:
    mov  ARG3, r12                      ; the plain run, then the escape
    sub  ARG3, r14
    mov  ARG2, r14
    mov  ARG1, rbx
    call buf_put
    lea  ARG2, [rsp + LOCALS]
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
    mov  word [rsp + LOCALS], '"'
    lea  ARG2, [rsp + LOCALS]
    mov  ARG1, rbx
    call buf_lit
    FUNC_END

; PUT_LIT label / PUT_STR offset : append to putb a literal / a view text as a JSON string.
%macro PUT_LIT 1
    lea  ARG1, [putb]
    lea  ARG2, [%1]
    call buf_lit
%endmacro
%macro PUT_STR 1
    mov  ARG3, [view + %1 + 8]
    mov  ARG2, [view + %1]
    lea  ARG1, [putb]
    call buf_json_string
%endmacro

; put_body(ARG1 = id): the PUT body for the values in view into putb.
put_body:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  qword [putb + B_LEN], 0
    PUT_LIT j_id
    mov  ARG2, rbx
    lea  ARG1, [putb]
    call buf_int
    PUT_LIT j_name
    PUT_STR V_NAME
    PUT_LIT j_email
    PUT_STR V_EMAIL
    PUT_LIT j_phone
    PUT_STR V_PHONE
    PUT_LIT j_credit
    mov  rsi, [view + V_CREDIT]         ; (validated: 1-7 digits)
    mov  rcx, [view + V_CREDIT + 8]
    call digits_value
    mov  ARG2, rax
    lea  ARG1, [putb]
    call buf_int
    lea  ARG2, [j_active_false]
    lea  rax, [j_active_true]
    cmp  qword [view + V_ACTIVE], 0
    cmovne ARG2, rax
    lea  ARG1, [putb]
    call buf_lit
    PUT_STR V_NOTES
    PUT_LIT j_close
    FUNC_END

; ---- HTTP -----------------------------------------------------------------------------------------

; api_request(ARG1 = method (UTF-16), ARG2 = path (UTF-16), ARG3 = body buffer or 0,
; ARG4 = response buffer) -> eax = the status, through WinHTTP.
; Register allocation: rbx method, r12 path, r13 payload, r14 response, r15 request handle.
; Locals: +0 status, +4 its size, +8 bytes read.
api_request:
    FUNC_BEGIN OUTARGS + 16
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  r14, ARG4
    mov  ARG1, [hconnect]
    mov  ARG2, rbx
    mov  ARG3, r12
    xor  ARG4d, ARG4d                   ; HTTP/1.1
    mov  ARG5, 0                        ; no referrer
    mov  ARG6, 0                        ; no accept types
    mov  ARG7, 0
    CCALL WinHttpOpenRequest
    test rax, rax
    jz   .fail
    mov  r15, rax
    mov  ARG1, r15
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d
    xor  ARG4d, ARG4d
    mov  ARG5, 0
    mov  ARG6, 0
    test r13, r13
    jz   .send
    lea  ARG2, [w_json_header]
    mov  ARG3d, -1                      ; NUL-terminated headers
    mov  ARG4, [r13 + B_PTR]
    mov  rax, [r13 + B_LEN]
    mov  ARG5, rax
    mov  ARG6, rax
.send:
    mov  ARG7, 0
    CCALL WinHttpSendRequest
    test eax, eax
    jz   .fail
    mov  ARG1, r15
    xor  ARG2d, ARG2d
    CCALL WinHttpReceiveResponse
    test eax, eax
    jz   .fail
    mov  dword [rsp + LOCALS + OUTARGS], 0
    mov  dword [rsp + LOCALS + OUTARGS + 4], 4
    mov  ARG1, r15
    mov  ARG2d, WINHTTP_STATUS_NUMBER
    xor  ARG3d, ARG3d
    lea  ARG4, [rsp + LOCALS + OUTARGS]
    lea  rax, [rsp + LOCALS + OUTARGS + 4]
    mov  ARG5, rax
    mov  ARG6, 0
    CCALL WinHttpQueryHeaders
    test eax, eax
    jz   .fail
    mov  qword [r14 + B_LEN], 0
.read:
    mov  ARG2d, 65536
    mov  ARG1, r14
    call buf_room
    mov  ARG1, r15
    mov  ARG2, [r14 + B_PTR]
    add  ARG2, [r14 + B_LEN]
    mov  ARG3d, 65536
    lea  ARG4, [rsp + LOCALS + OUTARGS + 8]
    mov  dword [ARG4], 0
    CCALL WinHttpReadData
    test eax, eax
    jz   .fail
    mov  eax, [rsp + LOCALS + OUTARGS + 8]
    test eax, eax
    jz   .read_all
    add  [r14 + B_LEN], rax
    jmp  .read
.read_all:
    mov  ARG1, r15
    CCALL WinHttpCloseHandle
    mov  eax, [rsp + LOCALS + OUTARGS]
    FUNC_END
.fail:
    lea  ARG1, [err_http]
    call die

; RQ_LIT label : append a literal to reqb.
%macro RQ_LIT 1
    lea  ARG1, [reqb]
    lea  ARG2, [%1]
    call buf_lit
%endmacro

; raw_request(ARG1 = method (C string), ARG2 = body buffer or 0, ARG3 = id, ARG4 = response
; buffer) -> eax = the status: "<method> /customers/<id> HTTP/1.1" with "Connection: close" on
; a new TCP connection; the response is read until the server closes it.
; Register allocation: rbx method, r12 payload, r13 id, r14 response, r15 socket.
; Locals: +0 struct sockaddr_in.
raw_request:
    FUNC_BEGIN 16
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  r14, ARG4
    mov  qword [reqb + B_LEN], 0
    lea  ARG1, [reqb]
    mov  ARG2, rbx
    call buf_lit
    RQ_LIT rq_path
    mov  ARG2, r13
    lea  ARG1, [reqb]
    call buf_int
    RQ_LIT rq_host
    mov  ARG2, [port]
    lea  ARG1, [reqb]
    call buf_int
    RQ_LIT rq_crlf
    test r12, r12
    jz   .no_body_head
    RQ_LIT rq_body
    mov  ARG2, [r12 + B_LEN]
    lea  ARG1, [reqb]
    call buf_int
    RQ_LIT rq_crlf
.no_body_head:
    RQ_LIT rq_close
    test r12, r12
    jz   .built
    mov  ARG3, [r12 + B_LEN]
    mov  ARG2, [r12 + B_PTR]
    lea  ARG1, [reqb]
    call buf_put
.built:
    mov  ARG1d, AF_INET
    mov  ARG2d, SOCK_STREAM
    mov  ARG3d, IPPROTO_TCP
    CCALL socket
    cmp  rax, -1
    je   .fail
    mov  r15, rax
    mov  word [rsp + LOCALS], AF_INET
    mov  eax, [port]
    xchg al, ah                         ; htons
    mov  [rsp + LOCALS + 2], ax
    mov  dword [rsp + LOCALS + 4], 0x0100007F
    mov  qword [rsp + LOCALS + 8], 0
    mov  ARG1, r15
    lea  ARG2, [rsp + LOCALS]
    mov  ARG3d, 16
    CCALL connect
    test eax, eax
    jnz  .fail
    mov  r12, [reqb + B_PTR]            ; send it all
    mov  r13, [reqb + B_LEN]
.send:
    test r13, r13
    jz   .sent
    mov  ARG1, r15
    mov  ARG2, r12
    mov  ARG3d, r13d
    xor  ARG4d, ARG4d
    CCALL send
    test eax, eax
    jle  .fail
    movsxd rax, eax
    add  r12, rax
    sub  r13, rax
    jmp  .send
.sent:
    mov  qword [rawin + B_LEN], 0
.receive:
    mov  ARG2d, 65536
    lea  ARG1, [rawin]
    call buf_room
    mov  ARG1, r15
    mov  ARG2, [rawin + B_PTR]
    add  ARG2, [rawin + B_LEN]
    mov  ARG3d, 65536
    xor  ARG4d, ARG4d
    CCALL recv
    test eax, eax
    jle  .received                      ; closed (or failed: the parse below decides)
    movsxd rax, eax
    add  [rawin + B_LEN], rax
    jmp  .receive
.received:
    mov  ARG1, r15
    CCALL closesocket
    mov  rsi, [rawin + B_PTR]           ; "HTTP/1.1 <status> ..."
    mov  rdx, [rawin + B_LEN]
    xor  ecx, ecx
.status_space:
    cmp  rcx, rdx
    jae  .fail
    cmp  byte [rsi + rcx], ' '
    je   .status
    inc  rcx
    jmp  .status_space
.status:
    inc  rcx
    xor  r13d, r13d
.status_digit:
    cmp  rcx, rdx
    jae  .fail
    movzx eax, byte [rsi + rcx]
    sub  eax, '0'
    cmp  eax, 9
    ja   .status_done
    imul r13d, r13d, 10
    add  r13d, eax
    inc  rcx
    jmp  .status_digit
.status_done:
    xor  ebx, ebx                       ; rbx = end of the head ("\r\n\r\n")
.head_end:
    lea  rax, [rbx + 4]
    cmp  rax, rdx
    ja   .fail
    cmp  dword [rsi + rbx], 0x0A0D0A0D
    je   .head_found
    inc  rbx
    jmp  .head_end
.head_found:
    mov  r12, -1                        ; Content-Length (case-insensitive), -1 if absent
    xor  ecx, ecx
.header_line:
    cmp  rcx, rbx
    jae  .have_length
    cmp  byte [rsi + rcx], 10
    jne  .next_char
    inc  rcx
    lea  rax, [rcx + 15]
    cmp  rax, rbx
    ja   .have_length
    xor  r8d, r8d
    lea  r9, [rsi + rcx]
    lea  r10, [h_content_len]
.name:
    movzx eax, byte [r9 + r8]
    lea  r11d, [rax - 'A']
    cmp  r11d, 25
    ja   .lower
    or   eax, 0x20
.lower:
    cmp  al, [r10 + r8]
    jne  .header_line
    inc  r8
    cmp  r8, 15
    jb   .name
    add  rcx, 15
.spaces:
    cmp  byte [rsi + rcx], ' '
    jne  .length
    inc  rcx
    jmp  .spaces
.length:
    xor  r12d, r12d
.length_digit:
    movzx eax, byte [rsi + rcx]
    sub  eax, '0'
    cmp  eax, 9
    ja   .have_length
    imul r12, r12, 10
    add  r12, rax
    inc  rcx
    jmp  .length_digit
.next_char:
    inc  rcx
    jmp  .header_line
.have_length:
    lea  rax, [rbx + 4]                 ; the body: Content-Length bytes or all that came
    mov  rcx, rdx
    sub  rcx, rax
    cmp  r12, rcx
    jbe  .body_len                      ; (unsigned: -1 means "all")
    mov  r12, rcx
.body_len:
    mov  qword [r14 + B_LEN], 0
    lea  ARG2, [rsi + rax]
    mov  ARG3, r12
    mov  ARG1, r14
    call buf_put
    mov  eax, r13d
    FUNC_END
.fail:
    lea  ARG1, [err_net]
    call die

; ---- output -----------------------------------------------------------------------------------------

; OUT_LIT label : append a literal to outb.
%macro OUT_LIT 1
    lea  ARG1, [outb]
    lea  ARG2, [%1]
    call buf_lit
%endmacro

; OUT_INT value : append a decimal integer to outb (value: memory or a register other than ARG1).
%macro OUT_INT 1
    mov  ARG2, %1
    lea  ARG1, [outb]
    call buf_int
%endmacro

; out_escaped(ARG1 = text, ARG2 = length): append it with \ newline tab written as \\ \n \t,
; then a newline. Register allocation: rbx cursor, r12 end. Locals: 8 bytes.
out_escaped:
    FUNC_BEGIN 16
    mov  rbx, ARG1
    lea  r12, [ARG1 + ARG2]
.byte:
    cmp  rbx, r12
    jae  .end
    movzx eax, byte [rbx]
    inc  rbx
    mov  byte [rsp + LOCALS], '\'
    mov  byte [rsp + LOCALS + 2], 0
    mov  cl, '\'
    cmp  eax, '\'
    je   .two
    mov  cl, 'n'
    cmp  eax, 10
    je   .two
    mov  cl, 't'
    cmp  eax, 9
    je   .two
    mov  [rsp + LOCALS], al
    mov  byte [rsp + LOCALS + 1], 0
    jmp  .put
.two:
    mov  [rsp + LOCALS + 1], cl
.put:
    lea  ARG2, [rsp + LOCALS]
    lea  ARG1, [outb]
    call buf_lit
    jmp  .byte
.end:
    OUT_LIT o_newline
    FUNC_END

; OUT_TEXT key, window : key, then the window's text escaped.
%macro OUT_TEXT 2
    OUT_LIT %1
    mov  qword [tbuf + B_LEN], 0
    lea  ARG2, [tbuf]
    mov  ARG1, %2
    call get_text
    mov  ARG2, rdx
    mov  ARG1, [tbuf + B_PTR]
    add  ARG1, rax
    call out_escaped
%endmacro

; OUT_VIEW key, offset : key, then the view text escaped.
%macro OUT_VIEW 2
    OUT_LIT %1
    mov  ARG2, [view + %2 + 8]
    mov  ARG1, [view + %2]
    call out_escaped
%endmacro

; OUT_ITEM key, index : key, then the list item's text escaped.
%macro OUT_ITEM 2
    OUT_LIT %1
    mov  qword [tbuf + B_LEN], 0
    lea  ARG2, [tbuf]
    mov  ARG1, %2
    call item_text
    mov  ARG2, rdx
    mov  ARG1, [tbuf + B_PTR]
    add  ARG1, rax
    call out_escaped
%endmacro

; ---- window -----------------------------------------------------------------------------------------

; window_proc: notes the first WM_PAINT (DefWindowProcW paints the background).
window_proc:
    cmp  edx, WM_PAINT
    jne  .default
    mov  qword [painted], 1
.default:
    jmp  DefWindowProcW

; pump_messages: dispatch everything queued.
pump_messages:
    FUNC_BEGIN OUTARGS + 48
.next:
    lea  ARG1, [rsp + LOCALS + OUTARGS]
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d
    xor  ARG4d, ARG4d
    mov  ARG5, PM_REMOVE
    CCALL PeekMessageW
    test eax, eax
    jz   .done
    lea  ARG1, [rsp + LOCALS + OUTARGS]
    CCALL TranslateMessage
    lea  ARG1, [rsp + LOCALS + OUTARGS]
    CCALL DispatchMessageW
    jmp  .next
.done:
    FUNC_END

; child(ARG1 = class, ARG2 = text, ARG3d = style, ARG4 = x | y << 16 | w << 32 | h << 48)
; -> rax = a child control of hwin with the GUI font.
; Register allocation: rbx class, r12 text, r13d style, r14 geometry.
child:
    FUNC_BEGIN OUTARGS
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13d, ARG3d
    mov  r14, ARG4
    xor  ARG1d, ARG1d
    mov  ARG2, rbx
    mov  ARG3, r12
    mov  ARG4d, r13d
    or   ARG4d, WS_CHILD | WS_VISIBLE
    movzx eax, r14w
    mov  ARG5, rax
    mov  rax, r14
    shr  rax, 16
    movzx eax, ax
    mov  ARG6, rax
    mov  rax, r14
    shr  rax, 32
    movzx eax, ax
    mov  ARG7, rax
    mov  rax, r14
    shr  rax, 48
    mov  ARG8, rax
    mov  rax, [hwin]
    mov  ARG9, rax
    mov  ARG10, 0
    mov  ARG11, 0
    mov  ARG12, 0
    CCALL CreateWindowExW
    test rax, rax
    jz   .fail
    mov  rbx, rax
    mov  ARG1d, DEFAULT_GUI_FONT
    CCALL GetStockObject
    SEND rbx, WM_SETFONT, rax, 0
    mov  rax, rbx
    FUNC_END
.fail:
    lea  ARG1, [err_gui]
    call die

; GEOM(x, y, w, h) : the packed geometry argument of child.
%define GEOM(x, y, w, h) ((x) | ((y) << 16) | ((w) << 32) | ((h) << 48))

; CHILD dest, class, text, style, x, y, w, h : dest = child(...).
%macro CHILD 8
    lea  ARG1, [%2]
    lea  ARG2, [%3]
    mov  ARG3d, %4
    mov  ARG4, GEOM(%5, %6, %7, %8)
    call child
    mov  [%1], rax
%endmacro

EDIT_STYLE equ WS_BORDER | WS_TABSTOP | ES_AUTOHSCROLL
NOTES_STYLE equ WS_BORDER | WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN

; create_window: the "Customers" window (800x600 client area): list left, form right.
; Register allocation: rbx hInstance, r12 caption index. Locals: +0 WNDCLASSW (72), +80 RECT.
create_window:
    FUNC_BEGIN OUTARGS + 96
    xor  ARG1d, ARG1d
    CCALL GetModuleHandleW
    mov  rbx, rax
    lea  rdi, [rsp + LOCALS + OUTARGS]
    xor  eax, eax
    mov  ecx, 72
    rep  stosb
    lea  rax, [window_proc]
    mov  [rsp + LOCALS + OUTARGS + 8], rax          ; lpfnWndProc
    mov  [rsp + LOCALS + OUTARGS + 24], rbx         ; hInstance
    xor  ARG1d, ARG1d
    mov  ARG2d, IDC_ARROW
    CCALL LoadCursorW
    mov  [rsp + LOCALS + OUTARGS + 40], rax         ; hCursor
    mov  qword [rsp + LOCALS + OUTARGS + 48], COLOR_BTNFACE + 1
    lea  rax, [w_class]
    mov  [rsp + LOCALS + OUTARGS + 64], rax         ; lpszClassName
    lea  ARG1, [rsp + LOCALS + OUTARGS]
    CCALL RegisterClassW
    test eax, eax
    jz   .fail
    mov  qword [rsp + LOCALS + OUTARGS + 80], 0     ; outer size for 800x600 inside
    mov  dword [rsp + LOCALS + OUTARGS + 88], 800
    mov  dword [rsp + LOCALS + OUTARGS + 92], 600
    lea  ARG1, [rsp + LOCALS + OUTARGS + 80]
    mov  ARG2d, WS_OVERLAPPEDWINDOW
    xor  ARG3d, ARG3d
    CCALL AdjustWindowRect
    xor  ARG1d, ARG1d
    lea  ARG2, [w_class]
    lea  ARG3, [w_title]
    mov  ARG4d, WS_OVERLAPPEDWINDOW
    mov  ARG5, CW_USEDEFAULT
    mov  ARG6, CW_USEDEFAULT
    mov  eax, [rsp + LOCALS + OUTARGS + 88]
    sub  eax, [rsp + LOCALS + OUTARGS + 80]
    mov  ARG7, rax
    mov  eax, [rsp + LOCALS + OUTARGS + 92]
    sub  eax, [rsp + LOCALS + OUTARGS + 84]
    mov  ARG8, rax
    mov  ARG9, 0
    mov  ARG10, 0
    mov  ARG11, rbx
    mov  ARG12, 0
    CCALL CreateWindowExW
    test rax, rax
    jz   .fail
    mov  [hwin], rax
    CHILD hlist, w_listbox, w_empty, WS_BORDER | WS_VSCROLL | LBS_NOTIFY, 10, 10, 300, 580
    xor  r12d, r12d                     ; the six captions: x 330, y 14 + 36 i, 100 x 20
.caption:
    mov  rax, r12
    shl  rax, 5
    lea  ARG2, [w_labels]
    add  ARG2, rax
    lea  ARG1, [w_static]
    xor  ARG3d, ARG3d
    imul rax, r12, 36
    add  rax, 14
    shl  rax, 16
    mov  r9, GEOM(330, 0, 100, 20)
    or   r9, rax
    call child
    inc  r12
    cmp  r12, 6
    jb   .caption
    CHILD hid, w_static, w_empty, 0, 440, 14, 200, 20
    CHILD hname, w_edit, w_empty, EDIT_STYLE, 440, 46, 340, 24
    CHILD hemail, w_edit, w_empty, EDIT_STYLE, 440, 82, 340, 24
    CHILD hphone, w_edit, w_empty, EDIT_STYLE, 440, 118, 340, 24
    CHILD hcredit, w_edit, w_empty, EDIT_STYLE, 440, 154, 340, 24
    CHILD hnotes, w_edit, w_empty, NOTES_STYLE, 440, 190, 340, 200
    CHILD hactive, w_button, w_active, WS_TABSTOP | BS_AUTOCHECKBOX, 440, 400, 200, 24
    CHILD hsave, w_button, w_save, WS_TABSTOP | BS_PUSHBUTTON, 440, 440, 100, 32
    FUNC_END
.fail:
    lea  ARG1, [err_gui]
    call die

; fill_list: one item "<id> <name>" per customer, the bulk-load way (no redraw until the end).
; Register allocation: rbx record, r12 records left.
fill_list:
    FUNC_BEGIN 0
    SEND [hlist], WM_SETREDRAW, 0, 0
    mov  rax, [ncust]
    shl  rax, 6
    SEND [hlist], LB_INITSTORAGE, [ncust], rax
    mov  rbx, [custs]
    mov  r12, [ncust]
.item:
    test r12, r12
    jz   .filled
    mov  ARG3, [rbx + C_NAME + 8]
    mov  ARG2, [rbx + C_NAME]
    mov  ARG1, [rbx + C_ID]
    call item_wide
    SEND [hlist], LB_ADDSTRING, 0, [wbuf + B_PTR]
    add  rbx, C_SIZE
    dec  r12
    jmp  .item
.filled:
    SEND [hlist], WM_SETREDRAW, 1, 0
    FUNC_END

; hold_for_screenshot: if BENCH_HOLD_MS is set (screenshots only), keep the window up that many
; milliseconds with the message loop running - a thread timer (SetTimer with no window) ends
; the wait - before the caller closes it. Unset or empty: no hold.
; Register allocation: rbx timer id. Locals: MSG (48 bytes).
hold_for_screenshot:
    FUNC_BEGIN 48
    lea  ARG1, [hold_env]
    CCALL getenv
    test rax, rax
    jz   .done
    cmp  byte [rax], 0
    je   .done
    mov  ARG1, rax
    CCALL atoll
    test rax, rax
    jle  .done
    xor  ARG1d, ARG1d                   ; SetTimer(NULL, 0, ms, NULL)
    xor  ARG2d, ARG2d
    mov  ARG3, rax
    xor  ARG4d, ARG4d
    CCALL SetTimer
    mov  rbx, rax
.wait:
    lea  ARG1, [rsp + LOCALS]
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d
    xor  ARG4d, ARG4d
    CCALL GetMessageW
    test eax, eax
    jle  .held
    cmp  dword [rsp + LOCALS + 8], WM_TIMER     ; our timer: hwnd NULL, wParam = its id
    jne  .dispatch
    cmp  qword [rsp + LOCALS], 0
    jne  .dispatch
    cmp  [rsp + LOCALS + 16], rbx
    je   .held
.dispatch:
    lea  ARG1, [rsp + LOCALS]
    CCALL TranslateMessage
    lea  ARG1, [rsp + LOCALS]
    CCALL DispatchMessageW
    jmp  .wait
.held:
    xor  ARG1d, ARG1d
    mov  ARG2, rbx
    CCALL KillTimer
.done:
    FUNC_END

; ---- main -----------------------------------------------------------------------------------------

; error_name - internal: rbx = field name, r13d = its bit, r12d = 1 once a name was written:
; append the name to outb if A's invalid edit failed that field (comma-separated).
error_name:
    FUNC_BEGIN 0
    test [a_errors], r13d
    jz   .done
    test r12d, r12d
    jz   .first
    OUT_LIT o_comma
.first:
    lea  ARG1, [outb]
    mov  ARG2, rbx
    call buf_lit
.done:
    FUNC_END

; Register allocation: rbx argv, then scratch; r12 the edits root / count, r13 / r14 "a" / "b".
main:
    FUNC_BEGIN OUTARGS
    cmp  ARG1d, 3
    jge  .args_ok
    lea  ARG1, [err_usage]
    call die
.args_ok:
    mov  rbx, ARG2
    mov  ARG1, [rbx + 8]
    CCALL atoll
    mov  [port], rax

    mov  ARG1, [rbx + 16]               ; the edits file: ids and three edit sets
    call read_file
    test rax, rax
    jz   .bad_edits
    mov  ARG1, rax
    mov  ARG2, rdx
    call json_parse
    test eax, eax
    js   .bad_edits
    mov  r12d, eax
    mov  ARG1d, r12d
    lea  ARG2, [k_a]
    call obj_get
    mov  r13d, eax
    mov  ARG1d, r12d
    lea  ARG2, [k_b]
    call obj_get
    mov  r14d, eax
    mov  ARG1d, r13d
    lea  ARG2, [k_id]
    call int_member
    jc   .bad_edits
    mov  [a_id], rax
    mov  ARG1d, r14d
    lea  ARG2, [k_id]
    call int_member
    jc   .bad_edits
    mov  [b_id], rax
    mov  ARG1d, r13d
    lea  ARG2, [k_invalid]
    call obj_get
    lea  ARG2, [es_a_invalid]
    mov  ARG1d, eax
    call read_edits
    mov  ARG1d, r13d
    lea  ARG2, [k_valid]
    call obj_get
    lea  ARG2, [es_a_valid]
    mov  ARG1d, eax
    call read_edits
    mov  ARG1d, r14d
    lea  ARG2, [k_valid]
    call obj_get
    lea  ARG2, [es_b_valid]
    mov  ARG1d, eax
    call read_edits

    mov  ARG1d, 0x0202
    lea  ARG2, [wsadata]
    CCALL WSAStartup
    test eax, eax
    jnz  .net_fail

    ; ---- 1. load the list with the HTTP client API (WinHTTP, no proxy) ----------------------
    lea  ARG1, [w_agent]
    mov  ARG2d, WINHTTP_NO_PROXY
    xor  ARG3d, ARG3d
    xor  ARG4d, ARG4d
    mov  ARG5, 0
    CCALL WinHttpOpen
    test rax, rax
    jz   .http_fail
    mov  [hsession], rax
    mov  ARG1, rax
    lea  ARG2, [w_localhost]
    mov  ARG3d, [port]
    xor  ARG4d, ARG4d
    CCALL WinHttpConnect
    test rax, rax
    jz   .http_fail
    mov  [hconnect], rax
    lea  ARG1, [w_get]
    lea  ARG2, [w_customers]
    xor  ARG3d, ARG3d
    lea  ARG4, [list_body]
    call api_request
    cmp  eax, 200
    jne  .bad_list
    mov  ARG1, [list_body + B_PTR]
    mov  ARG2, [list_body + B_LEN]
    call json_parse
    test eax, eax
    js   .bad_list
    mov  ARG1d, eax
    lea  ARG2, [k_customers]
    call obj_get
    test eax, eax
    js   .bad_list
    JNODE rcx, eax
    cmp  dword [rcx + J_TYPE], J_ARRAY
    jne  .bad_list
    mov  r12, [rcx + J_LEN]
    mov  r13d, [rcx + J_CHILD]
    mov  [ncust], r12
    lea  ARG1, [r12 + 1]
    mov  ARG2d, C_SIZE
    CCALL calloc
    test rax, rax
    jz   .bad_list
    mov  [custs], rax
    mov  rbx, rax
.record:
    test r13d, r13d
    js   .records_done
    mov  ARG2, rbx
    mov  ARG1d, r13d
    call read_record
    test eax, eax
    jz   .bad_list
    add  rbx, C_SIZE
    JNODE rax, r13d
    mov  r13d, [rax + J_NEXT]
    jmp  .record
.records_done:
    mov  rax, [a_id]                    ; A and B must be items of the list
    cmp  rax, 1
    jl   .bad_edits
    cmp  rax, r12
    jg   .bad_edits
    mov  rax, [b_id]
    cmp  rax, 1
    jl   .bad_edits
    cmp  rax, r12
    jg   .bad_edits

    ; ---- 2. the window ------------------------------------------------------------------------
    call create_window
    call fill_list
    mov  ARG1, [hwin]
    mov  ARG2d, SW_SHOWNORMAL
    CCALL ShowWindow
    mov  ARG1, [hwin]
    CCALL UpdateWindow
    mov  ARG1, [hwin]
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d
    mov  ARG4d, RDW_ALL_NOW
    CCALL RedrawWindow
    call pump_messages
    cmp  qword [painted], 0
    je   .not_painted

    ; ---- 3. customer A over the HTTP client API -----------------------------------------------
    mov  rax, [a_id]
    dec  rax
    imul ARG1, rax, C_SIZE
    add  ARG1, [custs]
    call fill_form
    lea  ARG1, [es_a_invalid]
    call apply_edits
    call read_form
    call validate
    test eax, eax
    jz   .a_invalid_passed
    mov  [a_errors], rax
    lea  ARG1, [es_a_valid]
    call apply_edits
    call read_form
    call validate
    test eax, eax
    jnz  .rejected
    mov  ARG1, [a_id]
    call put_body
    mov  qword [tbuf + B_LEN], 0        ; the path as UTF-16
    lea  ARG1, [tbuf]
    lea  ARG2, [rq_path + 1]
    call buf_lit
    mov  ARG2, [a_id]
    lea  ARG1, [tbuf]
    call buf_int
    mov  ARG2, [tbuf + B_LEN]
    mov  ARG1, [tbuf + B_PTR]
    call to_wide
    lea  ARG1, [w_put]
    mov  ARG2, rax
    lea  ARG3, [putb]
    lea  ARG4, [body]
    call api_request
    mov  [a_status], rax
    mov  ARG3, [view + V_NAME + 8]
    mov  ARG2, [view + V_NAME]
    mov  ARG1, [a_id]
    call set_item_text

    ; ---- 4. customer B over hand-written HTTP/1.1 ---------------------------------------------
    mov  rax, [b_id]
    dec  rax
    SEND [hlist], LB_SETCURSEL, rax, 0
    lea  ARG1, [t_get]
    xor  ARG2d, ARG2d
    mov  ARG3, [b_id]
    lea  ARG4, [body]
    call raw_request
    cmp  eax, 200
    jne  .bad_record
    mov  ARG1, [body + B_PTR]           ; (body stays untouched while brec points into it)
    mov  ARG2, [body + B_LEN]
    call json_parse
    test eax, eax
    js   .bad_record
    mov  ARG1d, eax
    lea  ARG2, [brec]
    call read_record
    test eax, eax
    jz   .bad_record
    lea  ARG1, [brec]
    call fill_form
    lea  ARG1, [es_b_valid]
    call apply_edits
    call read_form
    call validate
    test eax, eax
    jnz  .rejected
    mov  ARG1, [b_id]
    call put_body
    lea  ARG1, [t_put]
    lea  ARG2, [putb]
    mov  ARG3, [b_id]
    lea  ARG4, [list_body]              ; (the list's texts are no longer needed)
    call raw_request
    mov  [b_status], rax
    mov  ARG3, [view + V_NAME + 8]
    mov  ARG2, [view + V_NAME]
    mov  ARG1, [b_id]
    call set_item_text
    call pump_messages

    ; ---- 5. read everything back from the widgets and print it --------------------------------
    call read_form
    OUT_TEXT o_window, [hwin]
    OUT_LIT o_customers
    SEND [hlist], LB_GETCOUNT, 0, 0
    movsxd rax, eax
    OUT_INT rax
    OUT_LIT o_newline
    OUT_LIT o_a_id
    OUT_INT [a_id]
    OUT_LIT o_newline
    OUT_LIT o_a_errors
    xor  r12d, r12d
    lea  rbx, [k_name]
    mov  r13d, 1
    call error_name
    mov  r12d, [a_errors]
    and  r12d, 1
    lea  rbx, [k_email]
    mov  r13d, 2
    call error_name
    mov  r12d, [a_errors]
    and  r12d, 3
    lea  rbx, [k_credit_limit]
    mov  r13d, 4
    call error_name
    OUT_LIT o_newline
    OUT_LIT o_a_status
    OUT_INT [a_status]
    OUT_LIT o_newline
    OUT_LIT o_b_id
    OUT_INT [b_id]
    OUT_LIT o_newline
    OUT_LIT o_b_status
    OUT_INT [b_status]
    OUT_LIT o_newline
    mov  rbx, [a_id]
    dec  rbx
    OUT_ITEM o_list_a, rbx
    mov  rbx, [b_id]
    dec  rbx
    OUT_ITEM o_list_b, rbx
    OUT_TEXT o_form_id, [hid]
    OUT_VIEW o_form_name, V_NAME
    OUT_VIEW o_form_email, V_EMAIL
    OUT_VIEW o_form_phone, V_PHONE
    OUT_VIEW o_form_credit, V_CREDIT
    OUT_LIT o_form_active
    lea  ARG2, [o_false]
    lea  rax, [o_true]
    cmp  qword [view + V_ACTIVE], 0
    cmovne ARG2, rax
    lea  ARG1, [outb]
    call buf_lit
    OUT_LIT o_newline
    OUT_VIEW o_form_notes, V_NOTES
    mov  ecx, 1                         ; stdout
    CCALL __acrt_iob_func
    mov  ARG4, rax
    mov  ARG1, [outb + B_PTR]
    mov  ARG2d, 1
    mov  ARG3, [outb + B_LEN]
    CCALL fwrite
    xor  ARG1d, ARG1d                   ; fflush(NULL): all output out before a hold
    CCALL fflush

    ; ---- 6. close -----------------------------------------------------------------------------
    call hold_for_screenshot            ; BENCH_HOLD_MS, for screenshots only
    mov  ARG1, [hwin]
    CCALL DestroyWindow
    call pump_messages
    mov  ARG1, [hconnect]
    CCALL WinHttpCloseHandle
    mov  ARG1, [hsession]
    CCALL WinHttpCloseHandle
    CCALL WSACleanup
    xor  eax, eax
    FUNC_END

.bad_edits:
    lea  ARG1, [err_edits]
    call die
.net_fail:
    lea  ARG1, [err_net]
    call die
.http_fail:
    lea  ARG1, [err_http]
    call die
.bad_list:
    lea  ARG1, [err_list]
    call die
.bad_record:
    lea  ARG1, [err_record]
    call die
.not_painted:
    lea  ARG1, [err_paint]
    call die
.a_invalid_passed:
    lea  ARG1, [err_a_invalid]
    call die
.rejected:
    lea  ARG1, [err_rejected]
    call die
