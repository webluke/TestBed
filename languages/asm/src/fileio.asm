; Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
;
; Approach: build the 256-entry CRC table, then loop: fread up to 65536 bytes into a static
; buffer, run the byte-wise table CRC over them, fwrite them to the output.
;
; Assembly notes: the C runtime provides fopen/fread/fwrite/fclose and printf (assembly has no
; I/O of its own); the CRC table and update loop are written here. `shr eax, 1` moves the low
; bit into the carry flag, which decides whether the polynomial is XORed in.

%include "abi.inc"

CEXTERN fopen, fread, fwrite, fclose, printf, perror

CHUNK equ 65536
POLY  equ 0xEDB88320

section RODATA
mode_rb:   db "rb", 0
mode_wb:   db "wb", 0
fmt_bytes: db "bytes=%lld", 10, 0
fmt_crc:   db "crc32=%08x", 10, 0

section .bss
alignb 16
crc_table: resd 256
buffer:    resb CHUNK

section .text
global main

; Locals
%define chunk_len qword [rsp + LOCALS + 0]

; Register allocation in main:
;   rbx  running CRC (32 bits)     r12  input FILE*      r13  output FILE*
;   r14  argv                      r15  total bytes copied
;   CRC loop: rsi = byte pointer, rcx = bytes left, r8 = &crc_table
main:
    FUNC_BEGIN 16
    mov  r14, ARG2

    ; Build the table: table[n] = n shifted 8 times, XOR POLY whenever a 1 bit falls out.
    lea  r8, [crc_table]
    xor  ecx, ecx
.table_entry:
    mov  eax, ecx
    mov  edx, 8
.table_bit:
    shr  eax, 1
    jnc  .no_xor
    xor  eax, POLY
.no_xor:
    dec  edx
    jnz  .table_bit
    mov  [r8 + rcx * 4], eax
    inc  ecx
    cmp  ecx, 256
    jb   .table_entry

    ; Open input and output.
    mov  ARG1, [r14 + 8]
    lea  ARG2, [mode_rb]
    CCALL fopen
    test rax, rax
    jz   .open_failed_in
    mov  r12, rax
    mov  ARG1, [r14 + 16]
    lea  ARG2, [mode_wb]
    CCALL fopen
    test rax, rax
    jz   .open_failed_out
    mov  r13, rax

    mov  ebx, 0xFFFFFFFF
    xor  r15d, r15d
.read_chunk:
    lea  ARG1, [buffer]                 ; fread(buffer, 1, CHUNK, in)
    mov  ARG2d, 1
    mov  ARG3d, CHUNK
    mov  ARG4, r12
    CCALL fread
    test rax, rax
    jz   .eof
    mov  chunk_len, rax
    add  r15, rax

    ; crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8) for every byte
    lea  r8, [crc_table]
    lea  rsi, [buffer]
    mov  rcx, rax
.crc_byte:
    movzx eax, byte [rsi]
    xor  eax, ebx
    movzx eax, al
    shr  ebx, 8
    xor  ebx, [r8 + rax * 4]
    inc  rsi
    dec  rcx
    jnz  .crc_byte

    lea  ARG1, [buffer]                 ; fwrite(buffer, 1, len, out)
    mov  ARG2d, 1
    mov  ARG3, chunk_len
    mov  ARG4, r13
    CCALL fwrite
    jmp  .read_chunk

.eof:
    mov  ARG1, r12
    CCALL fclose
    mov  ARG1, r13
    CCALL fclose
    not  ebx                            ; crc ^ 0xFFFFFFFF

    PRINT_INT fmt_bytes, r15
    lea  ARG1, [fmt_crc]
    mov  ARG2d, ebx
    xor  eax, eax
    CCALL printf
    xor  eax, eax
    FUNC_END

.open_failed_out:
    mov  ARG1, [r14 + 16]
    jmp  .fail
.open_failed_in:
    mov  ARG1, [r14 + 8]
.fail:
    CCALL perror
    mov  eax, 1
    FUNC_END
