; Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
;
; Approach: read the whole PPM into memory (fread loop, doubling with realloc), parse the ASCII
; header by hand, then three pixel passes over flat row-major arrays:
;   1. grayscale  g = (299R + 587G + 114B) / 1000            -> gray[]  (dwords)
;   2. horizontal 3-tap sum with clamped x                    -> hsum[]  (dwords)
;   3. vertical 3-tap sum of hsum with clamped y, / 9         -> out[]   (bytes)
; The separable blur gives exactly the same result as summing the 9 neighbours. Pass 3 also
; accumulates sum and weighted (with an i mod 251 counter that wraps instead of dividing).
; Edge clamping is branch-free with cmov.
;
; Assembly notes: the divisions by 1000 and 9 are multiplications by fixed-point reciprocals,
; exactly what a C compiler emits: x/1000 = (x * 274877907) >> 38 and x/9 = (x * 954437177) >> 33
; for any unsigned 32-bit x. The C runtime provides fopen/fread/fwrite/fprintf/fclose,
; malloc/realloc/free and printf.

%include "abi.inc"

CEXTERN fopen, fread, fwrite, fprintf, fclose, malloc, realloc, free, printf, perror

section RODATA
mode_rb:    db "rb", 0
mode_wb:    db "wb", 0
fmt_header: db "P5", 10, "%d %d", 10, "255", 10, 0
fmt_width:  db "width=%lld", 10, 0
fmt_height: db "height=%lld", 10, 0
fmt_sum:    db "sum=%lld", 10, 0
fmt_wsum:   db "weighted=%lld", 10, 0

section .text
global main

; Locals
%define argv_p   qword [rsp + LOCALS + 0]
%define pixels_p qword [rsp + LOCALS + 8]   ; first RGB byte inside the file buffer
%define gray_p   qword [rsp + LOCALS + 16]
%define hsum_p   qword [rsp + LOCALS + 24]

; Register allocation in main:
;   read phase:   rbx path, r12 file buffer, r13 bytes read, r14 FILE*, r15 capacity
;   pixel phase:  r14 width, r15 height, r13 out[] base, r12 sum, rbx weighted
;                 (loop-local registers are listed at each pass)
main:
    FUNC_BEGIN 32
    mov  argv_p, ARG2

    ; ---- read the whole file -----------------------------------------------------------
    mov  rbx, [ARG2 + 8]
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
    lea  ARG1, [r12 + r13]              ; fread(buf + len, 1, cap - len, f)
    mov  ARG2d, 1
    mov  ARG3, r15
    sub  ARG3, r13
    mov  ARG4, r14
    CCALL fread
    test rax, rax
    jz   .read_done
    add  r13, rax
    cmp  r13, r15
    jb   .read_more
    add  r15, r15                       ; buffer full: double it
    mov  ARG1, r12
    mov  ARG2, r15
    CCALL realloc
    mov  r12, rax
    jmp  .read_more
.read_done:
    mov  ARG1, r14
    CCALL fclose

    ; ---- parse "P6 <w> <h> <maxval>" + one whitespace byte ------------------------------
    cmp  word [r12], 'P6'               ; NASM stores 'P6' as the bytes P, 6
    jne  .bad_header
    lea  rsi, [r12 + 2]
    call parse_uint
    mov  r14, rax                       ; width
    call parse_uint
    mov  r15, rax                       ; height
    call parse_uint                     ; maxval (always 255)
    inc  rsi                            ; the single whitespace byte
    mov  pixels_p, rsi

    ; ---- buffers: gray and hsum (dword per pixel), out (byte per pixel) -----------------
    mov  rbx, r14
    imul rbx, r15                       ; pixel count
    lea  ARG1, [rbx * 4]
    CCALL malloc
    mov  gray_p, rax
    lea  ARG1, [rbx * 4]
    CCALL malloc
    mov  hsum_p, rax
    mov  ARG1, rbx
    CCALL malloc
    mov  r13, rax

    ; ---- pass 1: grayscale.  rsi = RGB cursor, rdi = gray cursor, rcx = pixels left ----
    mov  rsi, pixels_p
    mov  rdi, gray_p
    mov  rcx, rbx
.gray:
    movzx eax, byte [rsi]
    imul eax, eax, 299
    movzx edx, byte [rsi + 1]
    imul edx, edx, 587
    add  eax, edx
    movzx edx, byte [rsi + 2]
    imul edx, edx, 114
    add  eax, edx
    imul rax, rax, 274877907
    shr  rax, 38                        ; / 1000
    mov  [rdi], eax
    add  rsi, 3
    add  rdi, 4
    dec  rcx
    jnz  .gray

    mov  ARG1, r12                      ; the file buffer is no longer needed
    CCALL free

    ; ---- pass 2: horizontal sums --------------------------------------------------------
    ;   r8 = gray row, r9 = hsum row, rsi = rows left, rcx = x, r10 = w - 1,
    ;   rax = clamped x-1, rdx = clamped x+1
    mov  r8, gray_p
    mov  r9, hsum_p
    lea  r10, [r14 - 1]
    mov  rsi, r15
.h_row:
    xor  ecx, ecx
.h_px:
    lea  rax, [rcx - 1]
    test rcx, rcx
    cmovz rax, rcx                      ; x = 0     -> left neighbour is x
    lea  rdx, [rcx + 1]
    cmp  rcx, r10
    cmove rdx, rcx                      ; x = w - 1 -> right neighbour is x
    mov  r11d, [r8 + rax * 4]
    add  r11d, [r8 + rcx * 4]
    add  r11d, [r8 + rdx * 4]
    mov  [r9 + rcx * 4], r11d
    inc  rcx
    cmp  rcx, r14
    jb   .h_px
    lea  r8, [r8 + r14 * 4]
    lea  r9, [r9 + r14 * 4]
    dec  rsi
    jnz  .h_row

    ; ---- pass 3: vertical sums, / 9, checksums ------------------------------------------
    ;   rsi = y, rcx = x, r8/r9/r10 = hsum rows y-1 / y / y+1 (clamped),
    ;   rdi = out cursor, r11 = i mod 251, r12 = sum, rbx = weighted
    xor  r12d, r12d
    xor  ebx, ebx
    xor  r11d, r11d
    mov  rdi, r13
    xor  esi, esi
.v_row:
    lea  rax, [rsi - 1]
    test rsi, rsi
    cmovz rax, rsi                      ; y = 0     -> row above is y
    lea  rdx, [rsi + 1]
    lea  r8, [r15 - 1]
    cmp  rsi, r8
    cmove rdx, rsi                      ; y = h - 1 -> row below is y
    mov  r8, rax                        ; row index -> address: hsum + index * w * 4
    imul r8, r14
    shl  r8, 2
    add  r8, hsum_p
    mov  r9, rsi
    imul r9, r14
    shl  r9, 2
    add  r9, hsum_p
    mov  r10, rdx
    imul r10, r14
    shl  r10, 2
    add  r10, hsum_p
    xor  ecx, ecx
.v_px:
    mov  eax, [r8 + rcx * 4]
    add  eax, [r9 + rcx * 4]
    add  eax, [r10 + rcx * 4]
    imul rax, rax, 954437177
    shr  rax, 33                        ; / 9
    mov  [rdi], al
    inc  rdi
    add  r12, rax                       ; sum += v
    lea  rdx, [r11 + 1]
    imul rdx, rax
    add  rbx, rdx                       ; weighted += v * (i mod 251 + 1)
    inc  r11
    cmp  r11, 251
    jne  .no_wrap
    xor  r11d, r11d
.no_wrap:
    inc  rcx
    cmp  rcx, r14
    jb   .v_px
    inc  rsi
    cmp  rsi, r15
    jb   .v_row

    ; ---- write the PGM ------------------------------------------------------------------
    mov  rax, argv_p
    mov  ARG1, [rax + 16]
    lea  ARG2, [mode_wb]
    CCALL fopen
    test rax, rax
    jz   .open_out_failed
    mov  gray_p, rax                    ; (reuse the slot: gray[] is freed below)
    mov  ARG1, rax                      ; fprintf(f, "P5\n%d %d\n255\n", w, h)
    lea  ARG2, [fmt_header]
    mov  ARG3, r14
    mov  ARG4, r15
    xor  eax, eax
    CCALL fprintf
    mov  ARG1, r13                      ; fwrite(out, 1, w*h, f)
    mov  ARG2d, 1
    mov  ARG3, r14
    imul ARG3, r15
    mov  ARG4, gray_p
    CCALL fwrite
    mov  ARG1, gray_p
    CCALL fclose

    PRINT_INT fmt_width, r14
    PRINT_INT fmt_height, r15
    PRINT_INT fmt_sum, r12
    PRINT_INT fmt_wsum, rbx
    xor  eax, eax
    FUNC_END

.open_out_failed:
    mov  rax, argv_p
    mov  rbx, [rax + 16]
.open_failed:
    mov  ARG1, rbx
    CCALL perror
    mov  eax, 1
    FUNC_END
.bad_header:
    mov  eax, 2                         ; not a binary PPM
    FUNC_END

; parse_uint - internal helper: skip ASCII whitespace, then read an unsigned decimal.
;   in:  rsi = cursor       out: rax = value, rsi = first byte after the digits
;   clobbers rcx
parse_uint:
.skip:
    movzx ecx, byte [rsi]
    cmp  ecx, ' '
    je   .space
    sub  ecx, 9                         ; \t (9), \n (10), \v (11), \f (12), \r (13)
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
