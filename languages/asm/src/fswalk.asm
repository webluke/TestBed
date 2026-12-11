; Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
;
; Approach:
;   * Assembly has no directory API, so - as the spec allows - the operating system's is used:
;       Windows: FindFirstFileW / FindNextFileW / FindClose (the Unicode "W" API; the root path
;                comes from GetCommandLineW + CommandLineToArgvW, because the C runtime's
;                argv is in the ANSI code page). WIN32_FIND_DATAW already carries the size and
;                the attributes, so no extra call per entry is needed.
;       Linux:   opendir / readdir / closedir from the C library, plus lstat per entry for the
;                type and size (lstat does not follow symbolic links).
;   * `walk` recurses once per folder. It keeps two path buffers: the OS path of the folder
;     (UTF-16 on Windows, UTF-8 on Linux) and the path relative to the root in UTF-8 with '/'
;     separators (for `largest`). Each entry's name is appended and removed again afterwards.
;   * On Windows each name is converted UTF-16 -> UTF-8 by hand (surrogate pairs included), so
;     everything after that is shared: a name is non-ASCII if any byte is >= 0x80; the
;     extension is the text after the last '.', unless that dot is the first or last character,
;     lower-cased (ASCII letters; the extensions in the data are ASCII).
;   * Bytes per extension live in an open-addressing hash table (FNV-1a, linear probing,
;     doubled when half full); a new key is copied out of the transient name buffer. The
;     entries are then insertion-sorted (bytes descending, extension ascending) and the first
;     10 printed.
;
; Assembly notes: printf/malloc/calloc/free come from the C runtime as in the other tasks.
; Windows needs shell32 for CommandLineToArgvW, which MinGW's gcc links by default.

%include "abi.inc"

CEXTERN printf, malloc, calloc, free, fputs, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif

%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN GetCommandLineW, CommandLineToArgvW, FindFirstFileW, FindNextFileW, FindClose
    FD_ATTR     equ 0                   ; WIN32_FIND_DATAW: dwFileAttributes
    FD_SIZE_HI  equ 28                  ;                   nFileSizeHigh
    FD_SIZE_LO  equ 32                  ;                   nFileSizeLow
    FD_NAME     equ 44                  ;                   cFileName (WCHAR[260])
    FD_BYTES    equ 608                 ; sizeof (592) rounded up to 16
    ATTR_DIR    equ 0x10
    ATTR_LINK   equ 0x400               ; reparse point: a link, not followed
%else
    CEXTERN opendir, readdir, closedir, lstat
    DIRENT_NAME equ 19                  ; struct dirent (glibc x86-64): d_name
    ST_MODE     equ 24                  ; struct stat (x86-64): st_mode
    ST_SIZE     equ 48                  ;                       st_size
    STAT_BYTES  equ 144
    S_IFMT      equ 0xF000
    S_IFDIR     equ 0x4000
%endif

FNV_OFFSET equ 2166136261
FNV_PRIME  equ 16777619
PATH_MAX_W equ 32768                    ; path buffer sizes (characters)
TOP_EXT    equ 10

; Extension table entry (32 bytes; ptr = 0 marks an empty slot)
E_PTR   equ 0                           ; qword: key text
E_LEN   equ 8                           ; dword: key length
E_HASH  equ 12                          ; dword: FNV-1a hash
E_COUNT equ 16                          ; qword: files
E_BYTES equ 24                          ; qword: total bytes
E_SHIFT equ 5

section RODATA
fmt_dirs:    db "dirs=%lld", 10, 0
fmt_files:   db "files=%lld", 10, 0
fmt_bytes:   db "bytes=%lld", 10, 0
fmt_empty:   db "empty_dirs=%lld", 10, 0
fmt_nonasc:  db "non_ascii=%lld", 10, 0
fmt_depth:   db "max_depth=%lld", 10, 0
fmt_largest: db "largest=%s %lld", 10, 0
fmt_ext:     db "ext=%.*s ", 0
fmt_ext2:    db "%lld %lld", 10, 0
no_ext:      db "(none)"
err_open:    db "fswalk: cannot open a directory", 10, 0
err_usage:   db "fswalk: usage: fswalk <root>", 10, 0

section .bss
alignb 8
n_dirs:      resq 1
n_files:     resq 1
n_bytes:     resq 1
n_empty:     resq 1
n_nonascii:  resq 1
max_depth:   resq 1
largest_sz:  resq 1
rel_len:     resq 1                     ; relative path (UTF-8, '/' separators, NUL-terminated)
name_len:    resq 1                     ; current entry name in UTF-8
os_len:      resq 1                     ; OS path length in characters
ext_base:    resq 1                     ; extension hash table: entries, mask, used
ext_mask:    resq 1
ext_used:    resq 1
rel_path:    resb PATH_MAX_W * 3
largest:     resb PATH_MAX_W * 3
name_buf:    resb 1024
%ifidn __OUTPUT_FORMAT__, win64
alignb 2
os_path:     resw PATH_MAX_W            ; UTF-16
%else
os_path:     resb PATH_MAX_W            ; UTF-8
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

; Register allocation in main: rbx argc, r12 argv; later r12 the sorted extension array, r13
; its length, r14 index, r15 entry, rbx insertion position.
main:
    FUNC_BEGIN 16
    mov  rbx, ARG1                      ; argc, argv (the C runtime's; used on Linux)
    mov  r12, ARG2
    mov  qword [largest_sz], -1
    mov  ARG1d, 64                      ; extension table: 64 slots to start
    mov  ARG2d, 1 << E_SHIFT
    CCALL calloc
    mov  [ext_base], rax
    mov  qword [ext_mask], 63

%ifidn __OUTPUT_FORMAT__, win64
    ; ---- root path: the wide argv[1] ------------------------------------------------------
    CCALL GetCommandLineW
    mov  ARG1, rax
    lea  ARG2, [rsp + LOCALS]           ; &argc
    CCALL CommandLineToArgvW
    lea  ARG1, [err_usage]
    cmp  dword [rsp + LOCALS], 2
    jl   .die
    mov  rsi, [rax + 8]                 ; argv[1]
    lea  rdi, [os_path]
    xor  ecx, ecx
.copy_root:
    movzx eax, word [rsi + rcx * 2]
    mov  [rdi + rcx * 2], ax
    test eax, eax
    jz   .root_copied
    inc  ecx
    jmp  .copy_root
.root_copied:                           ; drop trailing separators ("C:\" -> "C:", "a/" -> "a")
    cmp  ecx, 1
    jbe  .root_done
    movzx eax, word [rdi + rcx * 2 - 2]
    cmp  eax, '\'
    je   .strip
    cmp  eax, '/'
    jne  .root_done
.strip:
    dec  ecx
    jmp  .root_copied
.root_done:
    mov  [os_len], rcx
%else
    lea  ARG1, [err_usage]
    cmp  ebx, 2                         ; argc
    jl   .die
    mov  rsi, [r12 + 8]                 ; argv[1]
    lea  rdi, [os_path]
    xor  ecx, ecx
.copy_root:
    mov  al, [rsi + rcx]
    mov  [rdi + rcx], al
    test al, al
    jz   .root_copied
    inc  ecx
    jmp  .copy_root
.root_copied:
    cmp  ecx, 1
    jbe  .root_done
    cmp  byte [rdi + rcx - 1], '/'
    jne  .root_done
    dec  ecx
    jmp  .root_copied
.root_done:
    mov  [os_len], rcx
%endif

    mov  qword [rel_len], 0
    mov  ARG1d, 1                       ; entries directly inside the root have depth 1
    call walk

    ; ---- totals --------------------------------------------------------------------------
    PRINT_INT fmt_dirs, [n_dirs]
    PRINT_INT fmt_files, [n_files]
    PRINT_INT fmt_bytes, [n_bytes]
    PRINT_INT fmt_empty, [n_empty]
    PRINT_INT fmt_nonasc, [n_nonascii]
    PRINT_INT fmt_depth, [max_depth]
    cmp  qword [largest_sz], 0
    jl   .extensions
    lea  ARG1, [fmt_largest]
    lea  ARG2, [largest]
    mov  ARG3, [largest_sz]
    xor  eax, eax
    CCALL printf

    ; ---- extensions: collect, sort (bytes desc, name asc), print the first 10 -------------
.extensions:
    mov  ARG1, [ext_used]
    lea  ARG1, [ARG1 * 8 + 8]
    CCALL malloc
    mov  r12, rax
    xor  r13d, r13d
    mov  r14, [ext_base]
    mov  r15, [ext_mask]
    inc  r15
    shl  r15, E_SHIFT
    add  r15, r14
.collect:
    cmp  r14, r15
    jae  .print_ext
    cmp  qword [r14 + E_PTR], 0
    je   .collect_next
    mov  rbx, r13                       ; insertion position
.shift:
    test rbx, rbx
    jz   .put
    mov  ARG1, r14
    mov  ARG2, [r12 + rbx * 8 - 8]
    call ext_before
    test eax, eax
    jz   .put
    mov  rax, [r12 + rbx * 8 - 8]
    mov  [r12 + rbx * 8], rax
    dec  rbx
    jmp  .shift
.put:
    mov  [r12 + rbx * 8], r14
    inc  r13
.collect_next:
    add  r14, 1 << E_SHIFT
    jmp  .collect
.print_ext:
    cmp  r13, TOP_EXT
    jbe  .count_ok
    mov  r13d, TOP_EXT
.count_ok:
    xor  r14d, r14d
.ext_line:
    cmp  r14, r13
    jae  .done
    mov  r15, [r12 + r14 * 8]
    lea  ARG1, [fmt_ext]
    mov  ARG2d, [r15 + E_LEN]
    mov  ARG3, [r15 + E_PTR]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_ext2]
    mov  ARG2, [r15 + E_COUNT]
    mov  ARG3, [r15 + E_BYTES]
    xor  eax, eax
    CCALL printf
    inc  r14
    jmp  .ext_line
.done:
    xor  eax, eax
    FUNC_END
.die:
    call die

; walk(ARG1 = depth of the entries in this folder). The folder is os_path[0 .. os_len) and,
; relative to the root, rel_path[0 .. rel_len).
; Register allocation: rbx 1 once the folder has an entry, r12 depth, r13 saved rel_len,
; r14 saved os_len, r15 search handle (Windows) / DIR* (Linux).
%ifidn __OUTPUT_FORMAT__, win64
walk:
    FUNC_BEGIN FD_BYTES
    %define fd rsp + LOCALS             ; WIN32_FIND_DATAW
    mov  r12, ARG1
    xor  ebx, ebx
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
    mov  ebx, 1
    call name_to_utf8                   ; rsi = UTF-16 name -> name_buf / name_len
    call enter_entry                    ; counts depth/non-ASCII, appends to rel_path
    test dword [fd + FD_ATTR], ATTR_DIR
    jz   .file
    test dword [fd + FD_ATTR], ATTR_LINK
    jnz  .file
    inc  qword [n_dirs]                 ; folder: os_path += "\" name, recurse, restore
    lea  rdi, [os_path]
    mov  rcx, r14
    mov  word [rdi + rcx * 2], '\'
    inc  rcx
    lea  rsi, [fd + FD_NAME]
.append_name:
    movzx eax, word [rsi]
    mov  [rdi + rcx * 2], ax
    add  rsi, 2
    inc  rcx
    test eax, eax
    jnz  .append_name
    dec  rcx
    mov  [os_len], rcx
    lea  ARG1, [r12 + 1]
    call walk
    mov  [os_len], r14
    jmp  .leave_entry
.file:
    mov  eax, [fd + FD_SIZE_HI]
    shl  rax, 32
    mov  ecx, [fd + FD_SIZE_LO]
    or   rax, rcx
    mov  ARG1, rax
    call add_file
.leave_entry:
    mov  [rel_len], r13
    lea  rax, [rel_path]
    mov  byte [rax + r13], 0
.next:
    mov  ARG1, r15
    lea  ARG2, [fd]
    CCALL FindNextFileW
    test eax, eax
    jnz  .entry
    mov  ARG1, r15
    CCALL FindClose
    %undef fd
    jmp  walk_done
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
    mov  r12, ARG1
    xor  ebx, ebx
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
    mov  ebx, 1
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
    call enter_entry
    lea  ARG1, [os_path]
    lea  ARG2, [st]
    CCALL lstat
    test eax, eax
    jnz  .cannot_open
    mov  eax, [st + ST_MODE]
    and  eax, S_IFMT
    cmp  eax, S_IFDIR
    jne  .file
    inc  qword [n_dirs]
    lea  ARG1, [r12 + 1]
    call walk
    jmp  .leave_entry
.file:
    mov  ARG1, [st + ST_SIZE]
    call add_file
.leave_entry:
    mov  [os_len], r14
    mov  [rel_len], r13
    lea  rax, [rel_path]
    mov  byte [rax + r13], 0
    jmp  .entry
.end_of_dir:
    mov  ARG1, r15
    CCALL closedir
    %undef st
    jmp  walk_done
.cannot_open:
    lea  ARG1, [err_open]
    call die
%endif

; Shared tail of walk: a folder below the root with no entries is empty.
walk_done:
    test ebx, ebx
    jnz  .not_empty
    cmp  r12, 1
    je   .not_empty                     ; (that is the root itself)
    inc  qword [n_empty]
.not_empty:
    FUNC_END

; enter_entry - internal, for every file and folder: update max_depth (r12 = depth) and the
; non-ASCII count from name_buf, and append "/" name to rel_path. Clobbers rax, rcx, rdx, rsi,
; rdi.
enter_entry:
    cmp  r12, [max_depth]
    jbe  .depth_ok
    mov  [max_depth], r12
.depth_ok:
    lea  rsi, [name_buf]
    mov  rcx, [name_len]
    xor  edx, edx                       ; OR of all bytes: bit 7 set = non-ASCII
    lea  rdi, [rel_path]
    mov  rax, [rel_len]
    test rax, rax
    jz   .first
    mov  byte [rdi + rax], '/'
    inc  rax
.first:
    add  rdi, rax
    add  rax, rcx
    mov  [rel_len], rax
.copy:
    test rcx, rcx
    jz   .copied
    mov  al, [rsi]
    or   dl, al
    mov  [rdi], al
    inc  rsi
    inc  rdi
    dec  rcx
    jmp  .copy
.copied:
    mov  byte [rdi], 0
    test dl, 0x80
    jz   .ascii
    inc  qword [n_nonascii]
.ascii:
    ret

; add_file(ARG1 = size): count the file in name_buf whose relative path is in rel_path.
; Register allocation: rbx size, r12 extension start, r13 extension length.
add_file:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    inc  qword [n_files]
    add  [n_bytes], rbx
    cmp  rbx, [largest_sz]              ; strictly larger: keep the first of equal sizes
    jle  .not_largest
    mov  [largest_sz], rbx
    lea  rsi, [rel_path]
    lea  rdi, [largest]
    mov  rcx, [rel_len]
    inc  rcx                            ; with the NUL
    rep  movsb
.not_largest:
    ; extension: after the last '.', if that dot is neither the first nor the last character
    lea  rsi, [name_buf]
    mov  rcx, [name_len]
    lea  rdx, [rcx - 1]                 ; index of the last character
.find_dot:
    test rcx, rcx
    jz   .no_ext
    dec  rcx
    cmp  byte [rsi + rcx], '.'
    jne  .find_dot
    test rcx, rcx                       ; dot first ("".hidden") or last ("name.") -> none
    jz   .no_ext
    cmp  rcx, rdx
    je   .no_ext
    lea  r12, [rsi + rcx + 1]
    mov  r13, rdx
    sub  r13, rcx
    xor  ecx, ecx                       ; lower-case the ASCII letters in place
.lower:
    movzx eax, byte [r12 + rcx]
    lea  edx, [rax - 'A']
    cmp  edx, 25
    ja   .lowered
    or   eax, 0x20
    mov  [r12 + rcx], al
.lowered:
    inc  rcx
    cmp  rcx, r13
    jb   .lower
    jmp  .lookup
.no_ext:
    lea  r12, [no_ext]
    mov  r13d, 6
.lookup:
    mov  ARG1, r12
    mov  ARG2, r13
    call ext_find
    inc  qword [rax + E_COUNT]
    add  [rax + E_BYTES], rbx
    FUNC_END

; ext_find(ARG1 = key, ARG2 = length) -> rax = its entry, inserted (with a malloc'ed copy of
; the key) if new. The table doubles when it would be more than half full.
; Register allocation: r12 key, r13 length, r14d hash, r15 entry.
ext_find:
    FUNC_BEGIN 0
    mov  r12, ARG1
    mov  r13, ARG2
    mov  r14d, FNV_OFFSET
    xor  ecx, ecx
.hash:
    cmp  rcx, r13
    jae  .hashed
    movzx eax, byte [r12 + rcx]
    xor  r14d, eax
    imul r14d, r14d, FNV_PRIME
    inc  rcx
    jmp  .hash
.hashed:
    call .probe
    cmp  qword [r15 + E_PTR], 0
    jne  .found
    mov  rax, [ext_used]                ; new key: grow first if 2 * (used + 1) > capacity
    lea  rax, [rax * 2 + 2]
    mov  rcx, [ext_mask]
    inc  rcx
    cmp  rax, rcx
    jbe  .insert
    call ext_grow
    call .probe
.insert:
    mov  ARG1, r13
    CCALL malloc
    mov  [r15 + E_PTR], rax
    mov  rdi, rax
    mov  rsi, r12
    mov  rcx, r13
    rep  movsb
    mov  [r15 + E_LEN], r13d
    mov  [r15 + E_HASH], r14d
    inc  qword [ext_used]
.found:
    mov  rax, r15
    FUNC_END

; (local) linear probing: r15 = the entry holding the key, or the empty entry where it goes.
.probe:
    mov  r8, [ext_base]
    mov  r9, [ext_mask]
    mov  r10d, r14d
.slot:
    and  r10, r9
    mov  r15, r10
    shl  r15, E_SHIFT
    add  r15, r8
    mov  rsi, [r15 + E_PTR]
    test rsi, rsi
    jz   .probe_done
    cmp  [r15 + E_HASH], r14d
    jne  .next_slot
    cmp  [r15 + E_LEN], r13d
    jne  .next_slot
    mov  rdi, r12
    mov  rcx, r13
    repe cmpsb
    je   .probe_done
.next_slot:
    inc  r10
    jmp  .slot
.probe_done:
    ret

; ext_grow: move every entry into a table twice the size.
; Register allocation: r12 old entries, r13 old end, r14 new entries, r15 new mask.
ext_grow:
    FUNC_BEGIN 0
    mov  r12, [ext_base]
    mov  r13, [ext_mask]
    inc  r13
    lea  r15, [r13 * 2 - 1]
    lea  ARG1, [r13 * 2]
    mov  ARG2d, 1 << E_SHIFT
    CCALL calloc
    mov  r14, rax
    shl  r13, E_SHIFT
    add  r13, r12
    mov  rsi, r12
.move:
    cmp  rsi, r13
    jae  .moved
    cmp  qword [rsi + E_PTR], 0
    je   .move_next
    mov  eax, [rsi + E_HASH]
.find_free:
    and  rax, r15
    mov  rdi, rax
    shl  rdi, E_SHIFT
    add  rdi, r14
    cmp  qword [rdi + E_PTR], 0
    je   .copy
    inc  rax
    jmp  .find_free
.copy:
    mov  ecx, 1 << E_SHIFT
    push rsi
    rep  movsb
    pop  rsi
.move_next:
    add  rsi, 1 << E_SHIFT
    jmp  .move
.moved:
    mov  ARG1, r12
    CCALL free
    mov  [ext_base], r14
    mov  [ext_mask], r15
    FUNC_END

; ext_before - internal: eax = 1 if entry ARG1 sorts before entry ARG2: more bytes first, then
; the extension in byte order (a prefix first). Clobbers rcx, rdx, rsi, rdi, r8, r9, r10.
ext_before:
    mov  r9, ARG1                       ; (the ARG registers overlap rsi/rdi/rcx/rdx)
    mov  r10, ARG2
    xor  eax, eax
    mov  rcx, [r9 + E_BYTES]
    cmp  rcx, [r10 + E_BYTES]
    jg   .yes
    jl   .ret
    mov  rsi, [r9 + E_PTR]
    mov  edx, [r9 + E_LEN]
    mov  rdi, [r10 + E_PTR]
    mov  r8d, [r10 + E_LEN]
    mov  ecx, edx
    cmp  ecx, r8d
    cmova ecx, r8d
    test ecx, ecx
    jz   .by_length
    repe cmpsb
    je   .by_length
    setb al
    ret
.by_length:
    cmp  edx, r8d
    setb al
    ret
.yes:
    mov  eax, 1
.ret:
    ret
