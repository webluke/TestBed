; Task: gunzip - decompress a single-member gzip file, verify its trailer, and report the
; original file name, the decompressed size, the number of LF bytes and the CRC-32.
;
; Approach:
;   * Read the whole .gz file into one malloc'ed buffer (fread in a loop, doubling with realloc).
;   * Parse the gzip header (RFC 1952): magic, method 8, flags, then FEXTRA, FNAME (kept as a
;     pointer into the buffer; it is NUL-terminated there), FCOMMENT and FHCRC.
;   * Inflate (RFC 1951) is written here, as assembly has no library: stored, fixed-Huffman and
;     dynamic-Huffman blocks, decompressed into one output buffer (first sized from the trailer's
;     ISIZE, grown with realloc if the data is larger).
;       - Bits are read LSB-first from a 64-bit bit buffer (r12) holding r13d valid bits;
;         `refill` tops it up a byte at a time to at least 57 bits. Past the end of the input it
;         shifts in zero bytes; the end-of-stream check catches a stream that really used them.
;       - Huffman codes are decoded with one lookup table per code: the next `maxlen` bits
;         index a table of 16-bit entries (symbol << 4 | code length). `build_table` fills it
;         from the code lengths (canonical code, bit-reversed index).
;       - A match is copied with `rep movsb`, which is defined to copy byte by byte, so an
;         overlapping source (distance < length) repeats bytes exactly as deflate requires.
;   * Then one pass over the output computes the CRC-32 (table-driven, as in `fileio`) and
;     counts LF bytes; CRC and size must match the trailer, otherwise the program fails.
;
; Assembly notes: the C runtime provides fopen/fread/fclose, malloc/realloc, printf and fputs.
; The hot decode loop keeps its whole state in callee-saved registers, so the rare realloc
; call needs no saving. Internal helpers (refill, build_table) use their own register
; contract, written above each one.

%include "abi.inc"

CEXTERN fopen, fread, fclose, malloc, realloc, printf, fputs, perror, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif

POLY    equ 0xEDB88320
FHCRC   equ 2
FEXTRA  equ 4
FNAME   equ 8
FCOMMENT equ 16
MAXMATCH equ 258                        ; longest match; the output check keeps this much room

section RODATA
mode_rb:    db "rb", 0
empty:      db 0
fmt_name:   db "name=%s", 10, 0
fmt_bytes:  db "bytes=%lld", 10, 0
fmt_lines:  db "lines=%lld", 10, 0
fmt_crc:    db "crc32=%08x", 10, 0
err_magic:  db "gunzip: not a gzip/deflate file", 10, 0
err_header: db "gunzip: truncated gzip header", 10, 0
err_btype:  db "gunzip: invalid deflate block type", 10, 0
err_code:   db "gunzip: invalid Huffman code", 10, 0
err_lens:   db "gunzip: invalid code lengths", 10, 0
err_stored: db "gunzip: bad stored block", 10, 0
err_dist:   db "gunzip: distance too far back", 10, 0
err_eof:    db "gunzip: unexpected end of deflate data", 10, 0
err_trail:  db "gunzip: trailer CRC/size mismatch", 10, 0

; Length codes 257..285: base length and extra bits. Distance codes 0..29: base and extra bits.
len_base:   dw 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31
            dw 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258
len_extra:  db 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4
            db 5, 5, 5, 5, 0
dist_base:  dw 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769
            dw 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577
dist_extra: db 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9
            db 10, 10, 11, 11, 12, 12, 13, 13
; The order in which a dynamic block lists the code-length code lengths.
cl_order:   db 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15

section .bss
alignb 16
crc_table:  resd 256
lit_table:  resw 1 << 15                ; decode tables: entry = symbol << 4 | length, 0 = none
dist_table: resw 1 << 15
cl_table:   resw 1 << 7
lens:       resb 320                    ; literal/length + distance code lengths
cl_lens:    resb 19
alignb 8
bl_count:   resd 16                     ; build_table scratch: codes per length,
next_code:  resd 16                     ; and the next code of each length
in_base:    resq 1
in_end:     resq 1
out_base:   resq 1
out_cap:    resq 1
name_ptr:   resq 1
lit_mask:   resq 1                      ; (1 << maxlen) - 1 of each decode table
dist_mask:  resq 1
cl_mask:    resq 1
n_lit:      resq 1                      ; HLIT and HLIT + HDIST of a dynamic block
n_total:    resq 1
bfinal:     resq 1                      ; BFINAL bit of the current block
tab_size:   resd 1                      ; build_table: 1 << maxlen

section .text
global main

; die(ARG1 = message): print it to stderr and exit(1). Called with a normal `call` (or jmp from
; a FUNC_BEGIN body); never returns.
die:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    LOAD_STDERR r12
    mov  ARG1, rbx
    mov  ARG2, r12
    CCALL fputs
    mov  ARG1d, 1
    CCALL exit

; NEED n : make sure the bit buffer holds at least n bits (n <= 57).
%macro NEED 1
    cmp  r13d, %1
    jae  %%ok
    call refill
%%ok:
%endmacro

; GETBITS n : eax = next n bits (constant n, 1..16), consumed.
%macro GETBITS 1
    NEED %1
    mov  eax, r12d
    and  eax, (1 << %1) - 1
    shr  r12, %1
    sub  r13d, %1
%endmacro

; GETBITS_CL : eax = next cl bits (cl = 0..13), consumed. Clobbers edx.
; (refill preserves every register except the bit-buffer state, so cl survives NEED.)
%macro GETBITS_CL 0
    NEED 16
    mov  edx, 1
    shl  edx, cl
    dec  edx
    mov  eax, r12d
    and  eax, edx
    shr  r12, cl
    sub  r13d, ecx
%endmacro

; DECODE table, mask : eax = next Huffman symbol from that table. Clobbers ecx, edx.
%macro DECODE 2
    NEED 15
    mov  rdx, [%2]
    and  rdx, r12
    lea  rcx, [%1]
    movzx eax, word [rcx + rdx * 2]
    test eax, eax
    jz   .bad_code
    mov  ecx, eax
    and  ecx, 15
    shr  r12, cl
    sub  r13d, ecx
    shr  eax, 4
%endmacro

; Register allocation in main:
;   r12  bit buffer (LSB = next bit)        r13d number of valid bits in r12
;   r14  next input byte                    r15  next output byte
;   rbx  output limit: out_base + out_cap - MAXMATCH (room check before every symbol)
;   symbol loop temporaries: r8 match length, r9 distance (lost across grow_output's realloc,
;   so the block-final flag lives in [bfinal] and a stored block's LEN in a stack local)
main:
    FUNC_BEGIN 16
    mov  rax, ARG2
    mov  rbx, [rax + 8]                 ; path

    ; ---- read the whole file -----------------------------------------------------------
    mov  ARG1, rbx
    lea  ARG2, [mode_rb]
    CCALL fopen
    test rax, rax
    jz   .open_failed
    mov  r14, rax                       ; FILE*
    mov  r15d, 1 << 20                  ; capacity
    mov  ARG1, r15
    CCALL malloc
    mov  r12, rax                       ; buffer
    xor  r13d, r13d                     ; length
.read_more:
    lea  ARG1, [r12 + r13]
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
    add  r15, r15
    mov  ARG1, r12
    mov  ARG2, r15
    CCALL realloc
    mov  r12, rax
    jmp  .read_more
.read_done:
    mov  ARG1, r14
    CCALL fclose
    mov  [in_base], r12
    lea  rax, [r12 + r13]
    mov  [in_end], rax

    ; ---- gzip header -------------------------------------------------------------------
    lea  ARG1, [err_header]
    cmp  r13, 18                        ; 10-byte header + 8-byte trailer at least
    jb   .die
    lea  ARG1, [err_magic]
    cmp  word [r12], 0x8B1F
    jne  .die
    cmp  byte [r12 + 2], 8              ; method: deflate
    jne  .die
    movzx ebx, byte [r12 + 3]           ; flags
    lea  r14, [r12 + 10]
    lea  rax, [empty]
    mov  [name_ptr], rax
    test ebx, FEXTRA
    jz   .no_extra
    movzx eax, word [r14]
    lea  r14, [r14 + rax + 2]
.no_extra:
    test ebx, FNAME
    jz   .no_name
    mov  [name_ptr], r14
    call skip_cstring
.no_name:
    test ebx, FCOMMENT
    jz   .no_comment
    call skip_cstring
.no_comment:
    test ebx, FHCRC
    jz   .no_hcrc
    add  r14, 2
.no_hcrc:
    lea  ARG1, [err_header]
    cmp  r14, [in_end]
    ja   .die

    ; ---- output buffer: ISIZE from the trailer (+1 so it is never 0) --------------------
    mov  rax, [in_end]
    mov  eax, [rax - 4]
    lea  rax, [rax + MAXMATCH + 1]
    mov  [out_cap], rax
    mov  ARG1, rax
    CCALL malloc
    mov  [out_base], rax
    mov  r15, rax
    mov  rbx, rax
    add  rbx, [out_cap]
    sub  rbx, MAXMATCH

    xor  r12d, r12d                     ; empty bit buffer
    xor  r13d, r13d

    ; ---- blocks --------------------------------------------------------------------------
.block:
    GETBITS 1
    mov  [bfinal], rax
    GETBITS 2                           ; BTYPE
    cmp  eax, 1
    jb   .stored
    je   .fixed
    cmp  eax, 2
    je   .dynamic
    lea  ARG1, [err_btype]
    jmp  .die

.block_done:
    cmp  qword [bfinal], 0
    je   .block

    ; The deflate data must end inside the input, before the 8-byte trailer.
    mov  eax, r13d
    shr  eax, 3                         ; whole bytes still unread in the bit buffer
    mov  r8, r14
    sub  r8, rax
    mov  rdx, [in_end]
    sub  rdx, 8
    lea  ARG1, [err_eof]
    cmp  r8, rdx
    ja   .die
    jmp  .check

    ; ---- stored block: LEN, NLEN, then LEN raw bytes ---------------------------------------
.stored:
    mov  ecx, r13d                      ; drop the bits up to the byte boundary
    and  ecx, 7
    shr  r12, cl
    sub  r13d, ecx
    GETBITS 16
    mov  r8d, eax                       ; LEN
    GETBITS 16
    xor  eax, 0xFFFF                    ; NLEN must be its one's complement
    lea  ARG1, [err_stored]
    cmp  eax, r8d
    jne  .die
    mov  eax, r13d                      ; hand the whole bytes left in the bit buffer back
    shr  eax, 3
    sub  r14, rax
    xor  r12d, r12d
    xor  r13d, r13d
    lea  rax, [r14 + r8]
    cmp  rax, [in_end]
    ja   .die
    lea  rax, [r15 + r8]                ; room for LEN bytes (+ MAXMATCH slack)?
    cmp  rax, rbx
    jbe  .stored_copy
    mov  [rsp + LOCALS], r8             ; LEN must survive the realloc
    mov  ARG1, r8
    call grow_output
    mov  r8, [rsp + LOCALS]
.stored_copy:
    mov  rsi, r14
    mov  rdi, r15
    mov  rcx, r8
    rep  movsb
    mov  r14, rsi
    mov  r15, rdi
    jmp  .block_done

    ; ---- fixed Huffman codes ---------------------------------------------------------------
.fixed:
    lea  rdi, [lens]
    mov  ecx, 144
    mov  al, 8
    rep  stosb
    mov  ecx, 112
    mov  al, 9
    rep  stosb
    mov  ecx, 24
    mov  al, 7
    rep  stosb
    mov  ecx, 8
    mov  al, 8
    rep  stosb
    mov  ecx, 30                        ; 30 distance codes of length 5
    mov  al, 5
    rep  stosb
    lea  rsi, [lens]
    mov  ecx, 288
    lea  rdi, [lit_table]
    call build_table
    mov  [lit_mask], rax
    lea  rsi, [lens + 288]
    mov  ecx, 30
    lea  rdi, [dist_table]
    call build_table
    mov  [dist_mask], rax
    jmp  .codes

    ; ---- dynamic Huffman codes: read the code-length code, then the code lengths ---------
.dynamic:
    GETBITS 5
    add  eax, 257
    mov  [n_lit], rax                   ; HLIT
    GETBITS 5
    inc  eax
    add  rax, [n_lit]
    mov  [n_total], rax                 ; HLIT + HDIST
    GETBITS 4
    lea  r8d, [rax + 4]                 ; HCLEN
    lea  rdi, [cl_lens]
    xor  eax, eax
    mov  ecx, 19
    rep  stosb
    xor  r9d, r9d
.cl_len:
    GETBITS 3
    lea  rcx, [cl_order]
    movzx ecx, byte [rcx + r9]
    lea  rdx, [cl_lens]
    mov  [rdx + rcx], al
    inc  r9d
    cmp  r9d, r8d
    jb   .cl_len
    lea  rsi, [cl_lens]
    mov  ecx, 19
    lea  rdi, [cl_table]
    call build_table
    mov  [cl_mask], rax

    xor  r9d, r9d                       ; r9 = number of lengths read so far
.code_len:
    cmp  r9, [n_total]
    jae  .lens_done
    DECODE cl_table, cl_mask
    cmp  eax, 16
    jae  .repeat
    lea  rdx, [lens]
    mov  [rdx + r9], al
    inc  r9
    jmp  .code_len
.repeat:                                ; r8d = length to repeat, eax = repeat count
    xor  r8d, r8d
    cmp  eax, 17
    je   .rep_zero3
    ja   .rep_zero7
    lea  ARG1, [err_lens]               ; 16: copy the previous length 3..6 times
    test r9, r9
    jz   .die
    lea  rdx, [lens]
    movzx r8d, byte [rdx + r9 - 1]
    GETBITS 2
    add  eax, 3
    jmp  .rep_fill
.rep_zero3:                             ; 17: 3..10 zeros
    GETBITS 3
    add  eax, 3
    jmp  .rep_fill
.rep_zero7:                             ; 18: 11..138 zeros
    GETBITS 7
    add  eax, 11
.rep_fill:
    lea  r11, [r9 + rax]
    lea  ARG1, [err_lens]
    cmp  r11, [n_total]
    ja   .die
    lea  rdx, [lens]
.rep_one:
    mov  [rdx + r9], r8b
    inc  r9
    dec  eax
    jnz  .rep_one
    jmp  .code_len
.lens_done:
    lea  ARG1, [err_lens]
    cmp  byte [lens + 256], 0           ; there must be an end-of-block code
    je   .die
    lea  rsi, [lens]
    mov  rcx, [n_lit]
    lea  rdi, [lit_table]
    call build_table
    mov  [lit_mask], rax
    lea  rsi, [lens]
    add  rsi, [n_lit]
    mov  rcx, [n_total]
    sub  rcx, [n_lit]
    lea  rdi, [dist_table]
    call build_table
    mov  [dist_mask], rax

    ; ---- decode literals and length/distance pairs until symbol 256 ----------------------
.codes:
    cmp  r15, rbx                       ; room for the longest match?
    jb   .room
    mov  ARG1d, MAXMATCH
    call grow_output
.room:
    DECODE lit_table, lit_mask
    cmp  eax, 256
    jae  .not_literal
    mov  [r15], al
    inc  r15
    jmp  .codes
.not_literal:
    je   .block_done                    ; 256 = end of block
    sub  eax, 257
    lea  ARG1, [err_code]
    cmp  eax, 28
    ja   .die
    lea  rdx, [len_base]
    movzx r8d, word [rdx + rax * 2]
    lea  rdx, [len_extra]
    movzx ecx, byte [rdx + rax]
    GETBITS_CL
    add  r8d, eax                       ; match length
    DECODE dist_table, dist_mask
    lea  ARG1, [err_code]
    cmp  eax, 29
    ja   .die
    lea  rdx, [dist_base]
    movzx r9d, word [rdx + rax * 2]
    lea  rdx, [dist_extra]
    movzx ecx, byte [rdx + rax]
    GETBITS_CL
    add  r9d, eax                       ; distance
    mov  rax, r15
    sub  rax, [out_base]
    lea  ARG1, [err_dist]
    cmp  r9, rax
    ja   .die
    mov  rsi, r15
    sub  rsi, r9
    mov  rdi, r15
    mov  ecx, r8d
    rep  movsb                          ; byte-by-byte semantics: overlap repeats the pattern
    mov  r15, rdi
    jmp  .codes

.bad_code:
    lea  ARG1, [err_code]
    jmp  .die

    ; ---- CRC-32 and LF count over the output, compare with the trailer --------------------
.check:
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

    mov  rsi, [out_base]
    mov  r12, r15
    sub  r12, rsi                       ; r12 = decompressed size
    mov  ebx, 0xFFFFFFFF                ; ebx = CRC
    xor  r13d, r13d                     ; r13 = LF count
.crc_byte:
    cmp  rsi, r15
    jae  .crc_done
    movzx eax, byte [rsi]
    cmp  eax, 10
    jne  .not_lf
    inc  r13
.not_lf:
    xor  eax, ebx
    movzx eax, al
    shr  ebx, 8
    xor  ebx, [r8 + rax * 4]
    inc  rsi
    jmp  .crc_byte
.crc_done:
    not  ebx
    mov  rax, [in_end]
    lea  ARG1, [err_trail]
    cmp  ebx, [rax - 8]                 ; CRC32
    jne  .die
    cmp  r12d, [rax - 4]                ; ISIZE = size mod 2^32
    jne  .die

    lea  ARG1, [fmt_name]
    mov  ARG2, [name_ptr]
    xor  eax, eax
    CCALL printf
    PRINT_INT fmt_bytes, r12
    PRINT_INT fmt_lines, r13
    lea  ARG1, [fmt_crc]
    mov  ARG2d, ebx
    xor  eax, eax
    CCALL printf
    xor  eax, eax
    FUNC_END

.die:
    call die
.open_failed:
    mov  ARG1, rbx
    CCALL perror
    mov  eax, 1
    FUNC_END

; skip_cstring - internal: advance r14 past the next NUL byte (fails if there is none).
; Clobbers rax, ARG1.
skip_cstring:
    mov  rax, [in_end]
.next:
    cmp  r14, rax
    jae  .missing
    inc  r14
    cmp  byte [r14 - 1], 0
    jne  .next
    ret
.missing:
    lea  ARG1, [err_header]
    jmp  die                            ; (jmp keeps die's stack alignment as for a call)

; refill - internal: append input bytes to the bit buffer until it holds at least 57 bits.
; Past the end of the input it appends zero bytes (r14 still advances, so the end check in main
; can tell). A valid stream ends 8 bytes before the end of the file (the trailer), so a decoder
; that runs more than 16 bytes past the end is reading a truncated stream: fail.
; In/out: r12, r13d, r14. Preserves every other register.
refill:
    push rax
    push rcx
    mov  rcx, r13
.byte:
    xor  eax, eax
    cmp  r14, [in_end]
    jae  .past_end
    movzx eax, byte [r14]
.zero:
    shl  rax, cl
    or   r12, rax
    inc  r14
    add  ecx, 8
    cmp  ecx, 56
    jbe  .byte
    mov  r13d, ecx
    pop  rcx
    pop  rax
    ret
.past_end:
    mov  rax, [in_end]
    add  rax, 16
    cmp  r14, rax
    mov  eax, 0                         ; (mov keeps the flags) a zero byte
    jb   .zero
    lea  ARG1, [err_eof]
    add  rsp, 16                        ; drop the saved registers: rsp is as on entry,
    jmp  die                            ; so die sees the alignment of a normal call

; build_table - internal: fill a decode table from code lengths (RFC 1951 3.2.2 canonical code).
;   in:  rsi = code lengths (bytes, 0..15), ecx = number of symbols, rdi = table
;   out: rax = (1 << maxlen) - 1, the mask that indexes the table
; Entries are symbol << 4 | length; the index is the code bit-reversed (deflate sends codes
; MSB first into an LSB-first stream), repeated for every value of the unused high bits.
; Clobbers rcx, rdx, r8, r9, r10, r11, rsi, rdi. Preserves rbx, r12-r15.
build_table:
    push rbx
    mov  r8, rsi                        ; r8 = lengths
    mov  r9d, ecx                       ; r9 = symbol count
    mov  r10, rdi                       ; r10 = table
    lea  rdx, [bl_count]
    xor  eax, eax
    mov  ecx, 16
.zero_counts:
    mov  dword [rdx + rcx * 4 - 4], 0
    loop .zero_counts
    xor  ecx, ecx
.count:                                 ; bl_count[len]++
    movzx eax, byte [r8 + rcx]
    inc  dword [rdx + rax * 4]
    inc  ecx
    cmp  ecx, r9d
    jb   .count
    mov  dword [rdx], 0
    mov  ebx, 15                        ; ebx = maxlen (at least 1)
.find_max:
    cmp  dword [rdx + rbx * 4], 0
    jne  .have_max
    dec  ebx
    jnz  .find_max
    inc  ebx
.have_max:
    lea  r11, [next_code]               ; next_code[len] = (next_code[len-1] + count[len-1]) << 1
    xor  eax, eax
    mov  ecx, 1
.first_codes:
    add  eax, [rdx + rcx * 4 - 4]
    add  eax, eax
    mov  [r11 + rcx * 4], eax
    inc  ecx
    cmp  ecx, 16
    jb   .first_codes
    mov  ecx, ebx                       ; clear 1 << maxlen entries
    mov  eax, 1
    shl  eax, cl
    mov  [tab_size], eax
    mov  ecx, eax
    mov  rdi, r10
    xor  eax, eax
    rep  stosw
    xor  esi, esi                       ; esi = symbol
.symbol:
    movzx ecx, byte [r8 + rsi]          ; ecx = length
    test ecx, ecx
    jz   .next_symbol
    mov  eax, [r11 + rcx * 4]           ; code = next_code[len]++
    inc  dword [r11 + rcx * 4]
    xor  edx, edx                       ; edx = code reversed in len bits
    mov  edi, ecx
.reverse:
    shr  eax, 1
    adc  edx, edx
    dec  edi
    jnz  .reverse
    mov  eax, esi                       ; entry = symbol << 4 | len
    shl  eax, 4
    or   eax, ecx
    mov  edi, 1                         ; edi = step = 1 << len
    shl  edi, cl
.fill:                                  ; every index whose low len bits are the code
    mov  [r10 + rdx * 2], ax
    add  edx, edi
    cmp  edx, [tab_size]
    jb   .fill
.next_symbol:
    inc  esi
    cmp  esi, r9d
    jb   .symbol
    mov  ecx, ebx
    mov  eax, 1
    shl  rax, cl
    dec  rax
    pop  rbx
    ret

; grow_output(ARG1 = bytes needed beyond the current write position) - internal, called from
; main's decode loop: realloc the output buffer to at least twice its size and rebase r15/rbx.
grow_output:
    push rbp
    mov  rbp, rsp
    push rbx
    push rsi
    push rdi
    sub  rsp, 40                        ; shadow space; rsp is 16-byte aligned again
    mov  rsi, r15
    sub  rsi, [out_base]                ; bytes written so far
    lea  rax, [rsi + ARG1 + MAXMATCH]
    mov  rcx, [out_cap]
    add  rcx, rcx
    cmp  rcx, rax
    jae  .size_ok
    mov  rcx, rax
.size_ok:
    mov  [out_cap], rcx
    mov  rdi, rsi                       ; keep the offset across the call in a saved register
    mov  rbx, rdi
    mov  ARG2, rcx
    mov  ARG1, [out_base]
    CCALL realloc
    mov  [out_base], rax
    lea  r15, [rax + rbx]
    add  rax, [out_cap]
    sub  rax, MAXMATCH
    mov  rcx, rax                       ; new limit, returned in rbx after the restore below
    add  rsp, 40
    pop  rdi
    pop  rsi
    pop  rax                            ; discard the caller's old rbx ...
    mov  rbx, rcx                       ; ... and hand back the new output limit instead
    pop  rbp
    ret
