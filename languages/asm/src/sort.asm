; Task: sort - generate N LCG integers, sort them ascending, print statistics.
;
; Approach: assembly has no growable list, so (as the spec allows) a plain malloc'ed array of
; N 32-bit integers is used (every LCG value is below 2^31). There is no library sort either,
; so this file implements a quicksort: median-of-three pivot, Hoare-style partitioning,
; recursion into the smaller part and a loop on the larger part (recursion depth O(log N)),
; and insertion sort for partitions of <= 16 elements. It deliberately does NOT call the C
; runtime's qsort().
;
; Assembly notes: x mod 1000 uses a multiply by a fixed-point reciprocal instead of `div`
; (the same trick compilers use): x / 1000 = (x * 274877907) >> 38 for any 32-bit x.
; The C runtime is used only for atoll, malloc/free and printf.

%include "abi.inc"

CEXTERN atoll, malloc, free, printf

MODULUS equ 2147483647
CUTOFF  equ 16                          ; partitions this small are insertion-sorted

section RODATA
fmt_min:      db "min=%lld", 10, 0
fmt_max:      db "max=%lld", 10, 0
fmt_median:   db "median=%lld", 10, 0
fmt_checksum: db "checksum=%lld", 10, 0

section .text
global main

; Register allocation in main:
;   rbx  N            r12  array base         r13  checksum
;   r14  zero-based index i                   r15  i mod 1000 (wrapping counter)
main:
    FUNC_BEGIN 0

    ; N = atoll(argv[1]); v = malloc(N * 4)
    mov  rax, ARG2
    mov  ARG1, [rax + 8]
    CCALL atoll
    mov  rbx, rax
    lea  ARG1, [rbx * 4]
    CCALL malloc
    mov  r12, rax

    ; Fill with the LCG (seed 12345). state in r8, write pointer rdi, counter rcx.
    mov  r8d, 12345
    mov  rdi, r12
    mov  rcx, rbx
.fill:
    imul rax, r8, 48271                 ; p = state * 48271
    mov  rdx, rax
    shr  rdx, 31
    and  eax, MODULUS
    add  rax, rdx                       ; (p & M) + (p >> 31) = p mod M, maybe + M
    cmp  rax, MODULUS
    jb   .stored
    sub  rax, MODULUS
.stored:
    mov  r8, rax
    mov  [rdi], eax
    add  rdi, 4
    dec  rcx
    jnz  .fill

    ; quicksort(&v[0], &v[N-1])
    mov  rdi, r12
    lea  rsi, [r12 + rbx * 4 - 4]
    call quicksort

    ; checksum = sum of (v[i] mod 1000) * (i mod 1000)
    xor  r13d, r13d
    xor  r14d, r14d
    xor  r15d, r15d
.checksum:
    mov  ecx, [r12 + r14 * 4]           ; v[i]
    mov  eax, ecx
    imul rax, rax, 274877907
    shr  rax, 38                        ; v / 1000
    imul eax, eax, 1000
    sub  ecx, eax                       ; v mod 1000
    imul rcx, r15                       ; * (i mod 1000)
    add  r13, rcx
    inc  r15
    cmp  r15, 1000
    jne  .no_wrap
    xor  r15d, r15d
.no_wrap:
    inc  r14
    cmp  r14, rbx
    jb   .checksum

    ; min, max, median (= v[N/2]); the C calls below cannot touch rbx/r12-r15
    mov  r14d, [r12]                    ; min
    mov  r15d, [r12 + rbx * 4 - 4]      ; max
    mov  rax, rbx
    shr  rax, 1
    mov  ebx, [r12 + rax * 4]           ; median (N is no longer needed)
    mov  ARG1, r12
    CCALL free
    PRINT_INT fmt_min, r14
    PRINT_INT fmt_max, r15
    PRINT_INT fmt_median, rbx
    PRINT_INT fmt_checksum, r13
    xor  eax, eax
    FUNC_END

; quicksort - internal recursive helper (not a C function, calls nothing external).
;   in:  rdi = pointer to first element, rsi = pointer to last element (inclusive),
;        elements are unsigned 32-bit
;   clobbers rax, rcx, rdx, rsi, rdi, r8-r11
; Register allocation:
;   rdi lo, rsi hi, rdx mid (then j), rcx i, r11d pivot, r8d-r10d median-of-three values
quicksort:
.loop:
    mov  rax, rsi
    sub  rax, rdi                       ; (count - 1) * 4, negative if the range is empty
    cmp  rax, CUTOFF * 4
    jle  .insertion

    ; Median of three: sort v[lo], v[mid], v[hi] in place and pivot on the middle one.
    shr  rax, 3                         ; half the element count ...
    lea  rdx, [rdi + rax * 4]           ; ... gives the middle element
    mov  r8d, [rdi]
    mov  r9d, [rdx]
    mov  r10d, [rsi]
    cmp  r9d, r8d
    jae  .m1
    xchg r8d, r9d
.m1:
    cmp  r10d, r8d
    jae  .m2
    xchg r8d, r10d
.m2:
    cmp  r10d, r9d
    jae  .m3
    xchg r9d, r10d
.m3:
    mov  [rdi], r8d
    mov  [rdx], r9d
    mov  [rsi], r10d
    mov  r11d, r9d                      ; pivot

    ; Partition: afterwards [lo..j] <= pivot and [i..hi] >= pivot.
    mov  rcx, rdi                       ; i = lo
    mov  rdx, rsi                       ; j = hi
.scan_i:
    cmp  [rcx], r11d                    ; while v[i] < pivot: i++
    jae  .scan_j
    add  rcx, 4
    jmp  .scan_i
.scan_j:
    cmp  [rdx], r11d                    ; while v[j] > pivot: j--
    jbe  .check
    sub  rdx, 4
    jmp  .scan_j
.check:
    cmp  rcx, rdx
    ja   .partitioned                   ; i > j: done
    mov  r8d, [rcx]                     ; swap v[i], v[j]
    mov  r9d, [rdx]
    mov  [rcx], r9d
    mov  [rdx], r8d
    add  rcx, 4
    sub  rdx, 4
    cmp  rcx, rdx
    jbe  .scan_i
.partitioned:

    ; Recurse into the smaller side, then loop on the larger side.
    mov  rax, rdx
    sub  rax, rdi                       ; size of [lo..j]  (signed)
    mov  r8, rsi
    sub  r8, rcx                        ; size of [i..hi]  (signed)
    cmp  rax, r8
    jge  .right_smaller
    push rcx                            ; left is smaller: sort [lo..j], then lo = i
    push rsi
    mov  rsi, rdx
    call quicksort
    pop  rsi
    pop  rdi
    jmp  .loop
.right_smaller:                         ; right is smaller: sort [i..hi], then hi = j
    push rdi
    push rdx
    mov  rdi, rcx
    call quicksort
    pop  rsi
    pop  rdi
    jmp  .loop

    ; Insertion sort of [lo..hi]. rcx = element being inserted, rdx = hole, eax = its value.
.insertion:
    lea  rcx, [rdi + 4]
.ins_outer:
    cmp  rcx, rsi
    ja   .done
    mov  eax, [rcx]
    mov  rdx, rcx
.ins_inner:
    cmp  rdx, rdi
    jbe  .ins_place
    mov  r8d, [rdx - 4]
    cmp  r8d, eax
    jbe  .ins_place
    mov  [rdx], r8d                     ; shift the larger element right
    sub  rdx, 4
    jmp  .ins_inner
.ins_place:
    mov  [rdx], eax
    add  rcx, 4
    jmp  .ins_outer
.done:
    ret
