; Task: ui-list - fill the standard Win32 list box with every line of a file, select and show
; the middle item, wait for the paint, read the control back and exit.
;
; Approach (GUI tier 3: Win32 user32, ANSI functions, as in ui-window):
;   * Read the file into one malloc'ed buffer and split it into lines in place (each LF, and
;     the CR before it, becomes a NUL), so every line is a C string inside the buffer; an
;     array holds the start of each line.
;   * A top-level window "Bench List" with a 480x640 client area holds a LISTBOX control
;     (no LBS_SORT: file order is kept; LBS_NOINTEGRALHEIGHT so it fills the client area).
;   * Bulk insert the Win32 way: WM_SETREDRAW off, LB_INITSTORAGE with the item count and the
;     total text size, LB_ADDSTRING for every line, WM_SETREDRAW on.
;   * LB_SETCURSEL(N / 2) selects the middle item and scrolls it into view.
;   * ShowWindow + UpdateWindow (WM_PAINT handled when it returns), then the queued messages
;     (the list box's own paint) are dispatched.
;   * Read back from the control: LB_GETCOUNT, LB_GETTEXT of items 0 and N-1, LB_GETCURSEL and
;     the selected item's text.
;   * If BENCH_HOLD_MS is set, the window then stays up that long with its message loop running
;     (a thread timer) before it is destroyed - only for screenshots.
;
; Windows only: Linux's native API, Xlib, has no list control (a hand-drawn one would be a
; custom widget, which the task rules out), and the macOS build is not supported at all.
;
; Assembly notes: the C runtime provides fopen/fread/fclose, malloc/realloc and printf.
; Arguments 5+ of a Win32 call go on the stack above the shadow space, so the locals sit above
; a 64-byte outgoing-argument area.

%include "abi.inc"

%ifnidn __OUTPUT_FORMAT__, win64
    %error "ui-list is implemented for Windows (Win32) only"
%endif

CEXTERN fopen, fread, fclose, malloc, realloc, printf, fputs, perror, exit, fflush, getenv, atoll
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif
CEXTERN GetModuleHandleA, RegisterClassA, AdjustWindowRect, CreateWindowExA, ShowWindow
CEXTERN UpdateWindow, PeekMessageA, TranslateMessage, DispatchMessageA, SendMessageA
CEXTERN DestroyWindow, DefWindowProcA, LoadCursorA, GetMessageA, SetTimer, KillTimer

WM_TIMER equ 0x0113

WS_OVERLAPPEDWINDOW  equ 0x00CF0000
WS_CHILD             equ 0x40000000
WS_VISIBLE           equ 0x10000000
WS_VSCROLL           equ 0x00200000
WS_BORDER            equ 0x00800000
LBS_NOINTEGRALHEIGHT equ 0x0100
CW_USEDEFAULT        equ -0x80000000        ; (int)0x80000000, written so it sign-extends cleanly
SW_SHOW              equ 5
PM_REMOVE            equ 1
COLOR_BTNFACE        equ 15
IDC_ARROW            equ 32512
WM_SETREDRAW         equ 0x000B
LB_ADDSTRING         equ 0x0180
LB_SETCURSEL         equ 0x0186
LB_GETCURSEL         equ 0x0188
LB_GETTEXT           equ 0x0189
LB_GETTEXTLEN        equ 0x018A
LB_GETCOUNT          equ 0x018B
LB_INITSTORAGE       equ 0x01A8

section RODATA
mode_rb:     db "rb", 0
class_name:  db "BenchList", 0
listbox_cls: db "LISTBOX", 0
title:       db "Bench List", 0
fmt_items:   db "items=%lld", 10, 0
fmt_first:   db "first=%s", 10, 0
fmt_last:    db "last=%s", 10, 0
fmt_sel:     db "selected=%s", 10, 0
err_gui:     db "ui-list: could not create the window", 10, 0
err_long:    db "ui-list: list item too long", 10, 0
hold_env:    db "BENCH_HOLD_MS", 0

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

%define ARG5  qword [rsp + 32]          ; stack arguments of the current call
%define ARG6  qword [rsp + 40]
%define ARG7  qword [rsp + 48]
%define ARG8  qword [rsp + 56]
%define ARG9  qword [rsp + 64]
%define ARG10 qword [rsp + 72]
%define ARG11 qword [rsp + 80]
%define ARG12 qword [rsp + 88]
%define OUTARGS 64
%define wc     rsp + LOCALS + OUTARGS + 0     ; WNDCLASSA (72 bytes)
%define rect   rsp + LOCALS + OUTARGS + 80    ; RECT (16)
%define msg    rsp + LOCALS + OUTARGS + 96    ; MSG (48)
%define nlines qword [rsp + LOCALS + OUTARGS + 144]
%define lines  qword [rsp + LOCALS + OUTARGS + 152]   ; array of line pointers
%define text   rsp + LOCALS + OUTARGS + 160   ; text buffer
TEXT_MAX equ 1024

; SEND hwnd, msg, wparam, lparam : eax/rax = SendMessageA(...)
%macro SEND 4
    mov  ARG1, %1
    mov  ARG2d, %2
    mov  ARG3, %3
    mov  ARG4, %4
    CCALL SendMessageA
%endmacro

; PRINT_ITEM fmt, index : printf(fmt, text of list item index). Uses r15 (list box).
%macro PRINT_ITEM 2
    SEND r15, LB_GETTEXTLEN, %2, 0
    lea  ARG1, [err_long]
    cmp  rax, TEXT_MAX
    jae  .die
    mov  ARG1, r15
    mov  ARG2d, LB_GETTEXT
    mov  ARG3, %2
    lea  ARG4, [text]
    CCALL SendMessageA
    lea  ARG1, [%1]
    lea  ARG2, [text]
    xor  eax, eax
    CCALL printf
%endmacro

; Register allocation in main:
;   read phase: rbx path, r12 buffer, r13 bytes read, r14 FILE*, r15 capacity
;   then:       rbx hInstance, later the line cursor; r12 buffer, later lines left / count;
;               r13 end of text, later an item index; r14 main window; r15 list box
main:
    FUNC_BEGIN OUTARGS + TEXT_MAX + 160
    mov  rax, ARG2
    mov  rbx, [rax + 8]

    ; ---- read the file and split it into NUL-terminated lines --------------------------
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
    dec  ARG3                           ; keep one byte for a final NUL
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
    add  r13, r12                       ; r13 = end of text
    mov  byte [r13], 0
    xor  ecx, ecx                       ; pass 1: count lines (LFs, plus an unterminated last)
    mov  rsi, r12
.count:
    cmp  rsi, r13
    jae  .counted
    cmp  byte [rsi], 10
    jne  .count_next
    inc  rcx
.count_next:
    inc  rsi
    jmp  .count
.counted:
    cmp  r13, r12
    je   .no_tail
    cmp  byte [r13 - 1], 10
    je   .no_tail
    inc  rcx
.no_tail:
    mov  nlines, rcx
    lea  ARG1, [rcx * 8 + 8]
    CCALL malloc
    mov  lines, rax
    mov  rdi, rax                       ; pass 2: record each line's start; LF (and a CR
    mov  rsi, r12                       ; before it) becomes NUL
    mov  [rdi], rsi
.split:
    cmp  rsi, r13
    jae  .split_done
    cmp  byte [rsi], 10
    jne  .split_next
    mov  byte [rsi], 0
    cmp  rsi, r12
    je   .no_cr
    cmp  byte [rsi - 1], 13
    jne  .no_cr
    mov  byte [rsi - 1], 0
.no_cr:
    add  rdi, 8
    lea  rax, [rsi + 1]
    mov  [rdi], rax
.split_next:
    inc  rsi
    jmp  .split
.split_done:

    ; ---- window class (DefWindowProcA is the whole window procedure) and the window ----
    xor  ARG1d, ARG1d
    CCALL GetModuleHandleA
    mov  rbx, rax
    lea  rdi, [wc]
    xor  eax, eax
    mov  ecx, 72
    rep  stosb
    lea  rax, [DefWindowProcA]
    mov  [wc + 8], rax                  ; lpfnWndProc
    mov  [wc + 24], rbx                 ; hInstance
    xor  ARG1d, ARG1d
    mov  ARG2d, IDC_ARROW
    CCALL LoadCursorA
    mov  [wc + 40], rax                 ; hCursor
    mov  qword [wc + 48], COLOR_BTNFACE + 1
    lea  rax, [class_name]
    mov  [wc + 64], rax                 ; lpszClassName
    lea  ARG1, [wc]
    CCALL RegisterClassA
    test eax, eax
    jz   .failed

    mov  qword [rect], 0                ; outer size for a 480x640 client area
    mov  dword [rect + 8], 480
    mov  dword [rect + 12], 640
    lea  ARG1, [rect]
    mov  ARG2d, WS_OVERLAPPEDWINDOW
    xor  ARG3d, ARG3d
    CCALL AdjustWindowRect

    xor  ARG1d, ARG1d
    lea  ARG2, [class_name]
    lea  ARG3, [title]
    mov  ARG4d, WS_OVERLAPPEDWINDOW
    mov  ARG5, CW_USEDEFAULT
    mov  ARG6, CW_USEDEFAULT
    mov  eax, [rect + 8]
    sub  eax, [rect]
    mov  ARG7, rax
    mov  eax, [rect + 12]
    sub  eax, [rect + 4]
    mov  ARG8, rax
    mov  ARG9, 0
    mov  ARG10, 0
    mov  ARG11, rbx
    mov  ARG12, 0
    CCALL CreateWindowExA
    test rax, rax
    jz   .failed
    mov  r14, rax

    xor  ARG1d, ARG1d                   ; the list box fills the client area
    lea  ARG2, [listbox_cls]
    xor  ARG3d, ARG3d
    mov  ARG4d, WS_CHILD | WS_VISIBLE | WS_VSCROLL | WS_BORDER | LBS_NOINTEGRALHEIGHT
    mov  ARG5, 0
    mov  ARG6, 0
    mov  ARG7, 480
    mov  ARG8, 640
    mov  ARG9, r14
    mov  ARG10, 1
    mov  ARG11, rbx
    mov  ARG12, 0
    CCALL CreateWindowExA
    test rax, rax
    jz   .failed
    mov  r15, rax

    ; ---- bulk insert ---------------------------------------------------------------------
    SEND r15, WM_SETREDRAW, 0, 0
    mov  rax, r13
    sub  rax, r12
    SEND r15, LB_INITSTORAGE, nlines, rax
    mov  rbx, lines                     ; rbx = line pointer cursor (hInstance is done)
    mov  r12, nlines
.add:
    test r12, r12
    jz   .added
    SEND r15, LB_ADDSTRING, 0, [rbx]
    add  rbx, 8
    dec  r12
    jmp  .add
.added:
    SEND r15, WM_SETREDRAW, 1, 0
    mov  rax, nlines
    shr  rax, 1
    SEND r15, LB_SETCURSEL, rax, 0      ; selects and scrolls into view

    ; ---- show and wait for the paint -------------------------------------------------------
    mov  ARG1, r14
    mov  ARG2d, SW_SHOW
    CCALL ShowWindow
    mov  ARG1, r14
    CCALL UpdateWindow
.pump:
    lea  ARG1, [msg]
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d
    xor  ARG4d, ARG4d
    mov  ARG5, PM_REMOVE
    CCALL PeekMessageA
    test eax, eax
    jz   .painted
    lea  ARG1, [msg]
    CCALL TranslateMessage
    lea  ARG1, [msg]
    CCALL DispatchMessageA
    jmp  .pump

    ; ---- read back from the control ----------------------------------------------------------
.painted:
    SEND r15, LB_GETCOUNT, 0, 0
    movsxd r12, eax
    PRINT_INT fmt_items, r12
    PRINT_ITEM fmt_first, 0
    lea  r13, [r12 - 1]
    PRINT_ITEM fmt_last, r13
    SEND r15, LB_GETCURSEL, 0, 0
    movsxd r13, eax
    PRINT_ITEM fmt_sel, r13
    xor  ARG1d, ARG1d                   ; fflush(NULL): all output out before a hold
    CCALL fflush
    call hold_for_screenshot            ; BENCH_HOLD_MS, for screenshots only

    mov  ARG1, r14
    CCALL DestroyWindow
    xor  eax, eax
    FUNC_END

.failed:
    lea  ARG1, [err_gui]
.die:
    call die
.open_failed:
    mov  ARG1, rbx
    CCALL perror
    mov  eax, 1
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
    CCALL GetMessageA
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
    CCALL DispatchMessageA
    jmp  .wait
.held:
    xor  ARG1d, ARG1d
    mov  ARG2, rbx
    CCALL KillTimer
.done:
    FUNC_END
