; Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window,
; one pixel read back from the window's image object, the result saved as PPM.
;
; Image maths (integer only, each step over the whole image):
;   * brightness and contrast together through a 256-entry table built from the spec's formulas
;     (contrast applied to the brightened value), applied in place to every channel byte;
;   * the blur as two separable passes over the interleaved RGB bytes: a horizontal [1 4 6 4 1]
;     sum into a dword buffer (at most 4080), then the vertical sum (at most 65280) rounded once
;     with (s + 128) >> 8; edge coordinates are clamped with cmov;
;   * the crop rectangle is copied out row by row.
;
; Display (GUI tier 3, the operating system's own API, as in ui-window):
;   Windows - Win32: the cropped image is copied into a 32-bit top-down DIB section
;     (CreateDIBSection, gdi32) shown by a STATIC control with SS_BITMAP (STM_SETIMAGE) that fills
;     the client area of a window sized to the image. ShowWindow + UpdateWindow, then the queued
;     paints are dispatched; the centre pixel is read back from the DIB section's bits.
;   Linux - Xlib, loaded with dlopen/dlsym as in ui-window: an XImage in the default visual's
;     32-bit TrueColor format (red 0xFF0000, green 0xFF00, blue 0xFF; other visuals are refused),
;     drawn with XPutImage on Expose; after the first Expose the pixel is read back with
;     XGetPixel from that XImage.
; If BENCH_HOLD_MS is set, the window then stays up that long with its event loop running (a
; thread timer on Windows, poll() on the X connection on Linux) - only for screenshots.

%include "abi.inc"

CEXTERN fopen, fread, fwrite, fprintf, fclose, malloc, realloc, printf, fflush, atoll, getenv
CEXTERN fputs, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif

section RODATA
mode_rb:    db "rb", 0
mode_wb:    db "wb", 0
title:      db "Photo", 0
hold_env:   db "BENCH_HOLD_MS", 0
fmt_ppm:    db "P6", 10, "%d %d", 10, "255", 10, 0
fmt_window: db "window=%s", 10, 0
fmt_size:   db "width=%lld", 10, "height=%lld", 10, 0
fmt_sums:   db "sum_r=%lld", 10, "sum_g=%lld", 10, "sum_b=%lld", 10, 0
fmt_center: db "center=%lld,%lld:", 0
fmt_rgb:    db "%lld,%lld,%lld", 10, 0
err_usage:  db "usage: photo-edit input.ppm output.ppm x y w h", 10, 0
err_open:   db "photo-edit: cannot open a file", 10, 0
err_ppm:    db "photo-edit: not a binary PPM", 10, 0
err_mem:    db "photo-edit: out of memory", 10, 0
err_gui:    db "photo-edit: could not create the window", 10, 0

section .bss
alignb 8
argv_p:     resq 1
file_buf:   resq 1
pixels:     resq 1                      ; RGB bytes inside file_buf
img_w:      resq 1
img_h:      resq 1
row3:       resq 1                      ; img_w * 3
hsum:       resq 1                      ; dword per channel value
blurred:    resq 1
crop:       resq 1
crop_x:     resq 1
crop_y:     resq 1
crop_w:     resq 1
crop_h:     resq 1
center_r:   resq 1
center_g:   resq 1
center_b:   resq 1
hold_ms:    resq 1
lut:        resb 256
title_buf:  resb 256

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

; xmalloc(ARG1 = bytes) -> rax; dies when out of memory.
xmalloc:
    FUNC_BEGIN 0
    CCALL malloc
    test rax, rax
    jz   .fail
    FUNC_END
.fail:
    lea  ARG1, [err_mem]
    call die

; read_whole(ARG1 = path) -> rax = buffer, rdx = length (fread loop, doubling with realloc).
; Register allocation: rbx FILE*, r12 buffer, r13 length, r14 capacity.
read_whole:
    FUNC_BEGIN 0
    lea  ARG2, [mode_rb]
    CCALL fopen
    test rax, rax
    jz   .fail
    mov  rbx, rax
    mov  r14d, 1 << 20
    mov  ARG1, r14
    call xmalloc
    mov  r12, rax
    xor  r13d, r13d
.read:
    lea  ARG1, [r12 + r13]
    mov  ARG2d, 1
    mov  ARG3, r14
    sub  ARG3, r13
    mov  ARG4, rbx
    CCALL fread
    test rax, rax
    jz   .done
    add  r13, rax
    cmp  r13, r14
    jb   .read
    add  r14, r14
    mov  ARG1, r12
    mov  ARG2, r14
    CCALL realloc
    test rax, rax
    jz   .nomem
    mov  r12, rax
    jmp  .read
.done:
    mov  ARG1, rbx
    CCALL fclose
    mov  rax, r12
    mov  rdx, r13
    FUNC_END
.fail:
    lea  ARG1, [err_open]
    call die
.nomem:
    lea  ARG1, [err_mem]
    call die

; parse_uint - internal: skip ASCII whitespace, then read an unsigned decimal.
; In: rsi = cursor. Out: rax = value, rsi = the first byte after the digits. Clobbers rcx.
parse_uint:
.skip:
    movzx ecx, byte [rsi]
    cmp  ecx, ' '
    je   .space
    sub  ecx, 9                         ; \t \n \v \f \r
    cmp  ecx, 4
    ja   .digits
.space:
    inc  rsi
    jmp  .skip
.digits:
    xor  eax, eax
.digit:
    movzx ecx, byte [rsi]
    sub  ecx, '0'
    cmp  ecx, 9
    ja   .end
    imul rax, rax, 10
    add  rax, rcx
    inc  rsi
    jmp  .digit
.end:
    ret

; adjust: brightness +20 then contrast x1.2 around 128, through a table, on every channel byte.
; Register allocation: ecx value, rsi/rdi cursors.
adjust:
    xor  ecx, ecx
    lea  rdi, [lut]
.entry:                                 ; v = min(255, v + 20); t = 6v - 128;
    lea  eax, [rcx + 20]                ; v = t <= 0 ? 0 : min(255, t / 5)
    mov  edx, 255
    cmp  eax, edx
    cmova eax, edx
    imul eax, eax, 6
    sub  eax, 128
    jg   .positive
    xor  eax, eax
    jmp  .store
.positive:
    xor  edx, edx
    mov  r8d, 5
    div  r8d
    mov  edx, 255
    cmp  eax, edx
    cmova eax, edx
.store:
    mov  [rdi + rcx], al
    inc  ecx
    cmp  ecx, 256
    jb   .entry
    mov  rsi, [pixels]
    mov  rcx, [row3]
    imul rcx, [img_h]
.apply:
    movzx eax, byte [rsi]
    mov  al, [rdi + rax]
    mov  [rsi], al
    inc  rsi
    dec  rcx
    jnz  .apply
    ret

; blur: 5x5 Gaussian ([1 4 6 4 1] outer product, sum 256) of pixels into blurred, edges clamped.
; Horizontal pass - Register allocation: r15 y, rcx x, r8 source row, r9 hsum row, r10 0,
;   r11 w - 1, rax/rbx/rdi/rdx/rsi the byte offsets of x-2, x-1, x, x+1, x+2, r12d/r13d sums.
; Vertical pass - r15 y, rcx index in the row, r8-r12 hsum rows y-2 .. y+2, r14 row length,
;   rdi output cursor.
blur:
    FUNC_BEGIN 0
    mov  r8, [pixels]
    mov  r9, [hsum]
    xor  r15d, r15d
.h_row:
    cmp  r15, [img_h]
    jae  .vertical
    xor  ecx, ecx
    xor  r10d, r10d
    mov  r11, [img_w]
    dec  r11
.h_px:
    lea  rax, [rcx - 2]
    test rax, rax
    cmovs rax, r10
    lea  rbx, [rcx - 1]
    test rbx, rbx
    cmovs rbx, r10
    lea  rdx, [rcx + 1]
    cmp  rdx, r11
    cmova rdx, r11
    lea  rsi, [rcx + 2]
    cmp  rsi, r11
    cmova rsi, r11
    lea  rax, [rax + rax * 2]
    lea  rbx, [rbx + rbx * 2]
    lea  rdx, [rdx + rdx * 2]
    lea  rsi, [rsi + rsi * 2]
    lea  rdi, [rcx + rcx * 2]
%assign c 0
%rep 3
    movzx r12d, byte [r8 + rax + c]
    movzx r13d, byte [r8 + rbx + c]
    lea  r12d, [r12 + r13 * 4]
    movzx r13d, byte [r8 + rdi + c]
    imul r13d, r13d, 6
    add  r12d, r13d
    movzx r13d, byte [r8 + rdx + c]
    lea  r12d, [r12 + r13 * 4]
    movzx r13d, byte [r8 + rsi + c]
    add  r12d, r13d
    mov  [r9 + rdi * 4 + c * 4], r12d
%assign c c + 1
%endrep
    inc  rcx
    cmp  rcx, [img_w]
    jb   .h_px
    add  r8, [row3]
    mov  rax, [row3]
    lea  r9, [r9 + rax * 4]
    inc  r15
    jmp  .h_row

.vertical:
%macro ROW_PTR 2                         ; %1 = hsum row of clamp(y + %2)
    lea  rax, [r15 + (%2)]
    xor  edx, edx
    test rax, rax
    cmovs rax, rdx
    mov  rdx, [img_h]
    dec  rdx
    cmp  rax, rdx
    cmovg rax, rdx
    imul rax, r14
    shl  rax, 2
    add  rax, [hsum]
    mov  %1, rax
%endmacro
    mov  r14, [row3]
    mov  rdi, [blurred]
    xor  r15d, r15d
.v_row:
    cmp  r15, [img_h]
    jae  .done
    ROW_PTR r8, -2
    ROW_PTR r9, -1
    ROW_PTR r10, 0
    ROW_PTR r11, 1
    ROW_PTR r12, 2
    xor  ecx, ecx
.v_px:
    mov  eax, [r8 + rcx * 4]
    mov  edx, [r9 + rcx * 4]
    lea  eax, [rax + rdx * 4]
    mov  edx, [r10 + rcx * 4]
    imul edx, edx, 6
    add  eax, edx
    mov  edx, [r11 + rcx * 4]
    lea  eax, [rax + rdx * 4]
    add  eax, [r12 + rcx * 4]
    add  eax, 128
    shr  eax, 8
    mov  [rdi], al
    inc  rdi
    inc  rcx
    cmp  rcx, r14
    jb   .v_px
    inc  r15
    jmp  .v_row
.done:
    FUNC_END

; to_bgrx - internal: rdi = destination; the cropped image as 32-bit pixels, bytes B, G, R, 0
; (a little-endian 0x00RRGGBB). Clobbers rax, rcx, rsi, rdi.
to_bgrx:
    mov  rsi, [crop]
    mov  rcx, [crop_w]
    imul rcx, [crop_h]
.pixel:
    mov  al, [rsi + 2]
    mov  [rdi], al
    mov  al, [rsi + 1]
    mov  [rdi + 1], al
    mov  al, [rsi]
    mov  [rdi + 2], al
    mov  byte [rdi + 3], 0
    add  rsi, 3
    add  rdi, 4
    dec  rcx
    jnz  .pixel
    ret

; ---- main -------------------------------------------------------------------------------------

; Register allocation: rbx argv / scratch, r12-r15 sums and cursors as noted per block.
main:
    FUNC_BEGIN 16
    cmp  ARG1d, 7
    jge  .args_ok
    lea  ARG1, [err_usage]
    call die
.args_ok:
    mov  [argv_p], ARG2
    mov  rbx, ARG2
    mov  ARG1, [rbx + 24]
    CCALL atoll
    mov  [crop_x], rax
    mov  ARG1, [rbx + 32]
    CCALL atoll
    mov  [crop_y], rax
    mov  ARG1, [rbx + 40]
    CCALL atoll
    mov  [crop_w], rax
    mov  ARG1, [rbx + 48]
    CCALL atoll
    mov  [crop_h], rax
    lea  ARG1, [hold_env]               ; BENCH_HOLD_MS (screenshots only)
    CCALL getenv
    test rax, rax
    jz   .no_hold
    cmp  byte [rax], 0
    je   .no_hold
    mov  ARG1, rax
    CCALL atoll
    mov  [hold_ms], rax
.no_hold:

    mov  ARG1, [rbx + 8]                ; read and parse "P6 <w> <h> <maxval>" + one byte
    call read_whole
    mov  [file_buf], rax
    mov  r12, rax
    lea  r13, [rax + rdx]               ; end
    cmp  rdx, 2
    jb   .bad_ppm
    cmp  word [r12], 'P6'
    jne  .bad_ppm
    lea  rsi, [r12 + 2]
    call parse_uint
    mov  [img_w], rax
    call parse_uint
    mov  [img_h], rax
    call parse_uint
    inc  rsi
    mov  [pixels], rsi
    mov  rax, [img_w]
    lea  rax, [rax + rax * 2]
    mov  [row3], rax
    imul rax, [img_h]                   ; channel bytes
    mov  r14, rax
    add  rax, rsi
    cmp  rax, r13
    ja   .bad_ppm

    call adjust
    lea  ARG1, [r14 * 4]
    call xmalloc
    mov  [hsum], rax
    mov  ARG1, r14
    call xmalloc
    mov  [blurred], rax
    call blur

    mov  rax, [crop_w]                  ; crop, row by row
    imul rax, [crop_h]
    lea  ARG1, [rax + rax * 2]
    call xmalloc
    mov  [crop], rax
    mov  rdi, rax
    xor  r15d, r15d
.crop_row:
    cmp  r15, [crop_h]
    jae  .cropped
    mov  rax, [crop_y]
    add  rax, r15
    imul rax, [img_w]
    add  rax, [crop_x]
    lea  rsi, [rax + rax * 2]
    add  rsi, [blurred]
    mov  rcx, [crop_w]
    lea  rcx, [rcx + rcx * 2]
    rep  movsb
    inc  r15
    jmp  .crop_row
.cropped:

    call show_window                    ; -> title_buf, center_r/g/b

    mov  rax, [argv_p]                  ; output.ppm
    mov  ARG1, [rax + 16]
    lea  ARG2, [mode_wb]
    CCALL fopen
    test rax, rax
    jz   .cannot_write
    mov  rbx, rax
    mov  ARG1, rbx
    lea  ARG2, [fmt_ppm]
    mov  ARG3, [crop_w]
    mov  ARG4, [crop_h]
    xor  eax, eax
    CCALL fprintf
    mov  ARG3, [crop_w]
    imul ARG3, [crop_h]
    lea  ARG3, [ARG3 + ARG3 * 2]
    mov  ARG1, [crop]
    mov  ARG2d, 1
    mov  ARG4, rbx
    CCALL fwrite
    mov  ARG1, rbx
    CCALL fclose

    xor  r12d, r12d                     ; per-channel sums: r12 red, r13 green, r14 blue
    xor  r13d, r13d
    xor  r14d, r14d
    mov  rsi, [crop]
    mov  rcx, [crop_w]
    imul rcx, [crop_h]
.sum:
    movzx eax, byte [rsi]
    add  r12, rax
    movzx eax, byte [rsi + 1]
    add  r13, rax
    movzx eax, byte [rsi + 2]
    add  r14, rax
    add  rsi, 3
    dec  rcx
    jnz  .sum

    lea  ARG1, [fmt_window]
    lea  ARG2, [title_buf]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_size]
    mov  ARG2, [crop_w]
    mov  ARG3, [crop_h]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_sums]
    mov  ARG2, r12
    mov  ARG3, r13
    mov  ARG4, r14
    xor  eax, eax
    CCALL printf
    mov  ARG2, [crop_w]
    shr  ARG2, 1
    mov  ARG3, [crop_h]
    shr  ARG3, 1
    lea  ARG1, [fmt_center]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_rgb]
    mov  ARG2, [center_r]
    mov  ARG3, [center_g]
    mov  ARG4, [center_b]
    xor  eax, eax
    CCALL printf
    xor  ARG1d, ARG1d                   ; fflush(NULL): everything is out before a hold
    CCALL fflush

    call close_window                   ; (after the BENCH_HOLD_MS hold, if set)
    xor  eax, eax
    FUNC_END
.bad_ppm:
    lea  ARG1, [err_ppm]
    call die
.cannot_write:
    lea  ARG1, [err_open]
    call die

%ifidn __OUTPUT_FORMAT__, win64 ; ============================ Windows: Win32 =================

CEXTERN GetModuleHandleA, RegisterClassA, AdjustWindowRect, CreateWindowExA, ShowWindow
CEXTERN UpdateWindow, PeekMessageA, GetMessageA, TranslateMessage, DispatchMessageA
CEXTERN GetWindowTextA, DestroyWindow, DefWindowProcA, LoadCursorA, SendMessageA
CEXTERN SetTimer, KillTimer, CreateDIBSection, DeleteObject

WS_OVERLAPPEDWINDOW equ 0x00CF0000
WS_CHILD            equ 0x40000000
WS_VISIBLE          equ 0x10000000
SS_BITMAP           equ 0x0000000E
STM_SETIMAGE        equ 0x0172
IMAGE_BITMAP        equ 0
CW_USEDEFAULT       equ -0x80000000
SW_SHOW             equ 5
PM_REMOVE           equ 1
WM_TIMER            equ 0x0113
COLOR_BTNFACE       equ 15
IDC_ARROW           equ 32512

section RODATA
class_name:  db "BenchPhoto", 0
static_cls:  db "STATIC", 0

section .bss
alignb 8
hinstance:   resq 1
hwnd_main:   resq 1
hbitmap:     resq 1
dib_bits:    resq 1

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
%define bmi    rsp + LOCALS + OUTARGS + 144   ; BITMAPINFOHEADER (40)

; show_window: the window with the image, painted; title and centre pixel read back.
; Register allocation: rbx hInstance, r12 the STATIC control.
show_window:
    FUNC_BEGIN OUTARGS + 192
    xor  ARG1d, ARG1d
    CCALL GetModuleHandleA
    mov  rbx, rax
    mov  [hinstance], rax
    lea  rdi, [wc]                      ; window class: DefWindowProcA does everything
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

    mov  qword [rect], 0                ; outer size for a w x h client area
    mov  rax, [crop_w]
    mov  [rect + 8], eax
    mov  rax, [crop_h]
    mov  [rect + 12], eax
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
    mov  [hwnd_main], rax

    lea  rdi, [bmi]                     ; 32-bit top-down DIB section of w x h
    xor  eax, eax
    mov  ecx, 40
    rep  stosb
    mov  dword [bmi], 40                ; biSize
    mov  rax, [crop_w]
    mov  [bmi + 4], eax                 ; biWidth
    mov  rax, [crop_h]
    neg  eax
    mov  [bmi + 8], eax                 ; biHeight < 0: top-down
    mov  word [bmi + 12], 1             ; biPlanes
    mov  word [bmi + 14], 32            ; biBitCount (BI_RGB)
    xor  ARG1d, ARG1d
    lea  ARG2, [bmi]
    xor  ARG3d, ARG3d                   ; DIB_RGB_COLORS
    lea  ARG4, [dib_bits]
    mov  ARG5, 0
    mov  ARG6, 0
    CCALL CreateDIBSection
    test rax, rax
    jz   .failed
    mov  [hbitmap], rax
    mov  rdi, [dib_bits]
    call to_bgrx

    xor  ARG1d, ARG1d                   ; the STATIC control that shows the bitmap
    lea  ARG2, [static_cls]
    xor  ARG3d, ARG3d
    mov  ARG4d, WS_CHILD | WS_VISIBLE | SS_BITMAP
    mov  ARG5, 0
    mov  ARG6, 0
    mov  rax, [crop_w]
    mov  ARG7, rax
    mov  rax, [crop_h]
    mov  ARG8, rax
    mov  rax, [hwnd_main]
    mov  ARG9, rax
    mov  ARG10, 1
    mov  ARG11, rbx
    mov  ARG12, 0
    CCALL CreateWindowExA
    test rax, rax
    jz   .failed
    mov  r12, rax
    mov  ARG1, r12
    mov  ARG2d, STM_SETIMAGE
    mov  ARG3d, IMAGE_BITMAP
    mov  ARG4, [hbitmap]
    CCALL SendMessageA

    mov  ARG1, [hwnd_main]              ; show it; UpdateWindow returns after WM_PAINT
    mov  ARG2d, SW_SHOW
    CCALL ShowWindow
    mov  ARG1, [hwnd_main]
    CCALL UpdateWindow
.pump:                                  ; dispatch what is queued (the control's paint)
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
.painted:
    mov  ARG1, [hwnd_main]              ; read back: the title and the DIB section's pixel
    lea  ARG2, [title_buf]
    mov  ARG3d, 256
    CCALL GetWindowTextA
    mov  rax, [crop_h]
    shr  rax, 1
    imul rax, [crop_w]
    mov  rcx, [crop_w]
    shr  rcx, 1
    add  rax, rcx
    shl  rax, 2
    add  rax, [dib_bits]
    movzx ecx, byte [rax]
    mov  [center_b], rcx
    movzx ecx, byte [rax + 1]
    mov  [center_g], rcx
    movzx ecx, byte [rax + 2]
    mov  [center_r], rcx
    FUNC_END
.failed:
    lea  ARG1, [err_gui]
    call die

; close_window: hold for BENCH_HOLD_MS (a thread timer, the message loop running), then close.
; Register allocation: rbx timer id.
close_window:
    FUNC_BEGIN OUTARGS + 192
    mov  rax, [hold_ms]
    test rax, rax
    jle  .close
    xor  ARG1d, ARG1d                   ; SetTimer(NULL, 0, ms, NULL): WM_TIMER with hwnd NULL
    xor  ARG2d, ARG2d
    mov  ARG3, rax
    xor  ARG4d, ARG4d
    CCALL SetTimer
    mov  rbx, rax
.wait:
    lea  ARG1, [msg]
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d
    xor  ARG4d, ARG4d
    CCALL GetMessageA
    test eax, eax
    jle  .held
    cmp  dword [msg + 8], WM_TIMER      ; our timer: message, hwnd NULL, wParam = id
    jne  .dispatch
    cmp  qword [msg], 0
    jne  .dispatch
    cmp  [msg + 16], rbx
    je   .held
.dispatch:
    lea  ARG1, [msg]
    CCALL TranslateMessage
    lea  ARG1, [msg]
    CCALL DispatchMessageA
    jmp  .wait
.held:
    xor  ARG1d, ARG1d
    mov  ARG2, rbx
    CCALL KillTimer
.close:
    mov  ARG1, [hwnd_main]              ; destroys the control too
    CCALL DestroyWindow
    mov  ARG1, [hbitmap]
    CCALL DeleteObject
    FUNC_END

%else ; ======================================================= Linux: Xlib via dlopen ======

CEXTERN dlopen, dlsym, strlen, poll, clock_gettime

RTLD_NOW      equ 2
EXPOSE        equ 12
EXPOSURE_MASK equ 1 << 15
ZPIXMAP       equ 2
EV_TYPE       equ 0                     ; XEvent / XExposeEvent fields
EV_WINDOW     equ 32
EV_COUNT      equ 56
VIS_RED       equ 24                    ; Visual: red_mask, green_mask, blue_mask
VIS_GREEN     equ 32
VIS_BLUE      equ 40
CLOCK_MONOTONIC equ 1
POLLIN        equ 1

section RODATA
libx11:      db "libX11.so.6", 0
err_lib:     db "photo-edit: cannot load libX11.so.6", 10, 0
err_display: db "photo-edit: cannot open the X display", 10, 0
err_visual:  db "photo-edit: the default visual is not 24-bit TrueColor (0xRRGGBB)", 10, 0
; Names of the Xlib functions used, in the order of the pointer table below.
x_names:     db "XOpenDisplay", 0, "XDefaultScreen", 0, "XRootWindow", 0, "XBlackPixel", 0
             db "XWhitePixel", 0, "XCreateSimpleWindow", 0, "XStoreName", 0, "XSelectInput", 0
             db "XMapWindow", 0, "XNextEvent", 0, "XFetchName", 0, "XFree", 0
             db "XDefaultGC", 0, "XDestroyWindow", 0, "XCloseDisplay", 0, "XDefaultVisual", 0
             db "XDefaultDepth", 0, "XCreateImage", 0, "XPutImage", 0, "XGetPixel", 0
             db "XPending", 0, "XConnectionNumber", 0, 0

section .bss
alignb 8
x_fn:        resq 22                    ; function pointers, filled by dlsym
%define XOpenDisplay        [x_fn + 0 * 8]
%define XDefaultScreen      [x_fn + 1 * 8]
%define XRootWindow         [x_fn + 2 * 8]
%define XBlackPixel         [x_fn + 3 * 8]
%define XWhitePixel         [x_fn + 4 * 8]
%define XCreateSimpleWindow [x_fn + 5 * 8]
%define XStoreName          [x_fn + 6 * 8]
%define XSelectInput        [x_fn + 7 * 8]
%define XMapWindow          [x_fn + 8 * 8]
%define XNextEvent          [x_fn + 9 * 8]
%define XFetchName          [x_fn + 10 * 8]
%define XFree               [x_fn + 11 * 8]
%define XDefaultGC          [x_fn + 12 * 8]
%define XDestroyWindow      [x_fn + 13 * 8]
%define XCloseDisplay       [x_fn + 14 * 8]
%define XDefaultVisual      [x_fn + 15 * 8]
%define XDefaultDepth       [x_fn + 16 * 8]
%define XCreateImage        [x_fn + 17 * 8]
%define XPutImage           [x_fn + 18 * 8]
%define XGetPixel           [x_fn + 19 * 8]
%define XPending            [x_fn + 20 * 8]
%define XConnectionNumber   [x_fn + 21 * 8]
display:     resq 1
screen:      resq 1
window:      resq 1
gc:          resq 1
ximage:      resq 1

section .text

%define event  rsp + LOCALS + 0         ; XEvent (192 bytes)
%define name_p rsp + LOCALS + 192       ; char* from XFetchName

; show_window: the window with the image, painted; title and centre pixel read back.
; Register allocation: rbx library handle / visual, r12 name cursor / depth, r13 table cursor.
show_window:
    FUNC_BEGIN 208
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
    call XDefaultVisual
    mov  rbx, rax
    lea  ARG1, [err_visual]             ; pixels are 0x00RRGGBB in this visual
    cmp  qword [rbx + VIS_RED], 0xFF0000
    jne  .die
    cmp  qword [rbx + VIS_GREEN], 0xFF00
    jne  .die
    cmp  qword [rbx + VIS_BLUE], 0xFF
    jne  .die
    mov  ARG1, [display]
    mov  ARG2, [screen]
    call XDefaultDepth
    mov  r12d, eax                      ; (an int)
    cmp  r12, 24
    jb   .die

    mov  ARG1, [display]                ; the window: w x h, inside the root window
    mov  ARG2, [screen]
    call XRootWindow
    mov  r13, rax
    mov  ARG1, [display]
    mov  ARG2, [screen]
    call XBlackPixel
    mov  [rsp + 8], rax                 ; arguments 7-9 on the stack
    mov  ARG1, [display]
    mov  ARG2, [screen]
    call XWhitePixel
    mov  [rsp + 16], rax
    mov  qword [rsp], 0                 ; border width
    mov  ARG1, [display]
    mov  ARG2, r13
    xor  ARG3d, ARG3d
    xor  ARG4d, ARG4d
    mov  r8, [crop_w]
    mov  r9, [crop_h]
    call XCreateSimpleWindow
    mov  [window], rax
    mov  ARG1, [display]
    mov  ARG2, [window]
    lea  ARG3, [title]
    call XStoreName
    mov  ARG1, [display]
    mov  ARG2, [window]
    mov  ARG3d, EXPOSURE_MASK
    call XSelectInput

    mov  rax, [crop_w]                  ; the XImage over our 32-bit pixels
    imul rax, [crop_h]
    lea  ARG1, [rax * 4]
    call xmalloc
    mov  r13, rax
    mov  rdi, rax
    call to_bgrx
    mov  ARG1, [display]                ; XCreateImage(display, visual, depth, ZPixmap, 0,
    mov  ARG2, rbx                      ;   data, w, h, bitmap_pad 32, bytes_per_line 0)
    mov  ARG3, r12
    mov  ARG4d, ZPIXMAP
    xor  r8d, r8d
    mov  r9, r13
    mov  rax, [crop_w]
    mov  [rsp], rax
    mov  rax, [crop_h]
    mov  [rsp + 8], rax
    mov  qword [rsp + 16], 32
    mov  qword [rsp + 24], 0
    call XCreateImage
    lea  ARG1, [err_gui]
    test rax, rax
    jz   .die
    mov  [ximage], rax
    mov  ARG1, [display]
    mov  ARG2, [screen]
    call XDefaultGC
    mov  [gc], rax

    mov  ARG1, [display]
    mov  ARG2, [window]
    call XMapWindow
.next_event:                            ; draw on Expose; done after the first series
    mov  ARG1, [display]
    lea  ARG2, [event]
    call XNextEvent
    cmp  dword [event + EV_TYPE], EXPOSE
    jne  .next_event
    call draw
    cmp  dword [event + EV_COUNT], 0
    jne  .next_event

    mov  ARG1, [display]                ; read back: the title and the XImage's pixel
    mov  ARG2, [window]
    lea  ARG3, [name_p]
    call XFetchName
    mov  rsi, [name_p]
    lea  rdi, [title_buf]
    mov  ecx, 255
.copy_title:
    mov  al, [rsi]
    mov  [rdi], al
    test al, al
    jz   .title_copied
    inc  rsi
    inc  rdi
    dec  ecx
    jnz  .copy_title
    mov  byte [rdi], 0
.title_copied:
    mov  ARG1, [name_p]
    call XFree
    mov  ARG1, [ximage]
    mov  ARG2, [crop_w]
    shr  ARG2, 1
    mov  ARG3, [crop_h]
    shr  ARG3, 1
    call XGetPixel
    mov  rcx, rax
    shr  rcx, 16
    and  ecx, 0xFF
    mov  [center_r], rcx
    mov  rcx, rax
    shr  rcx, 8
    and  ecx, 0xFF
    mov  [center_g], rcx
    and  eax, 0xFF
    mov  [center_b], rax
    FUNC_END
.die:
    call die

; draw - internal (from a FUNC_BEGIN body): XPutImage(display, window, gc, image, 0, 0, 0, 0,
; w, h); arguments 7-10 go to the stack.
draw:
    sub  rsp, 40
    mov  ARG1, [display]
    mov  ARG2, [window]
    mov  ARG3, [gc]
    mov  ARG4, [ximage]
    xor  r8d, r8d
    xor  r9d, r9d
    mov  qword [rsp], 0
    mov  qword [rsp + 8], 0
    mov  rax, [crop_w]
    mov  [rsp + 16], rax
    mov  rax, [crop_h]
    mov  [rsp + 24], rax
    call XPutImage
    add  rsp, 40
    ret

; now_ms - internal (from a FUNC_BEGIN body): rax = CLOCK_MONOTONIC in milliseconds.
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

; close_window: hold for BENCH_HOLD_MS (poll() on the X connection, redrawing on Expose), then
; close. Register allocation: rbx deadline, r12 the connection's file descriptor.
close_window:
    FUNC_BEGIN 208
    cmp  qword [hold_ms], 0
    jle  .close
    mov  ARG1, [display]
    call XConnectionNumber
    mov  r12, rax
    call now_ms
    add  rax, [hold_ms]
    mov  rbx, rax
.events:
    mov  ARG1, [display]
    call XPending
    test eax, eax
    jz   .wait
    mov  ARG1, [display]
    lea  ARG2, [event]
    call XNextEvent
    cmp  dword [event + EV_TYPE], EXPOSE
    jne  .events
    call draw
    jmp  .events
.wait:
    call now_ms
    mov  rdx, rbx
    sub  rdx, rax                       ; milliseconds left
    jle  .close
    mov  [rsp + LOCALS], r12d           ; struct pollfd { fd, POLLIN, 0 }
    mov  dword [rsp + LOCALS + 4], POLLIN
    lea  ARG1, [rsp + LOCALS]
    mov  ARG2d, 1
    mov  ARG3, rdx
    CCALL poll
    jmp  .events
.close:
    mov  ARG1, [display]
    mov  ARG2, [window]
    call XDestroyWindow
    mov  ARG1, [display]
    call XCloseDisplay
    FUNC_END

%endif
