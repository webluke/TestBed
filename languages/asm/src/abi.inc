; abi.inc - shared macros that hide the differences between the two x86-64 calling conventions,
; so every task is ONE source file that assembles for Windows (nasm -f win64, Microsoft x64 ABI)
; and for Linux (nasm -f elf64, System V AMD64 ABI).
;
;                       Microsoft x64 (win64)          System V AMD64 (elf64)
;   integer args 1-4    rcx, rdx, r8, r9               rdi, rsi, rdx, rcx   (5-6: r8, r9)
;   float args          xmm0-xmm3 (by position)        xmm0-xmm7 (in order)
;   varargs doubles     ALSO copied to the int reg     al = number of vector regs used
;   callee-saved        rbx rbp rdi rsi r12-r15 xmm6+  rbx rbp r12-r15
;   caller must reserve 32 bytes of "shadow space"     -
;   stack at a call     16-byte aligned                16-byte aligned
;
; House rules used by every task in this folder:
;   * Values that must survive a C call live in rbx, r12-r15 (callee-saved in BOTH ABIs) or in
;     stack locals. rsi/rdi are treated as scratch because System V callees may clobber them.
;   * Every function that calls the C runtime starts with FUNC_BEGIN and ends with FUNC_END.
;     FUNC_BEGIN saves all registers that either ABI wants preserved, reserves 32 bytes of
;     shadow space (harmless on Linux) plus the requested locals, and leaves rsp 16-byte aligned.
;     Locals are addressed as [rsp + LOCALS + offset] and rsp does not move inside the body.
;   * Only xmm0-xmm5 are used, so the Windows-only callee-saved xmm6-xmm15 never need saving.
;   * C library calls go through CCALL, which emits a PLT call on ELF (works with or without PIE).

default rel                              ; [label] means RIP-relative: position-independent code

%ifidn __OUTPUT_FORMAT__, win64
    %define ARG1  rcx
    %define ARG2  rdx
    %define ARG3  r8
    %define ARG4  r9
    %define ARG1d ecx
    %define ARG2d edx
    %define ARG3d r8d
    %define ARG4d r9d
    %define RODATA .rdata               ; read-only data section name in COFF
%elifidn __OUTPUT_FORMAT__, elf64
    %define ARG1  rdi
    %define ARG2  rsi
    %define ARG3  rdx
    %define ARG4  rcx
    %define ARG1d edi
    %define ARG2d esi
    %define ARG3d edx
    %define ARG4d ecx
    %define RODATA .rodata
    section .note.GNU-stack noalloc noexec nowrite progbits   ; we do not need an executable stack
%else
    %error "abi.inc supports only -f win64 and -f elf64"
%endif

%define LOCALS 32                       ; locals start just above the 32-byte shadow space

; CEXTERN name, ... : declare C runtime functions.
%macro CEXTERN 1-*
    %rep %0
        extern %1
        %rotate 1
    %endrep
%endmacro

; CCALL fn : call a C function (arguments already in ARG1..ARG4).
%macro CCALL 1
    %ifidn __OUTPUT_FORMAT__, elf64
        call %1 wrt ..plt
    %else
        call %1
    %endif
%endmacro

; FUNC_BEGIN locals : prologue. locals = bytes of stack locals, a multiple of 16.
; After the 8 pushes (rbp + 7 registers) rsp is 8 mod 16, so 32 shadow + 8 padding + locals
; brings it back to a 16-byte boundary.
%macro FUNC_BEGIN 1
    push rbp
    mov  rbp, rsp
    push rbx
    push rsi
    push rdi
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 40 + %1
%endmacro

; FUNC_END : epilogue matching FUNC_BEGIN (return value stays in rax).
%macro FUNC_END 0
    lea  rsp, [rbp - 56]
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rdi
    pop  rsi
    pop  rbx
    pop  rbp
    ret
%endmacro

; PRINT_INT fmt, value : printf(fmt, value) with one 64-bit integer argument.
; value may be a register or memory operand, but not one of the ARG registers.
%macro PRINT_INT 2
    mov  ARG2, %2
    lea  ARG1, [%1]
    xor  eax, eax                       ; System V varargs: no vector registers used
    CCALL printf
%endmacro

; PRINT_F64 fmt, mem : printf(fmt, double stored at mem).
%macro PRINT_F64 2
    %ifidn __OUTPUT_FORMAT__, win64
        mov  rdx, %2                    ; Windows varargs: the double goes in the integer register
        movq xmm1, rdx                  ; ...and in the matching xmm register
        lea  rcx, [%1]
    %else
        movsd xmm0, %2                  ; System V: first double arg in xmm0
        lea  rdi, [%1]
    %endif
    mov  eax, 1                         ; System V varargs: one vector register used
    CCALL printf
%endmacro

; LOAD_STDERR reg : reg = the C runtime's `stderr` (FILE*), for error messages.
; UCRT has no exported stderr variable (its stdio.h calls __acrt_iob_func(2)); glibc exports the
; variable `stderr`, reached through the GOT so the code stays position-independent.
; Clobbers the caller-saved registers on Windows (it is a call there). A task that uses it
; declares the symbol itself (__acrt_iob_func on Windows, stderr on Linux), so the import
; lists of the other tasks stay as they are.
%macro LOAD_STDERR 1
    %ifidn __OUTPUT_FORMAT__, win64
        mov  ecx, 2
        call __acrt_iob_func
        mov  %1, rax
    %else
        mov  %1, [rel stderr wrt ..got]      ; RIP-relative GOT slot (R_X86_64_GOTPCREL)
        mov  %1, [%1]
    %endif
%endmacro
