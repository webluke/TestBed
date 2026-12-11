; Task: primes - Sieve of Eratosthenes up to N.
;
; Approach: one byte per number (1 = prime). The array comes from malloc() and is set to 1 with
; `rep stosb`; then for every i with i*i <= N that is still prime, the inner loop clears
; i*i, i*i+i, ... A final pass counts the primes and sums them.
;
; Assembly notes: the C runtime is used only for atoll (argument), malloc/free and printf
; (output); all computation is the assembly below. Assembles for win64 and elf64 (abi.inc).

%include "abi.inc"

CEXTERN atoll, malloc, free, printf

section RODATA
fmt_count: db "count=%lld", 10, 0
fmt_sum:   db "sum=%lld", 10, 0
fmt_last:  db "last=%lld", 10, 0

section .text
global main

; Register allocation in main:
;   rbx  N
;   r12  sieve base address (byte per number 0..N)
;   r13  prime count          r14  prime sum          r15  largest prime
;   rcx  i (outer loop)       rax  multiple of i (inner loop)
main:
    FUNC_BEGIN 0

    ; N = atoll(argv[1])
    mov  rax, ARG2                      ; argv
    mov  ARG1, [rax + 8]
    CCALL atoll
    mov  rbx, rax

    ; sieve = malloc(N + 1), filled with 1
    lea  ARG1, [rbx + 1]
    CCALL malloc
    mov  r12, rax
    mov  rdi, r12                       ; rep stosb: rdi = destination, rcx = count, al = value
    lea  rcx, [rbx + 1]
    mov  al, 1
    rep  stosb
    mov  byte [r12], 0                  ; 0 is not prime
    test rbx, rbx
    jz   .sieve
    mov  byte [r12 + 1], 0              ; 1 is not prime

    ; for (i = 2; i*i <= N; i++) if (sieve[i]) clear i*i, i*i+i, ... <= N
.sieve:
    mov  ecx, 2
.outer:
    mov  rax, rcx
    imul rax, rcx                       ; rax = i*i
    cmp  rax, rbx
    ja   .collect
    cmp  byte [r12 + rcx], 0
    je   .next_i
.inner:
    mov  byte [r12 + rax], 0
    add  rax, rcx
    cmp  rax, rbx
    jbe  .inner
.next_i:
    inc  rcx
    jmp  .outer

    ; count, sum and last prime over 2..N
.collect:
    xor  r13d, r13d
    xor  r14d, r14d
    xor  r15d, r15d
    mov  ecx, 2
.scan:
    cmp  rcx, rbx
    ja   .report
    cmp  byte [r12 + rcx], 0
    je   .scan_next
    inc  r13
    add  r14, rcx
    mov  r15, rcx
.scan_next:
    inc  rcx
    jmp  .scan

.report:
    mov  ARG1, r12
    CCALL free
    PRINT_INT fmt_count, r13
    PRINT_INT fmt_sum, r14
    PRINT_INT fmt_last, r15
    xor  eax, eax
    FUNC_END
