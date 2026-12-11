; Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
; paint, read the three texts back from the window system and exit.
;
; Approach (GUI tier 3: the operating system's own windowing API, called directly; assembly has
; no GUI library of its own):
;   Windows - Win32 user32, ANSI ("A") functions. A window class whose window procedure is
;     DefWindowProcA itself (nothing custom to handle), a top-level window with a 480x320
;     client area (AdjustWindowRect), and two standard child controls: a STATIC label and a
;     BUTTON. ShowWindow + UpdateWindow (WM_PAINT handled when it returns), then the queued
;     messages (the children's paints) are dispatched. GetWindowTextA reads each text back
;     from its window. DestroyWindow destroys the window and its children.
;   Linux - Xlib. Xlib has no widgets, so the label and the button are child windows whose text
;     is stored on the X server as their WM_NAME (XStoreName) and drawn on Expose from there
;     (the button has a border). The program waits until the top-level window and both children
;     have received their first Expose event, then reads all three names back with XFetchName.
;     libX11 is loaded at run time with dlopen/dlsym (in glibc's libc since 2.34), so the link
;     command is the same as for every other task and needs no X11 development files.
; If BENCH_HOLD_MS is set, the window then stays up that long with its event loop running (a
; thread timer on Windows; poll() on the X connection on Linux, redrawing on Expose) before it
; is closed - only for screenshots.
;
; Assembly notes: Win32 calls with more than four arguments put arguments 5+ on the stack
; above the 32-byte shadow space ([rsp + 32], [rsp + 40], ...), so this file keeps its locals
; above a 64-byte outgoing-argument area. System V passes six arguments in registers and the
; rest at [rsp], [rsp + 8], ... - the shadow space FUNC_BEGIN reserves holds those.

%include "abi.inc"

CEXTERN printf, fputs, exit, fflush, getenv, atoll
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif

section RODATA
title:       db "Bench", 0
label_text:  db "Hello, World!", 0
button_text: db "Quit", 0
fmt_window:  db "window=%s", 10, 0
fmt_label:   db "label=%s", 10, 0
fmt_button:  db "button=%s", 10, 0
err_gui:     db "ui-window: could not create the window", 10, 0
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

%ifidn __OUTPUT_FORMAT__, win64 ; ============================ Windows: Win32 =================

CEXTERN GetModuleHandleA, RegisterClassA, AdjustWindowRect, CreateWindowExA, ShowWindow
CEXTERN UpdateWindow, PeekMessageA, TranslateMessage, DispatchMessageA, GetWindowTextA
CEXTERN DestroyWindow, DefWindowProcA, LoadCursorA, GetMessageA, SetTimer, KillTimer

WS_OVERLAPPEDWINDOW equ 0x00CF0000
WS_CHILD            equ 0x40000000
WS_VISIBLE          equ 0x10000000
BS_PUSHBUTTON       equ 0
CW_USEDEFAULT       equ -0x80000000        ; (int)0x80000000, written so it sign-extends cleanly
SW_SHOW             equ 5
PM_REMOVE           equ 1
COLOR_BTNFACE       equ 15
IDC_ARROW           equ 32512
WM_TIMER            equ 0x0113

section RODATA
class_name:  db "BenchWindow", 0
static_cls:  db "STATIC", 0
button_cls:  db "BUTTON", 0

section .text

%define ARG5  qword [rsp + 32]          ; stack arguments of the current call
%define ARG6  qword [rsp + 40]
%define ARG7  qword [rsp + 48]
%define ARG8  qword [rsp + 56]
%define ARG9  qword [rsp + 64]
%define ARG10 qword [rsp + 72]
%define ARG11 qword [rsp + 80]
%define ARG12 qword [rsp + 88]
%define OUTARGS 64                      ; room for arguments 5..12
%define wc     rsp + LOCALS + OUTARGS + 0     ; WNDCLASSA (72 bytes)
%define rect   rsp + LOCALS + OUTARGS + 80    ; RECT (16)
%define msg    rsp + LOCALS + OUTARGS + 96    ; MSG (48)
%define text   rsp + LOCALS + OUTARGS + 144   ; text buffer (256)

; Register allocation: rbx hInstance, r12 main window, r13 label, r14 button.
main:
    FUNC_BEGIN OUTARGS + 400
    xor  ARG1d, ARG1d
    CCALL GetModuleHandleA
    mov  rbx, rax

    ; window class: DefWindowProcA is the whole window procedure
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
    mov  qword [wc + 48], COLOR_BTNFACE + 1   ; hbrBackground: a system colour index + 1
    lea  rax, [class_name]
    mov  [wc + 64], rax                 ; lpszClassName
    lea  ARG1, [wc]
    CCALL RegisterClassA
    test eax, eax
    jz   .failed

    ; outer size for a 480x320 client area
    mov  qword [rect], 0
    mov  dword [rect + 8], 480
    mov  dword [rect + 12], 320
    lea  ARG1, [rect]
    mov  ARG2d, WS_OVERLAPPEDWINDOW
    xor  ARG3d, ARG3d
    CCALL AdjustWindowRect

    xor  ARG1d, ARG1d                   ; CreateWindowExA(0, class, "Bench", style,
    lea  ARG2, [class_name]             ;   x, y, width, height, parent, menu, hInstance, 0)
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
    mov  r12, rax

    xor  ARG1d, ARG1d                   ; the label: a STATIC control
    lea  ARG2, [static_cls]
    lea  ARG3, [label_text]
    mov  ARG4d, WS_CHILD | WS_VISIBLE
    mov  ARG5, 40
    mov  ARG6, 60
    mov  ARG7, 400
    mov  ARG8, 24
    mov  ARG9, r12
    mov  ARG10, 1                       ; control id
    mov  ARG11, rbx
    mov  ARG12, 0
    CCALL CreateWindowExA
    test rax, rax
    jz   .failed
    mov  r13, rax

    xor  ARG1d, ARG1d                   ; the button: a BUTTON control
    lea  ARG2, [button_cls]
    lea  ARG3, [button_text]
    mov  ARG4d, WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON
    mov  ARG5, 190
    mov  ARG6, 140
    mov  ARG7, 100
    mov  ARG8, 32
    mov  ARG9, r12
    mov  ARG10, 2
    mov  ARG11, rbx
    mov  ARG12, 0
    CCALL CreateWindowExA
    test rax, rax
    jz   .failed
    mov  r14, rax

    ; show it; UpdateWindow returns after WM_PAINT has been handled
    mov  ARG1, r12
    mov  ARG2d, SW_SHOW
    CCALL ShowWindow
    mov  ARG1, r12
    CCALL UpdateWindow
.pump:                                  ; dispatch what is queued (the controls' paints)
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

.painted:                               ; read every text back from its window
    %macro PRINT_TEXT 2                 ; window, format
        mov  ARG1, %1
        lea  ARG2, [text]
        mov  ARG3d, 256
        CCALL GetWindowTextA
        lea  ARG1, [%2]
        lea  ARG2, [text]
        xor  eax, eax
        CCALL printf
    %endmacro
    PRINT_TEXT r12, fmt_window
    PRINT_TEXT r13, fmt_label
    PRINT_TEXT r14, fmt_button
    xor  ARG1d, ARG1d                   ; fflush(NULL): all output out before a hold
    CCALL fflush
    call hold_for_screenshot            ; BENCH_HOLD_MS, for screenshots only

    mov  ARG1, r12                      ; destroys the children too
    CCALL DestroyWindow
    xor  eax, eax
    FUNC_END

.failed:
    lea  ARG1, [err_gui]
    call die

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

%else ; ======================================================= Linux: Xlib via dlopen ======

CEXTERN dlopen, dlsym, strlen, poll, clock_gettime

RTLD_NOW      equ 2
EXPOSE        equ 12
EXPOSURE_MASK equ 1 << 15
EV_TYPE       equ 0                     ; XEvent / XExposeEvent fields
EV_WINDOW     equ 32
EV_COUNT      equ 56
CLOCK_MONOTONIC equ 1
POLLIN        equ 1

section RODATA
libx11:      db "libX11.so.6", 0
err_lib:     db "ui-window: cannot load libX11.so.6", 10, 0
err_display: db "ui-window: cannot open the X display", 10, 0
; Names of the Xlib functions used, in the order of the pointer table below.
x_names:     db "XOpenDisplay", 0, "XDefaultScreen", 0, "XRootWindow", 0, "XBlackPixel", 0
             db "XWhitePixel", 0, "XCreateSimpleWindow", 0, "XStoreName", 0, "XSelectInput", 0
             db "XMapSubwindows", 0, "XMapWindow", 0, "XNextEvent", 0, "XFetchName", 0
             db "XFree", 0, "XDefaultGC", 0, "XDrawString", 0, "XDestroyWindow", 0
             db "XCloseDisplay", 0, "XPending", 0, "XConnectionNumber", 0, 0

section .bss
alignb 8
x_fn:        resq 19                    ; function pointers, filled by dlsym
%define XOpenDisplay        [x_fn + 0 * 8]
%define XDefaultScreen      [x_fn + 1 * 8]
%define XRootWindow         [x_fn + 2 * 8]
%define XBlackPixel         [x_fn + 3 * 8]
%define XWhitePixel         [x_fn + 4 * 8]
%define XCreateSimpleWindow [x_fn + 5 * 8]
%define XStoreName          [x_fn + 6 * 8]
%define XSelectInput        [x_fn + 7 * 8]
%define XMapSubwindows      [x_fn + 8 * 8]
%define XMapWindow          [x_fn + 9 * 8]
%define XNextEvent          [x_fn + 10 * 8]
%define XFetchName          [x_fn + 11 * 8]
%define XFree               [x_fn + 12 * 8]
%define XDefaultGC          [x_fn + 13 * 8]
%define XDrawString         [x_fn + 14 * 8]
%define XDestroyWindow      [x_fn + 15 * 8]
%define XCloseDisplay       [x_fn + 16 * 8]
%define XPending            [x_fn + 17 * 8]
%define XConnectionNumber   [x_fn + 18 * 8]
display:     resq 1
screen:      resq 1
black:       resq 1
white:       resq 1
win_main:    resq 1
win_label:   resq 1
win_button:  resq 1

section .text

%define event  rsp + LOCALS + 0         ; XEvent (192 bytes)
%define name_p rsp + LOCALS + 192       ; char* from XFetchName
%define hold_fd rsp + LOCALS + 200      ; struct pollfd for the hold; +208: milliseconds left

; Register allocation: rbx library handle / scratch, r12 name cursor, r13 table cursor,
; r14 windows still waiting for their first Expose (bit 0 main, 1 label, 2 button), r15 the
; BENCH_HOLD_MS deadline (0 while not holding).
main:
    FUNC_BEGIN 224
    xor  r15d, r15d
    lea  ARG1, [libx11]
    mov  ARG2d, RTLD_NOW
    CCALL dlopen
    lea  ARG1, [err_lib]
    test rax, rax
    jz   .die
    mov  rbx, rax
    lea  r12, [x_names]                 ; resolve every name into x_fn[]
    lea  r13, [x_fn]
.resolve:
    cmp  byte [r12], 0
    je   .resolved
    mov  ARG1, rbx
    mov  ARG2, r12
    CCALL dlsym
    lea  ARG1, [err_lib]
    test rax, rax
    jz   .die
    mov  [r13], rax
    add  r13, 8
.skip_name:
    inc  r12
    cmp  byte [r12 - 1], 0
    jne  .skip_name
    jmp  .resolve
.resolved:

    xor  ARG1d, ARG1d                   ; XOpenDisplay(NULL): $DISPLAY
    call XOpenDisplay
    lea  ARG1, [err_display]
    test rax, rax
    jz   .die
    mov  [display], rax
    mov  ARG1, rax
    call XDefaultScreen
    mov  [screen], rax
    mov  ARG1, [display]
    mov  ARG2, [screen]
    call XBlackPixel
    mov  [black], rax
    mov  ARG1, [display]
    mov  ARG2, [screen]
    call XWhitePixel
    mov  [white], rax

    ; top-level window 480x320, then the label and the button inside it
    mov  ARG1, [display]
    mov  ARG2, [screen]
    call XRootWindow
    mov  ARG2, rax                      ; parent
    xor  ARG3d, ARG3d                   ; x, y, width, height
    xor  ARG4d, ARG4d
    mov  r8d, 480
    mov  r9d, 320
    xor  ebx, ebx                       ; border width 0
    call create_window
    mov  [win_main], rax
    lea  ARG2, [title]
    call store_name

    mov  ARG2, [win_main]
    mov  ARG3d, 40
    mov  ARG4d, 60
    mov  r8d, 400
    mov  r9d, 24
    xor  ebx, ebx
    call create_window
    mov  [win_label], rax
    lea  ARG2, [label_text]
    call store_name

    mov  ARG2, [win_main]
    mov  ARG3d, 190
    mov  ARG4d, 140
    mov  r8d, 100
    mov  r9d, 32
    mov  ebx, 1                         ; the button gets a 1-pixel border
    call create_window
    mov  [win_button], rax
    lea  ARG2, [button_text]
    call store_name

    mov  ARG1, [display]
    mov  ARG2, [win_main]
    call XMapSubwindows
    mov  ARG1, [display]
    mov  ARG2, [win_main]
    call XMapWindow

    ; wait for the first Expose of all three windows, drawing the children's texts
    mov  r14d, 7
.next_event:
    mov  ARG1, [display]
    lea  ARG2, [event]
    call XNextEvent
    cmp  dword [event + EV_TYPE], EXPOSE
    jne  .next_event
    cmp  dword [event + EV_COUNT], 0    ; act on the last Expose of a series
    jne  .next_event
    mov  rax, [event + EV_WINDOW]
    cmp  rax, [win_main]
    jne  .child
    and  r14d, ~1
    jmp  .seen
.child:
    mov  ecx, ~2
    cmp  rax, [win_label]
    je   .draw
    mov  ecx, ~4
    cmp  rax, [win_button]
    jne  .next_event
.draw:
    and  r14d, ecx
    mov  rbx, rax                       ; draw the window's own name, fetched from the server
    mov  ARG1, [display]
    mov  ARG2, rbx
    lea  ARG3, [name_p]
    call XFetchName
    mov  ARG1, [name_p]
    CCALL strlen
    mov  r12, rax
    mov  ARG1, [display]
    mov  ARG2d, [screen]
    call XDefaultGC
    mov  ARG3, rax                      ; XDrawString(display, window, gc, x, y, text, len)
    mov  ARG1, [display]
    mov  ARG2, rbx
    mov  ARG4d, 6
    mov  r8d, 18
    mov  r9, [name_p]
    mov  [rsp], r12                     ; 7th argument on the stack (in the shadow area)
    call XDrawString
    mov  ARG1, [name_p]
    call XFree
.seen:
    test r15, r15                       ; redrawn during the hold
    jnz  .hold_events
    test r14d, r14d
    jnz  .next_event

    ; read the three names back from the server
    mov  rbx, [win_main]
    lea  r12, [fmt_window]
    call print_name
    mov  rbx, [win_label]
    lea  r12, [fmt_label]
    call print_name
    mov  rbx, [win_button]
    lea  r12, [fmt_button]
    call print_name

    ; BENCH_HOLD_MS (screenshots only): keep the window up, redrawing on Expose, by polling the
    ; X connection until the deadline. Unset or empty: no hold.
    xor  ARG1d, ARG1d                   ; fflush(NULL): all output out before a hold
    CCALL fflush
    lea  ARG1, [hold_env]
    CCALL getenv
    test rax, rax
    jz   .close
    cmp  byte [rax], 0
    je   .close
    mov  ARG1, rax
    CCALL atoll
    test rax, rax
    jle  .close
    mov  r15, rax
    call now_ms
    add  r15, rax                       ; deadline
.hold_events:
    mov  ARG1, [display]
    call XPending
    test eax, eax
    jz   .hold_wait
    mov  ARG1, [display]
    lea  ARG2, [event]
    call XNextEvent
    cmp  dword [event + EV_TYPE], EXPOSE
    jne  .hold_events
    cmp  dword [event + EV_COUNT], 0
    jne  .hold_events
    mov  rax, [event + EV_WINDOW]
    mov  ecx, -1                        ; (r14 is already 0)
    cmp  rax, [win_label]
    je   .draw
    cmp  rax, [win_button]
    je   .draw
    jmp  .hold_events
.hold_wait:
    call now_ms
    mov  rdx, r15
    sub  rdx, rax                       ; milliseconds left
    jle  .close
    mov  ARG1, [display]
    mov  [rsp + LOCALS + 208], rdx  ; (kept across the call below)
    call XConnectionNumber
    mov  [hold_fd], eax                 ; struct pollfd { fd, POLLIN, 0 }
    mov  dword [hold_fd + 4], POLLIN
    lea  ARG1, [hold_fd]
    mov  ARG2d, 1
    mov  ARG3, [rsp + LOCALS + 208]
    CCALL poll
    jmp  .hold_events

.close:
    mov  ARG1, [display]
    mov  ARG2, [win_main]
    call XDestroyWindow
    mov  ARG1, [display]
    call XCloseDisplay
    xor  eax, eax
    FUNC_END

.die:
    call die

; (local) create_window: XCreateSimpleWindow(display, ARG2 parent, ARG3 x, ARG4 y, r8 width,
; r9 height, rbx border width, black border, white background) with Expose events selected.
; Called from main's body; arguments 7-9 go to the stack.
create_window:
    sub  rsp, 40                        ; 3 stack arguments + padding: aligned again
    mov  ARG1, [display]
    mov  [rsp], rbx
    mov  rax, [black]
    mov  [rsp + 8], rax
    mov  rax, [white]
    mov  [rsp + 16], rax
    call XCreateSimpleWindow
    mov  [rsp + 24], rax
    mov  ARG1, [display]
    mov  ARG2, rax
    mov  ARG3d, EXPOSURE_MASK
    call XSelectInput
    mov  rax, [rsp + 24]
    add  rsp, 40
    ret

; (local) store_name: XStoreName(display, rax window, ARG2 text).
store_name:
    sub  rsp, 8
    mov  ARG1, [display]
    mov  ARG3, ARG2
    mov  ARG2, rax
    call XStoreName
    add  rsp, 8
    ret

; (local) now_ms: rax = CLOCK_MONOTONIC in milliseconds.
now_ms:
    sub  rsp, 24
    mov  edi, CLOCK_MONOTONIC
    mov  rsi, rsp
    CCALL clock_gettime
    imul rax, [rsp], 1000
    mov  rcx, [rsp + 8]
    imul rcx, rcx, 1125899907           ; ns / 1000000 = (ns * 1125899907) >> 50
    shr  rcx, 50
    add  rax, rcx
    add  rsp, 24
    ret

; (local) print_name: printf(r12 format, XFetchName(display, rbx window)); XFree it.
print_name:
    sub  rsp, 24
    mov  ARG1, [display]
    mov  ARG2, rbx
    lea  ARG3, [rsp + 8]
    call XFetchName
    mov  ARG1, r12
    mov  ARG2, [rsp + 8]
    xor  eax, eax
    CCALL printf
    mov  ARG1, [rsp + 8]
    call XFree
    add  rsp, 24
    ret

%endif
