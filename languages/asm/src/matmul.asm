; Task: matmul - naive O(n^3) multiply of two LCG-filled n x n double matrices.
;
; Approach: A, B and C are flat row-major arrays of doubles from malloc/calloc. A and B are
; filled from the Park-Miller LCG (seed 42); C = A x B uses the i-k-j loop order, so the inner
; loop streams through a row of B and a row of C with A[i][k] held in a register.
; Floating point uses scalar SSE2 instructions (mulsd/addsd), one double at a time.
;
; LCG trick: x mod (2^31 - 1) is computed without a divide, using 2^31 = 1 (mod 2^31 - 1):
; p mod M = (p & M) + (p >> 31), minus M if that is still >= M.
;
; Assembly notes: the C runtime is used only for atoll, calloc/malloc/free and printf.
; printf of a double differs per ABI (see PRINT_F64 in abi.inc).

%include "abi.inc"

CEXTERN atoll, malloc, calloc, free, printf

MODULUS equ 2147483647

section RODATA
fmt_trace:  db "trace=%.6f", 10, 0
fmt_sum:    db "sum=%.6f", 10, 0
align 8
modulus_f64: dq 2147483647.0

section .text
global main

; Locals
%define trace_v  qword [rsp + LOCALS + 0]
%define sum_v    qword [rsp + LOCALS + 8]

; Register allocation in main:
;   rbx  n                 r12  A         r13  B         r14  C
;   r15  n*8 (row stride in bytes)
;   multiply loops: rsi = &A[i][k], r8 = &C[i][0], r9 = &B[k][0], rcx = j counter,
;                   r10 = i counter, r11 = k counter, xmm0 = A[i][k]
main:
    FUNC_BEGIN 16

    ; n = atoll(argv[1])
    mov  rax, ARG2
    mov  ARG1, [rax + 8]
    CCALL atoll
    mov  rbx, rax
    lea  r15, [rbx * 8]

    ; A = malloc(n*n*8), B = malloc(n*n*8), C = calloc(n*n, 8)
    mov  ARG1, rbx
    imul ARG1, r15
    CCALL malloc
    mov  r12, rax
    mov  ARG1, rbx
    imul ARG1, r15
    CCALL malloc
    mov  r13, rax
    mov  ARG1, rbx
    imul ARG1, rbx
    mov  ARG2d, 8
    CCALL calloc
    mov  r14, rax

    ; Fill A then B from one LCG stream (state in r10).
    mov  r10d, 42
    mov  rdi, r12
    call fill_matrix
    mov  rdi, r13
    call fill_matrix

    ; C[i][j] += A[i][k] * B[k][j]   (i-k-j order)
    mov  rsi, r12                       ; &A[0][0]
    mov  r8, r14                        ; &C[0][0]
    mov  r10, rbx                       ; i counter
.loop_i:
    mov  r9, r13                        ; &B[0][0]
    mov  r11, rbx                       ; k counter
.loop_k:
    movsd xmm0, [rsi]                   ; a = A[i][k]
    xor  ecx, ecx                       ; j byte offset
.loop_j:
    movsd xmm1, [r9 + rcx]              ; B[k][j]
    mulsd xmm1, xmm0
    addsd xmm1, [r8 + rcx]
    movsd [r8 + rcx], xmm1              ; C[i][j] += a * B[k][j]
    add  rcx, 8
    cmp  rcx, r15
    jb   .loop_j
    add  rsi, 8                         ; next A[i][k]
    add  r9, r15                        ; next row of B
    dec  r11
    jnz  .loop_k
    add  r8, r15                        ; next row of C
    dec  r10
    jnz  .loop_i

    ; trace = sum of C[i][i]: step one row plus one element at a time
    xorpd xmm0, xmm0
    mov  rax, r14
    lea  rdx, [r15 + 8]
    mov  rcx, rbx
.trace:
    addsd xmm0, [rax]
    add  rax, rdx
    dec  rcx
    jnz  .trace
    movsd trace_v, xmm0

    ; sum = sum of all C[i][j]
    xorpd xmm0, xmm0
    mov  rax, r14
    mov  rcx, rbx
    imul rcx, rbx
.sum:
    addsd xmm0, [rax]
    add  rax, 8
    dec  rcx
    jnz  .sum
    movsd sum_v, xmm0

    mov  ARG1, r12
    CCALL free
    mov  ARG1, r13
    CCALL free
    mov  ARG1, r14
    CCALL free

    PRINT_F64 fmt_trace, trace_v
    PRINT_F64 fmt_sum, sum_v
    xor  eax, eax
    FUNC_END

; fill_matrix - internal helper (not a C function, calls nothing).
;   in:  rdi = destination (n*n doubles), rbx = n, r10 = LCG state
;   out: r10 = updated LCG state
;   clobbers rax, rcx, rdx, rdi, xmm0, xmm1
fill_matrix:
    mov  rcx, rbx
    imul rcx, rbx                       ; element count
    movsd xmm1, [modulus_f64]
.next:
    imul rax, r10, 48271                ; p = state * 48271  (< 2^47)
    mov  rdx, rax
    shr  rdx, 31                        ; p >> 31
    and  eax, MODULUS                   ; p & M  (zero-extends into rax)
    add  rax, rdx
    cmp  rax, MODULUS
    jb   .reduced
    sub  rax, MODULUS
.reduced:
    mov  r10, rax                       ; state = p mod M
    cvtsi2sd xmm0, rax
    divsd xmm0, xmm1                    ; state / 2147483647.0
    movsd [rdi], xmm0
    add  rdi, 8
    dec  rcx
    jnz  .next
    ret
