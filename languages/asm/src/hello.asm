; Task: hello - print one line. Measures start-up cost of a hand-written x86-64 program.
;
; Approach: main() calls the C runtime's puts(), which appends the newline. Assembly has no
; standard library of its own, so - like most real-world assembly programs - all I/O goes
; through the C runtime; the program is linked by gcc, whose start-up code calls main.
; Assembles for Windows (win64) and Linux (elf64) via the macros in abi.inc.

%include "abi.inc"

CEXTERN puts

section RODATA
message: db "Hello, World!", 0

section .text
global main

main:
    FUNC_BEGIN 0
    lea  ARG1, [message]
    CCALL puts
    xor  eax, eax                       ; return 0
    FUNC_END
