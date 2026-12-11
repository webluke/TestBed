; Task: backup-sync - hash two folder trees with SHA-256, print the sync plan, stage the copies.
;
; Approach:
;   * The trees are walked with the operating system's directory API, as in fswalk:
;       Windows: FindFirstFileW / FindNextFileW (the "W" API; the three paths come from
;                GetCommandLineW + CommandLineToArgvW, because the C runtime's argv is in the ANSI
;                code page), files opened with the C runtime's _wfopen;
;       Linux:   opendir / readdir / lstat, files opened with fopen.
;     `walk` recurses once per folder and keeps the OS path of the current entry plus its path
;     relative to the root in UTF-8 with '/' separators (Windows names are converted from UTF-16
;     by hand, surrogate pairs included). On Windows a third buffer keeps the relative path in
;     UTF-16 with '\', so a file can be opened again under another root without converting back.
;   * Every regular file is read whole into one growing buffer and hashed with a hand-written
;     SHA-256 (FIPS 180-4); its record keeps the relative paths, the size and the digest.
;   * Both record arrays are sorted by path bytes (qsort with a byte-compare comparator), then
;     merged: only in the source or a different digest -> COPY, same digest -> SAME, only in the
;     destination -> DELETE. COPY files are read again and written to output-dir/<path>, creating
;     the folders on the way (CreateDirectoryW / mkdir; "already exists" is ignored). The plan is
;     kept and printed after the summary lines.
;
; Assembly notes: printf, fopen/_wfopen, fread/fwrite, realloc and qsort come from the C runtime;
; the walk, the UTF-16 -> UTF-8 conversion, SHA-256, the merge and the hex output are written here.

%include "abi.inc"

CEXTERN printf, realloc, qsort, fread, fwrite, fclose, fputs, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
    CEXTERN GetCommandLineW, CommandLineToArgvW, FindFirstFileW, FindNextFileW, FindClose
    CEXTERN CreateDirectoryW, _wfopen
    %define FOPEN _wfopen
    OS_CHAR     equ 2                   ; bytes per OS path character (UTF-16)
    SEP         equ '\'
    FD_ATTR     equ 0                   ; WIN32_FIND_DATAW: dwFileAttributes
    FD_NAME     equ 44                  ;                   cFileName (WCHAR[260])
    FD_BYTES    equ 608                 ; sizeof (592) rounded up to 16
    ATTR_DIR    equ 0x10
    ATTR_LINK   equ 0x400               ; reparse point: not followed
%else
    CEXTERN stderr
    CEXTERN opendir, readdir, closedir, lstat, mkdir, fopen
    %define FOPEN fopen
    OS_CHAR     equ 1                   ; UTF-8
    SEP         equ '/'
    DIRENT_NAME equ 19                  ; struct dirent (glibc x86-64): d_name
    ST_MODE     equ 24                  ; struct stat (x86-64): st_mode
    STAT_BYTES  equ 144
    S_IFMT      equ 0xF000
    S_IFDIR     equ 0x4000
    S_IFREG     equ 0x8000
%endif

PATH_CHARS  equ 32768                   ; path buffer sizes (characters)

; File record (64 bytes)
R_PATH  equ 0                           ; qword: relative path, UTF-8, '/', NUL-terminated
R_OSREL equ 8                           ; qword: relative path in OS characters and separators
R_BYTES equ 16                          ; qword: size
R_HASH  equ 24                          ; 32 bytes: SHA-256
R_SIZE  equ 64

; Record list: { pointer, count, capacity }
L_PTR   equ 0
L_N     equ 8
L_CAP   equ 16

; Plan entry (16 bytes): kind, record
P_KIND  equ 0
P_REC   equ 8
K_COPY   equ 0
K_DELETE equ 1
K_SAME   equ 2

section RODATA
align 4
sha_init:   dd 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
            dd 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
k_table:    dd 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
            dd 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
            dd 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
            dd 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
            dd 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
            dd 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
            dd 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
            dd 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
k_end:
%ifidn __OUTPUT_FORMAT__, win64
mode_rb:    dw 'r', 'b', 0              ; _wfopen takes wide strings
mode_wb:    dw 'w', 'b', 0
%else
mode_rb:    db "rb", 0
mode_wb:    db "wb", 0
%endif
hex_digits: db "0123456789abcdef"
kind_names: db "COPY", 0, 0, 0, 0, "DELETE", 0, 0, "SAME", 0, 0, 0, 0   ; 8 bytes each
fmt_files:  db "src_files=%lld", 10, "dst_files=%lld", 10, 0
fmt_plan:   db "copy=%lld", 10, "delete=%lld", 10, 0
fmt_same:   db "same=%lld", 10, "copied_bytes=%lld", 10, 0
fmt_line:   db "%s", 9, "%s", 9, "%s", 10, 0
err_open:   db "backup-sync: cannot open a folder", 10, 0
err_file:   db "backup-sync: cannot open a file", 10, 0
err_mem:    db "backup-sync: out of memory", 10, 0
err_usage:  db "usage: backup-sync source-dir destination-dir output-dir", 10, 0

section .bss
alignb 8
src_list:   resq 3
dst_list:   resq 3
cur_list:   resq 1                      ; the list walk adds to
src_root:   resq 1                      ; OS strings
dst_root:   resq 1
out_root:   resq 1
file_buf:   resq 1                      ; content of the last file read
file_cap:   resq 1
plan:       resq 1
n_plan:     resq 1
n_count:    resq 3                      ; per kind
copied:     resq 1
os_len:     resq 1                      ; characters in os_path
rel_len:    resq 1                      ; bytes in rel_path
relw_len:   resq 1                      ; characters in rel_w (Windows)
name_len:   resq 1
w_buf:      resd 64                     ; SHA-256 message schedule
rel_path:   resb PATH_CHARS * 3
name_buf:   resb 1024
hex_buf:    resb 72
alignb 2
os_path:    resb PATH_CHARS * OS_CHAR
out_path:   resb PATH_CHARS * OS_CHAR
%ifidn __OUTPUT_FORMAT__, win64
rel_w:      resw PATH_CHARS
%endif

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

; xrealloc(ARG1 = pointer or 0, ARG2 = bytes) -> rax; dies when out of memory.
xrealloc:
    FUNC_BEGIN 0
    CCALL realloc
    test rax, rax
    jz   .fail
    FUNC_END
.fail:
    lea  ARG1, [err_mem]
    call die

; read_whole(ARG1 = OS path) -> rax = length; the content is in [file_buf].
; Register allocation: rbx FILE*, r12 bytes read.
read_whole:
    FUNC_BEGIN 0
    lea  ARG2, [mode_rb]
    CCALL FOPEN
    test rax, rax
    jz   .fail
    mov  rbx, rax
    xor  r12d, r12d
.read:
    mov  rax, [file_cap]
    cmp  r12, rax
    jb   .room
    add  rax, rax                       ; full: double (1 MiB to start)
    jnz  .grow
    mov  eax, 1 << 20
.grow:
    mov  [file_cap], rax
    mov  ARG1, [file_buf]
    mov  ARG2, rax
    call xrealloc
    mov  [file_buf], rax
.room:
    mov  ARG1, [file_buf]
    add  ARG1, r12
    mov  ARG2d, 1
    mov  ARG3, [file_cap]
    sub  ARG3, r12
    mov  ARG4, rbx
    CCALL fread
    add  r12, rax
    test rax, rax
    jnz  .read
    mov  ARG1, rbx
    CCALL fclose
    mov  rax, r12
    FUNC_END
.fail:
    lea  ARG1, [err_file]
    call die

; ---- SHA-256 ----------------------------------------------------------------------------------

; sha256_block: rsi = 64-byte block, rdi = state (8 dwords), updated in place.
; Register allocation: r8d-r15d the working variables a-h, eax-edx temporaries, rsi/rdi the
; schedule and constant cursors; local: the state pointer.
sha256_block:
    FUNC_BEGIN 16
    mov  [rsp + LOCALS], rdi
    lea  rdx, [w_buf]
    xor  ecx, ecx
.load:                                  ; W[0..15]: the block as big-endian words
    mov  eax, [rsi + rcx * 4]
    bswap eax
    mov  [rdx + rcx * 4], eax
    inc  ecx
    cmp  ecx, 16
    jb   .load
.extend:                                ; W[t] = s1(W[t-2]) + W[t-7] + s0(W[t-15]) + W[t-16]
    mov  eax, [rdx + rcx * 4 - 60]
    mov  ebx, eax
    ror  ebx, 7
    mov  r8d, eax
    ror  r8d, 18
    xor  ebx, r8d
    shr  eax, 3
    xor  ebx, eax
    mov  eax, [rdx + rcx * 4 - 8]
    mov  r8d, eax
    ror  r8d, 17
    mov  r9d, eax
    ror  r9d, 19
    xor  r8d, r9d
    shr  eax, 10
    xor  r8d, eax
    add  ebx, r8d
    add  ebx, [rdx + rcx * 4 - 64]
    add  ebx, [rdx + rcx * 4 - 28]
    mov  [rdx + rcx * 4], ebx
    inc  ecx
    cmp  ecx, 64
    jb   .extend
    mov  r8d, [rdi]
    mov  r9d, [rdi + 4]
    mov  r10d, [rdi + 8]
    mov  r11d, [rdi + 12]
    mov  r12d, [rdi + 16]
    mov  r13d, [rdi + 20]
    mov  r14d, [rdi + 24]
    mov  r15d, [rdi + 28]
    lea  rsi, [w_buf]
    lea  rdi, [k_table]
.round:
    mov  eax, r12d                      ; S1(e) = e ror 6 ^ e ror 11 ^ e ror 25
    ror  eax, 6
    mov  ebx, r12d
    ror  ebx, 11
    xor  eax, ebx
    ror  ebx, 14
    xor  eax, ebx
    mov  ebx, r13d                      ; ch(e, f, g) = g ^ (e & (f ^ g))
    xor  ebx, r14d
    and  ebx, r12d
    xor  ebx, r14d
    add  eax, ebx
    add  eax, r15d
    add  eax, [rdi]
    add  eax, [rsi]                     ; eax = T1
    mov  ebx, r8d                       ; S0(a) = a ror 2 ^ a ror 13 ^ a ror 22
    ror  ebx, 2
    mov  ecx, r8d
    ror  ecx, 13
    xor  ebx, ecx
    ror  ecx, 9
    xor  ebx, ecx
    mov  ecx, r8d                       ; maj(a, b, c) = (a & b) | (c & (a | b))
    or   ecx, r9d
    and  ecx, r10d
    mov  edx, r8d
    and  edx, r9d
    or   ecx, edx
    add  ebx, ecx                       ; ebx = T2
    mov  r15d, r14d
    mov  r14d, r13d
    mov  r13d, r12d
    lea  r12d, [r11 + rax]              ; e = d + T1
    mov  r11d, r10d
    mov  r10d, r9d
    mov  r9d, r8d
    lea  r8d, [rax + rbx]               ; a = T1 + T2
    add  rsi, 4
    add  rdi, 4
    lea  rcx, [k_end]
    cmp  rdi, rcx
    jb   .round
    mov  rdi, [rsp + LOCALS]
    add  [rdi], r8d
    add  [rdi + 4], r9d
    add  [rdi + 8], r10d
    add  [rdi + 12], r11d
    add  [rdi + 16], r12d
    add  [rdi + 20], r13d
    add  [rdi + 24], r14d
    add  [rdi + 28], r15d
    FUNC_END

; sha256(ARG1 = data, ARG2 = length, ARG3 = 32-byte digest out).
; Register allocation: rbx data cursor, r12 length, r13 out, r14 blocks left / tail length,
; r15 padded tail size. Locals: +0 the state (32 bytes), +32 the padded tail (128 bytes).
sha256:
    FUNC_BEGIN 160
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    lea  rsi, [sha_init]
    lea  rdi, [rsp + LOCALS]
    mov  ecx, 8
    rep  movsd
    mov  r14, r12
    shr  r14, 6
.block:
    test r14, r14
    jz   .tail
    mov  rsi, rbx
    lea  rdi, [rsp + LOCALS]
    call sha256_block
    add  rbx, 64
    dec  r14
    jmp  .block
.tail:                                  ; rest, 0x80, zeros, bit length (big-endian)
    lea  rdi, [rsp + LOCALS + 32]
    xor  eax, eax
    mov  ecx, 16
    rep  stosq
    mov  rcx, r12
    and  ecx, 63
    mov  r14, rcx
    mov  rsi, rbx
    lea  rdi, [rsp + LOCALS + 32]
    rep  movsb
    mov  byte [rsp + r14 + LOCALS + 32], 0x80
    mov  r15d, 64
    cmp  r14, 55
    jbe  .one_block
    mov  r15d, 128
.one_block:
    mov  rax, r12
    shl  rax, 3
    bswap rax
    mov  [rsp + r15 + LOCALS + 32 - 8], rax
    lea  rsi, [rsp + LOCALS + 32]
    lea  rdi, [rsp + LOCALS]
    call sha256_block
    cmp  r15d, 128
    jne  .digest
    lea  rsi, [rsp + LOCALS + 32 + 64]
    lea  rdi, [rsp + LOCALS]
    call sha256_block
.digest:
    xor  ecx, ecx
.word:
    mov  eax, [rsp + rcx * 4 + LOCALS]
    bswap eax
    mov  [r13 + rcx * 4], eax
    inc  ecx
    cmp  ecx, 8
    jb   .word
    FUNC_END

; ---- the walk ---------------------------------------------------------------------------------

; set_root(ARG1 = OS string): os_path = the root without trailing separators; relative paths
; empty. Leaf; clobbers rax, rcx, rdx, rdi.
set_root:
    mov  rdx, ARG1
    lea  rdi, [os_path]
    xor  ecx, ecx
.copy:
%ifidn __OUTPUT_FORMAT__, win64
    movzx eax, word [rdx + rcx * 2]
    mov  [rdi + rcx * 2], ax
%else
    movzx eax, byte [rdx + rcx]
    mov  [rdi + rcx], al
%endif
    test eax, eax
    jz   .copied
    inc  rcx
    jmp  .copy
.copied:
    cmp  rcx, 1
    jbe  .done
%ifidn __OUTPUT_FORMAT__, win64
    movzx eax, word [rdi + rcx * 2 - 2]
%else
    movzx eax, byte [rdi + rcx - 1]
%endif
    cmp  eax, '/'
    je   .strip
    cmp  eax, '\'
    jne  .done
.strip:
    dec  rcx
    jmp  .copied
.done:
%ifidn __OUTPUT_FORMAT__, win64
    mov  word [rdi + rcx * 2], 0
    mov  qword [relw_len], 0
%else
    mov  byte [rdi + rcx], 0
%endif
    mov  [os_len], rcx
    mov  qword [rel_len], 0
    ret

; append_rel - internal: rel_path += ("/" unless empty) + name_buf. Clobbers rax, rcx, rsi, rdi.
append_rel:
    lea  rdi, [rel_path]
    mov  rax, [rel_len]
    test rax, rax
    jz   .first
    mov  byte [rdi + rax], '/'
    inc  rax
.first:
    add  rdi, rax
    mov  rcx, [name_len]
    add  rax, rcx
    mov  [rel_len], rax
    lea  rsi, [name_buf]
    rep  movsb
    mov  byte [rdi], 0
    ret

; add_file: hash the file at os_path (relative path rel_path / rel_w) into a new record of
; [cur_list]. Register allocation: rbx list, r12 size, r13 record.
add_file:
    FUNC_BEGIN 0
    lea  ARG1, [os_path]
    call read_whole
    mov  r12, rax
    mov  rbx, [cur_list]
    mov  rax, [rbx + L_N]
    cmp  rax, [rbx + L_CAP]
    jb   .room
    mov  rax, [rbx + L_CAP]
    add  rax, rax
    jnz  .grow
    mov  eax, 1024
.grow:
    mov  [rbx + L_CAP], rax
    mov  ARG1, [rbx + L_PTR]
    imul ARG2, rax, R_SIZE
    call xrealloc
    mov  [rbx + L_PTR], rax
.room:
    mov  r13, [rbx + L_N]
    inc  qword [rbx + L_N]
    imul r13, r13, R_SIZE
    add  r13, [rbx + L_PTR]
    mov  [r13 + R_BYTES], r12
    mov  rax, [rel_len]                 ; the UTF-8 path
    lea  ARG2, [rax + 1]
    xor  ARG1d, ARG1d
    call xrealloc
    mov  [r13 + R_PATH], rax
    mov  rdi, rax
    lea  rsi, [rel_path]
    mov  rcx, [rel_len]
    inc  rcx
    rep  movsb
%ifidn __OUTPUT_FORMAT__, win64
    mov  rax, [relw_len]                ; the UTF-16 path
    lea  ARG2, [rax * 2 + 2]
    xor  ARG1d, ARG1d
    call xrealloc
    mov  [r13 + R_OSREL], rax
    mov  rdi, rax
    lea  rsi, [rel_w]
    mov  rcx, [relw_len]
    inc  rcx
    rep  movsw
%else
    mov  rax, [r13 + R_PATH]            ; on Linux the OS path is the UTF-8 path
    mov  [r13 + R_OSREL], rax
%endif
    mov  ARG1, [file_buf]
    mov  ARG2, r12
    lea  ARG3, [r13 + R_HASH]
    call sha256
    FUNC_END

; walk: add every regular file below the folder os_path to [cur_list], recursively.
; Register allocation: r12 saved relw_len, r13 saved rel_len, r14 saved os_len, r15 the search
; handle (Windows) / DIR* (Linux).
%ifidn __OUTPUT_FORMAT__, win64
walk:
    FUNC_BEGIN FD_BYTES
    %define fd rsp + LOCALS             ; WIN32_FIND_DATAW
    mov  r12, [relw_len]
    mov  r13, [rel_len]
    mov  r14, [os_len]
    lea  rax, [os_path]                 ; search pattern: <folder>\*
    mov  dword [rax + r14 * 2], '\' | ('*' << 16)
    mov  word [rax + r14 * 2 + 4], 0
    mov  ARG1, rax
    lea  ARG2, [fd]
    CCALL FindFirstFileW
    cmp  rax, -1                        ; INVALID_HANDLE_VALUE
    je   .cannot_open
    mov  r15, rax
.entry:
    lea  rsi, [fd + FD_NAME]            ; skip "." and ".."
    cmp  word [rsi], '.'
    jne  .real
    cmp  word [rsi + 2], 0
    je   .next
    cmp  word [rsi + 2], '.'
    jne  .real
    cmp  word [rsi + 4], 0
    je   .next
.real:
    call name_to_utf8
    call append_rel
    lea  rsi, [fd + FD_NAME]            ; os_path += "\" name, rel_w += ("\" unless empty) name
    lea  rdi, [os_path]
    mov  rcx, r14
    mov  word [rdi + rcx * 2], '\'
    inc  rcx
    lea  rdx, [rel_w]
    mov  r8, r12
    test r8, r8
    jz   .append
    mov  word [rdx + r8 * 2], '\'
    inc  r8
.append:
    movzx eax, word [rsi]
    mov  [rdi + rcx * 2], ax
    mov  [rdx + r8 * 2], ax
    test eax, eax
    jz   .appended
    add  rsi, 2
    inc  rcx
    inc  r8
    jmp  .append
.appended:
    mov  [os_len], rcx
    mov  [relw_len], r8
    test dword [fd + FD_ATTR], ATTR_DIR
    jz   .file
    test dword [fd + FD_ATTR], ATTR_LINK
    jnz  .leave
    call walk
    jmp  .leave
.file:
    call add_file
.leave:
    mov  [os_len], r14
    mov  [rel_len], r13
    mov  [relw_len], r12
    lea  rax, [rel_path]
    mov  byte [rax + r13], 0
    lea  rax, [rel_w]
    mov  word [rax + r12 * 2], 0
.next:
    mov  ARG1, r15
    lea  ARG2, [fd]
    CCALL FindNextFileW
    test eax, eax
    jnz  .entry
    mov  ARG1, r15
    CCALL FindClose
    %undef fd
    FUNC_END
.cannot_open:
    lea  ARG1, [err_open]
    call die

; name_to_utf8 - internal: convert the NUL-terminated UTF-16 string at rsi to UTF-8 in name_buf
; and set name_len. Surrogate pairs become one 4-byte sequence. Clobbers rax, rcx, rdx, rsi, rdi.
name_to_utf8:
    lea  rdi, [name_buf]
.unit:
    movzx eax, word [rsi]
    add  rsi, 2
    test eax, eax
    jz   .end
    cmp  eax, 0x80
    jb   .one
    cmp  eax, 0x800
    jb   .two
    mov  ecx, eax                       ; high surrogate followed by a low one?
    and  ecx, 0xFC00
    cmp  ecx, 0xD800
    jne  .three
    movzx edx, word [rsi]
    mov  ecx, edx
    and  ecx, 0xFC00
    cmp  ecx, 0xDC00
    jne  .three
    add  rsi, 2
    sub  eax, 0xD800                    ; cp = 0x10000 + (hi - 0xD800) << 10 + (lo - 0xDC00)
    shl  eax, 10
    lea  eax, [rax + rdx - 0xDC00 + 0x10000]
    mov  ecx, eax                       ; 11110xxx 10xxxxxx 10xxxxxx 10xxxxxx
    shr  ecx, 18
    or   ecx, 0xF0
    mov  [rdi], cl
    mov  ecx, eax
    shr  ecx, 12
    and  ecx, 0x3F
    or   ecx, 0x80
    mov  [rdi + 1], cl
    mov  ecx, eax
    shr  ecx, 6
    and  ecx, 0x3F
    or   ecx, 0x80
    mov  [rdi + 2], cl
    and  eax, 0x3F
    or   eax, 0x80
    mov  [rdi + 3], al
    add  rdi, 4
    jmp  .unit
.three:                                 ; 1110xxxx 10xxxxxx 10xxxxxx
    mov  ecx, eax
    shr  ecx, 12
    or   ecx, 0xE0
    mov  [rdi], cl
    mov  ecx, eax
    shr  ecx, 6
    and  ecx, 0x3F
    or   ecx, 0x80
    mov  [rdi + 1], cl
    and  eax, 0x3F
    or   eax, 0x80
    mov  [rdi + 2], al
    add  rdi, 3
    jmp  .unit
.two:                                   ; 110xxxxx 10xxxxxx
    mov  ecx, eax
    shr  ecx, 6
    or   ecx, 0xC0
    mov  [rdi], cl
    and  eax, 0x3F
    or   eax, 0x80
    mov  [rdi + 1], al
    add  rdi, 2
    jmp  .unit
.one:
    mov  [rdi], al
    inc  rdi
    jmp  .unit
.end:
    lea  rax, [name_buf]
    sub  rdi, rax
    mov  [name_len], rdi
    ret

%else ; ---------------------------------------------------------------- Linux --------------

walk:
    FUNC_BEGIN STAT_BYTES
    %define st rsp + LOCALS             ; struct stat
    mov  r13, [rel_len]
    mov  r14, [os_len]
    lea  ARG1, [os_path]
    mov  byte [ARG1 + r14], 0
    CCALL opendir
    test rax, rax
    jz   .cannot_open
    mov  r15, rax
.entry:
    mov  ARG1, r15
    CCALL readdir
    test rax, rax
    jz   .end_of_dir
    lea  rsi, [rax + DIRENT_NAME]       ; skip "." and ".."
    cmp  byte [rsi], '.'
    jne  .real
    cmp  byte [rsi + 1], 0
    je   .entry
    cmp  byte [rsi + 1], '.'
    jne  .real
    cmp  byte [rsi + 2], 0
    je   .entry
.real:
    lea  rdi, [name_buf]                ; name -> name_buf, and os_path += "/" name
    lea  rdx, [os_path]
    mov  rcx, r14
    mov  byte [rdx + rcx], '/'
    inc  rcx
    xor  r8d, r8d
.copy_name:
    mov  al, [rsi + r8]
    mov  [rdi + r8], al
    mov  [rdx + rcx], al
    test al, al
    jz   .copied
    inc  r8
    inc  rcx
    jmp  .copy_name
.copied:
    mov  [name_len], r8
    mov  [os_len], rcx
    call append_rel
    lea  ARG1, [os_path]
    lea  ARG2, [st]
    CCALL lstat
    test eax, eax
    jnz  .cannot_open
    mov  eax, [st + ST_MODE]
    and  eax, S_IFMT
    cmp  eax, S_IFDIR
    jne  .not_dir
    call walk
    jmp  .leave
.not_dir:
    cmp  eax, S_IFREG
    jne  .leave
    call add_file
.leave:
    mov  [os_len], r14
    mov  [rel_len], r13
    lea  rax, [rel_path]
    mov  byte [rax + r13], 0
    jmp  .entry
.end_of_dir:
    mov  ARG1, r15
    CCALL closedir
    %undef st
    FUNC_END
.cannot_open:
    lea  ARG1, [err_open]
    call die
%endif

; ---- sorting, copying, output -----------------------------------------------------------------

; cmp_records(ARG1, ARG2 = records) -> eax < 0, 0, > 0 by the path bytes (unsigned).
; qsort's comparator; a leaf that only touches registers volatile in both ABIs.
cmp_records:
    mov  rax, [ARG1 + R_PATH]
    mov  rdx, [ARG2 + R_PATH]
.byte:
    movzx ecx, byte [rax]
    movzx r8d, byte [rdx]
    cmp  ecx, r8d
    jne  .differ
    test ecx, ecx
    jz   .equal
    inc  rax
    inc  rdx
    jmp  .byte
.differ:
    sub  ecx, r8d
    mov  eax, ecx
    ret
.equal:
    xor  eax, eax
    ret

; make_dir(ARG1 = OS path): create the folder; an existing one is fine.
make_dir:
    FUNC_BEGIN 0
%ifidn __OUTPUT_FORMAT__, win64
    xor  ARG2d, ARG2d
    CCALL CreateDirectoryW
%else
    mov  ARG2d, 0o777
    CCALL mkdir
%endif
    FUNC_END

; copy_file(ARG1 = source record): write its content to output-dir/<path>, creating folders.
; Register allocation: rbx record, r12 size, r13 cursor in out_path, r14 OS-relative path.
copy_file:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r14, [rbx + R_OSREL]
    mov  ARG1, [src_root]               ; source: <src_root> SEP <osrel>
    call set_root
    lea  rdi, [os_path]
    mov  rcx, [os_len]
    mov  rsi, r14
    call append_os
    lea  ARG1, [os_path]
    call read_whole
    mov  r12, rax
    add  [copied], rax
    mov  ARG1, [out_root]               ; destination: <out_root> SEP <osrel>, in out_path
    call set_root
    lea  rsi, [os_path]
    lea  rdi, [out_path]
    mov  rcx, [os_len]
%ifidn __OUTPUT_FORMAT__, win64
    rep  movsw
%else
    rep  movsb
%endif
    lea  rdi, [out_path]
    mov  rcx, [os_len]
    mov  r13, rcx                       ; the separator after the root
    mov  rsi, r14
    call append_os
.folder:                                ; create every folder on the way
    inc  r13
    lea  rax, [out_path]
%ifidn __OUTPUT_FORMAT__, win64
    movzx ecx, word [rax + r13 * 2]
%else
    movzx ecx, byte [rax + r13]
%endif
    test ecx, ecx
    jz   .write
    cmp  ecx, SEP
    jne  .folder
%ifidn __OUTPUT_FORMAT__, win64
    mov  word [rax + r13 * 2], 0
    lea  ARG1, [out_path]
    call make_dir
    lea  rax, [out_path]
    mov  word [rax + r13 * 2], SEP
%else
    mov  byte [rax + r13], 0
    lea  ARG1, [out_path]
    call make_dir
    lea  rax, [out_path]
    mov  byte [rax + r13], SEP
%endif
    jmp  .folder
.write:
    lea  ARG1, [out_path]
    lea  ARG2, [mode_wb]
    CCALL FOPEN
    test rax, rax
    jz   .fail
    mov  r13, rax
    mov  ARG1, [file_buf]
    mov  ARG2d, 1
    mov  ARG3, r12
    mov  ARG4, r13
    CCALL fwrite
    mov  ARG1, r13
    CCALL fclose
    FUNC_END
.fail:
    lea  ARG1, [err_file]
    call die

; append_os - internal: rdi = OS path buffer, rcx = its length; appends SEP and the
; NUL-terminated OS string at rsi. Clobbers rax, rcx, rsi.
append_os:
%ifidn __OUTPUT_FORMAT__, win64
    mov  word [rdi + rcx * 2], SEP
    inc  rcx
.char:
    movzx eax, word [rsi]
    mov  [rdi + rcx * 2], ax
    add  rsi, 2
    inc  rcx
    test eax, eax
    jnz  .char
%else
    mov  byte [rdi + rcx], SEP
    inc  rcx
.char:
    movzx eax, byte [rsi]
    mov  [rdi + rcx], al
    inc  rsi
    inc  rcx
    test eax, eax
    jnz  .char
%endif
    ret

; add_plan(ARG1d = kind, ARG2 = record): append a plan entry and count it.
add_plan:
    mov  rax, [n_plan]
    shl  rax, 4
    add  rax, [plan]
    mov  [rax + P_KIND], ARG1
    mov  [rax + P_REC], ARG2
    inc  qword [n_plan]
    lea  rax, [n_count]
    inc  qword [rax + ARG1 * 8]
    ret

; ---- main -------------------------------------------------------------------------------------

; Register allocation in the merge: r12 source index, r13 destination index, r14/r15 the current
; source/destination records, rbx the end flags.
main:
    FUNC_BEGIN 16
%ifidn __OUTPUT_FORMAT__, win64
    CCALL GetCommandLineW               ; the wide argv
    mov  ARG1, rax
    lea  ARG2, [rsp + LOCALS]
    CCALL CommandLineToArgvW
    cmp  dword [rsp + LOCALS], 4
    jl   .usage
%else
    cmp  ARG1d, 4
    jl   .usage
    mov  rax, ARG2
%endif
    mov  rcx, [rax + 8]
    mov  [src_root], rcx
    mov  rcx, [rax + 16]
    mov  [dst_root], rcx
    mov  rcx, [rax + 24]
    mov  [out_root], rcx

    lea  rax, [src_list]                ; walk and sort both trees
    mov  [cur_list], rax
    mov  ARG1, [src_root]
    call set_root
    call walk
    lea  rax, [dst_list]
    mov  [cur_list], rax
    mov  ARG1, [dst_root]
    call set_root
    call walk
    mov  ARG1, [src_list + L_PTR]
    mov  ARG2, [src_list + L_N]
    mov  ARG3d, R_SIZE
    lea  ARG4, [cmp_records]
    CCALL qsort
    mov  ARG1, [dst_list + L_PTR]
    mov  ARG2, [dst_list + L_N]
    mov  ARG3d, R_SIZE
    lea  ARG4, [cmp_records]
    CCALL qsort

    mov  ARG1, [out_root]               ; output-dir exists even if nothing is copied
    call make_dir
    xor  ARG1d, ARG1d
    mov  rax, [src_list + L_N]
    add  rax, [dst_list + L_N]
    shl  rax, 4
    lea  ARG2, [rax + 16]
    call xrealloc
    mov  [plan], rax

    xor  r12d, r12d
    xor  r13d, r13d
.merge:
    imul r14, r12, R_SIZE
    add  r14, [src_list + L_PTR]
    imul r15, r13, R_SIZE
    add  r15, [dst_list + L_PTR]
    cmp  r12, [src_list + L_N]
    jae  .source_done
    cmp  r13, [dst_list + L_N]
    jae  .copy
    mov  ARG1, r14
    mov  ARG2, r15
    call cmp_records
    test eax, eax
    js   .copy                          ; only in the source
    jnz  .delete                        ; only in the destination
    inc  r13                            ; in both: compare the digests
    mov  rax, [r14 + R_HASH]
    cmp  rax, [r15 + R_HASH]
    jne  .copy
    mov  rax, [r14 + R_HASH + 8]
    cmp  rax, [r15 + R_HASH + 8]
    jne  .copy
    mov  rax, [r14 + R_HASH + 16]
    cmp  rax, [r15 + R_HASH + 16]
    jne  .copy
    mov  rax, [r14 + R_HASH + 24]
    cmp  rax, [r15 + R_HASH + 24]
    jne  .copy
    mov  ARG1d, K_SAME
    mov  ARG2, r14
    call add_plan
    inc  r12
    jmp  .merge
.copy:
    mov  ARG1d, K_COPY
    mov  ARG2, r14
    call add_plan
    mov  ARG1, r14
    call copy_file
    inc  r12
    jmp  .merge
.source_done:
    cmp  r13, [dst_list + L_N]
    jae  .report
.delete:
    mov  ARG1d, K_DELETE
    mov  ARG2, r15
    call add_plan
    inc  r13
    jmp  .merge

.report:
    lea  ARG1, [fmt_files]
    mov  ARG2, [src_list + L_N]
    mov  ARG3, [dst_list + L_N]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_plan]
    mov  ARG2, [n_count + K_COPY * 8]
    mov  ARG3, [n_count + K_DELETE * 8]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_same]
    mov  ARG2, [n_count + K_SAME * 8]
    mov  ARG3, [copied]
    xor  eax, eax
    CCALL printf
    xor  r12d, r12d                     ; the plan lines
.line:
    cmp  r12, [n_plan]
    jae  .done
    mov  rbx, r12
    shl  rbx, 4
    add  rbx, [plan]
    mov  r13, [rbx + P_REC]
    lea  rsi, [r13 + R_HASH]            ; the digest in hex
    lea  rdi, [hex_buf]
    lea  r8, [hex_digits]
    mov  ecx, 32
.hex:
    movzx eax, byte [rsi]
    mov  edx, eax
    shr  eax, 4
    and  edx, 15
    movzx eax, byte [r8 + rax]
    mov  [rdi], al
    movzx edx, byte [r8 + rdx]
    mov  [rdi + 1], dl
    add  rdi, 2
    inc  rsi
    dec  ecx
    jnz  .hex
    mov  byte [rdi], 0
    mov  rax, [rbx + P_KIND]
    lea  r10, [kind_names]
    lea  ARG2, [r10 + rax * 8]
    mov  ARG3, [r13 + R_PATH]
    lea  ARG4, [hex_buf]
    lea  ARG1, [fmt_line]
    xor  eax, eax
    CCALL printf
    inc  r12
    jmp  .line
.done:
    xor  eax, eax
    FUNC_END
.usage:
    lea  ARG1, [err_usage]
    call die
