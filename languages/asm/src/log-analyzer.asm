; Task: log-analyzer - web access log analysis (combined log format plus a response time).
;
; Approach:
;   * Assembly has no regular expressions, so - as the spec allows - every line is checked by a
;     hand-written left-to-right parser that accepts exactly what the spec's expression accepts
;     (the same parser as the C version): every part of the expression ends at a fixed character
;     (space, quote, bracket), so no backtracking is needed. A month that is not a real month
;     name also makes the line malformed.
;   * The file is streamed with fread in 1 MiB blocks; the unfinished last line moves to the front
;     of the buffer, which doubles if a single line is longer than it.
;   * Client IPs, URLs (target up to the first '?') and hours ("YYYY-MM-DDTHH") are interned in
;     open-addressing hash tables (FNV-1a, linear probing, doubled at half load) that keep a
;     malloc'ed NUL-terminated copy of each key and number the keys 0, 1, 2, ...
;   * Each URL keeps a growing array of response times; for URLs with at least 20 requests the
;     array is heapsorted and the nearest-rank p95 is element ceil(0.95 n) - 1.
;   * The hours are put in order by an insertion sort of their keys (a few hundred, fixed width);
;     both top-10 lists come from one pass over the URLs with a bounded insertion sort.
;
; Assembly notes: the C runtime provides fopen/fread/fclose, malloc/calloc/realloc/free and printf;
; parsing, hashing, sorting and selection are written here.

%include "abi.inc"

CEXTERN fopen, fread, fclose, malloc, calloc, realloc, free, printf, fputs, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif

BLOCK     equ 1 << 20
FNV_OFF   equ 2166136261
FNV_PRIME equ 16777619

; Hash table header: { entries, mask (capacity - 1), used }
T_BASE  equ 0
T_MASK  equ 8
T_USED  equ 16
; Entry (32 bytes; ptr = 0 marks an empty slot)
E_PTR   equ 0                           ; qword: NUL-terminated copy of the key
E_LEN   equ 8                           ; qword: key length
E_ID    equ 16                          ; dword: id (order of first appearance)
E_HASH  equ 20                          ; dword: FNV-1a hash
E_SIZE  equ 32

; Per-URL record (48 bytes), indexed by URL id
U_TIMES equ 0                           ; qword: int64 array of response times
U_N     equ 8                           ; qword
U_CAP   equ 16                          ; qword
U_P95   equ 24                          ; qword
U_KEY   equ 32                          ; qword: the URL (the table's copy)
U_SIZE  equ 48

section RODATA
mode_rb:    db "rb", 0
months:     db "JanFebMarAprMayJunJulAugSepOctNovDec"
http_lit:   db "HTTP/"
fmt_head:   db "lines=%lld", 10, "requests=%lld", 10, "malformed=%lld", 10, 0
fmt_ips:    db "unique_ips=%lld", 10, "bytes=%lld", 10, 0
fmt_status: db "status %lldxx %lld ", 0
fmt_pct:    db "%lld.%02lld", 10, 0
fmt_hour:   db "hour %s %lld", 10, 0
fmt_count:  db "top_count %lld %lld %s", 10, 0
fmt_p95a:   db "top_p95 %lld %lld ", 0
fmt_p95b:   db "%lld %s", 10, 0
err_open:   db "log-analyzer: cannot open the log", 10, 0
err_mem:    db "log-analyzer: out of memory", 10, 0
err_usage:  db "usage: log-analyzer access.log", 10, 0

section .bss
alignb 8
ips:        resq 3                      ; hash tables
urls:       resq 3
hours:      resq 3
url_data:   resq 1                      ; U_SIZE records
url_cap:    resq 1
hour_counts: resq 1                     ; int64 per hour id
hour_cap:   resq 1
n_lines:    resq 1
n_malformed: resq 1
total_bytes: resq 1
status:     resq 6                      ; per class 1..5
; the parsed line
e_ip:       resq 1
e_iplen:    resq 1
e_target:   resq 1
e_tlen:     resq 1
e_class:    resq 1
e_bytes:    resq 1
e_us:       resq 1
e_hour:     resb 16                     ; "YYYY-MM-DDTHH"
top:        resq 10                     ; URL ids of a top-10 list
n_top:      resq 1
hour_keys:  resq 1                      ; sorted key pointers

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

; table_init(ARG1 = table header): 1024 empty entries.
table_init:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  ARG1d, 1024
    mov  ARG2d, E_SIZE
    CCALL calloc
    test rax, rax
    jz   .fail
    mov  [rbx + T_BASE], rax
    mov  qword [rbx + T_MASK], 1023
    mov  qword [rbx + T_USED], 0
    FUNC_END
.fail:
    lea  ARG1, [err_mem]
    call die

; fnv1a: rsi = key, rcx = length -> eax = hash. Leaf; clobbers rax, rdx, r9.
fnv1a:
    mov  eax, FNV_OFF
    xor  r9d, r9d
.byte:
    cmp  r9, rcx
    jae  .done
    movzx edx, byte [rsi + r9]
    xor  eax, edx
    imul eax, eax, FNV_PRIME
    inc  r9
    jmp  .byte
.done:
    ret

; find_slot: r10 = entries, r11 = mask, rsi = key, rcx = length, eax = hash.
; Returns rdx = pointer to the entry with that key or to the empty entry where it belongs.
; Leaf; clobbers rax, rdx, r8, r9 (rsi, rcx preserved).
find_slot:
    mov  r8d, eax
.probe:
    and  r8, r11
    mov  rdx, r8
    shl  rdx, 5                         ; * E_SIZE
    add  rdx, r10
    mov  r9, [rdx + E_PTR]
    test r9, r9
    jz   .done
    cmp  [rdx + E_LEN], rcx
    jne  .next
    ; compare the bytes
    xor  eax, eax
.cmp:
    cmp  rax, rcx
    jae  .done                          ; equal
    push rcx
    movzx ecx, byte [rsi + rax]
    cmp  cl, [r9 + rax]
    pop  rcx
    jne  .next
    inc  rax
    jmp  .cmp
.next:
    inc  r8
    jmp  .probe
.done:
    ret

; intern(ARG1 = table, ARG2 = key, ARG3 = length) -> eax = id, edx = 1 if the key is new.
; Register allocation: rbx table, r12 key, r13 length, r14 hash, r15 entry.
intern:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12, ARG2
    mov  r13, ARG3
    mov  rsi, r12
    mov  rcx, r13
    call fnv1a
    mov  r14d, eax
.lookup:
    mov  r10, [rbx + T_BASE]
    mov  r11, [rbx + T_MASK]
    mov  rsi, r12
    mov  rcx, r13
    mov  eax, r14d
    call find_slot
    mov  r15, rdx
    cmp  qword [r15 + E_PTR], 0
    je   .insert
    mov  eax, [r15 + E_ID]
    xor  edx, edx
    FUNC_END
.insert:
    mov  rax, [rbx + T_USED]
    lea  rax, [rax * 2 + 2]
    mov  rcx, [rbx + T_MASK]
    inc  rcx
    cmp  rax, rcx
    jbe  .store
    ; grow: twice the entries, every key re-inserted by its stored hash
    lea  ARG1, [rcx * 2]
    mov  ARG2d, E_SIZE
    CCALL calloc
    test rax, rax
    jz   .nomem
    mov  r15, rax                       ; new entries
    mov  r10, [rbx + T_BASE]            ; old entries
    mov  rcx, [rbx + T_MASK]
    inc  rcx
    shl  rcx, 5
    add  rcx, r10                       ; end of the old entries
    mov  r11, [rbx + T_MASK]
    lea  r11, [r11 * 2 + 1]             ; new mask
.move:
    cmp  r10, rcx
    jae  .moved
    cmp  qword [r10 + E_PTR], 0
    je   .move_next
    mov  r8d, [r10 + E_HASH]
.move_probe:
    and  r8, r11
    mov  rdx, r8
    shl  rdx, 5
    add  rdx, r15
    cmp  qword [rdx + E_PTR], 0
    je   .move_put
    inc  r8
    jmp  .move_probe
.move_put:
    movdqu xmm0, [r10]
    movdqu [rdx], xmm0
    movdqu xmm0, [r10 + 16]
    movdqu [rdx + 16], xmm0
.move_next:
    add  r10, E_SIZE
    jmp  .move
.moved:
    mov  [rbx + T_MASK], r11
    mov  ARG1, [rbx + T_BASE]
    mov  [rbx + T_BASE], r15
    CCALL free
    jmp  .lookup
.store:
    lea  ARG1, [r13 + 1]
    CCALL malloc
    test rax, rax
    jz   .nomem
    mov  rdi, rax
    mov  rsi, r12
    mov  rcx, r13
    rep  movsb
    mov  byte [rdi], 0
    mov  [r15 + E_PTR], rax
    mov  [r15 + E_LEN], r13
    mov  [r15 + E_HASH], r14d
    mov  rax, [rbx + T_USED]
    mov  [r15 + E_ID], eax
    inc  qword [rbx + T_USED]
    mov  edx, 1
    FUNC_END
.nomem:
    lea  ARG1, [err_mem]
    call die

; ---- the line parser ----------------------------------------------------------------------------
; parse_line: rsi = line start, r8 = line end (the '\n' or the end of the data). Returns eax = 1
; and fills e_* if the line is well-formed, else eax = 0. Leaf; clobbers rax, rcx, rdx, rsi,
; r9, r10, r11.

%macro LIT 1                             ; the literal character %1
    cmp  rsi, r8
    jae  .bad
    cmp  byte [rsi], %1
    jne  .bad
    inc  rsi
%endmacro

%macro DIGITS 1                          ; 1..%1 digits
    xor  ecx, ecx
%%next:
    cmp  ecx, %1
    jae  %%done
    cmp  rsi, r8
    jae  %%done
    movzx eax, byte [rsi]
    sub  eax, '0'
    cmp  eax, 9
    ja   %%done
    inc  rsi
    inc  ecx
    jmp  %%next
%%done:
    test ecx, ecx
    jz   .bad
%endmacro

%macro EXACT 1                           ; exactly %1 digits
    mov  rax, r8
    sub  rax, rsi
    cmp  rax, %1
    jl   .bad
    %assign i 0
    %rep %1
        movzx eax, byte [rsi + i]
        sub  eax, '0'
        cmp  eax, 9
        ja   .bad
        %assign i i + 1
    %endrep
    add  rsi, %1
%endmacro

%macro NON_SPACE 0                       ; one or more characters up to the next space
    mov  rcx, rsi
%%next:
    cmp  rsi, r8
    jae  %%done
    cmp  byte [rsi], ' '
    je   %%done
    inc  rsi
    jmp  %%next
%%done:
    cmp  rsi, rcx
    je   .bad
%endmacro

%macro NUMBER 0                          ; one or more digits -> rax
    xor  eax, eax
    mov  rcx, rsi
%%next:
    cmp  rsi, r8
    jae  %%done
    movzx edx, byte [rsi]
    sub  edx, '0'
    cmp  edx, 9
    ja   %%done
    imul rax, rax, 10
    add  rax, rdx
    inc  rsi
    jmp  %%next
%%done:
    cmp  rsi, rcx
    je   .bad
%endmacro

%macro QUOTED 0                          ; space, '"', anything but '"', '"'
    LIT ' '
    LIT '"'
%%next:
    cmp  rsi, r8
    jae  .bad
    cmp  byte [rsi], '"'
    je   %%closed
    inc  rsi
    jmp  %%next
%%closed:
    inc  rsi
%endmacro

parse_line:
    ; client IP: \d{1,3}(\.\d{1,3}){3}
    mov  [e_ip], rsi
    DIGITS 3
    %rep 3
        LIT '.'
        DIGITS 3
    %endrep
    mov  rax, rsi
    sub  rax, [e_ip]
    mov  [e_iplen], rax
    ; " - " user " ["
    LIT ' '
    LIT '-'
    LIT ' '
    NON_SPACE
    LIT ' '
    LIT '['
    ; DD/Mon/YYYY:HH:MM:SS zone]
    mov  r9, rsi                        ; DD
    EXACT 2
    LIT '/'
    mov  r10, rsi                       ; Mon
    mov  rax, r8
    sub  rax, rsi
    cmp  rax, 3
    jl   .bad
    movzx eax, byte [rsi]
    sub  eax, 'A'
    cmp  eax, 25
    ja   .bad
    movzx eax, byte [rsi + 1]
    sub  eax, 'a'
    cmp  eax, 25
    ja   .bad
    movzx eax, byte [rsi + 2]
    sub  eax, 'a'
    cmp  eax, 25
    ja   .bad
    add  rsi, 3
    LIT '/'
    mov  r11, rsi                       ; YYYY
    EXACT 4
    LIT ':'
    mov  rdx, rsi                       ; HH (rdx survives EXACT and LIT)
    EXACT 2
    LIT ':'
    EXACT 2
    LIT ':'
    EXACT 2
    LIT ' '
    cmp  rsi, r8
    jae  .bad
    cmp  byte [rsi], '+'
    je   .zone_sign
    cmp  byte [rsi], '-'
    jne  .bad
.zone_sign:
    inc  rsi
    EXACT 4
    LIT ']'
    ; the hour key "YYYY-MM-DDTHH" (the month is filled in below)
    mov  eax, [r11]
    mov  [e_hour], eax
    mov  byte [e_hour + 4], '-'
    mov  byte [e_hour + 7], '-'
    mov  ax, [r9]
    mov  [e_hour + 8], ax
    mov  byte [e_hour + 10], 'T'
    mov  ax, [rdx]
    mov  [e_hour + 11], ax
    mov  byte [e_hour + 13], 0
    ; "METHOD target HTTP/d.d"
    LIT ' '
    LIT '"'
    mov  rcx, rsi
.method:
    cmp  rsi, r8
    jae  .method_end
    movzx eax, byte [rsi]
    sub  eax, 'A'
    cmp  eax, 25
    ja   .method_end
    inc  rsi
    jmp  .method
.method_end:
    cmp  rsi, rcx
    je   .bad
    LIT ' '
    mov  [e_target], rsi
    NON_SPACE
    mov  rax, rsi
    sub  rax, [e_target]
    mov  [e_tlen], rax
    LIT ' '
    mov  rax, r8
    sub  rax, rsi
    cmp  rax, 5
    jl   .bad
    mov  eax, [rsi]
    cmp  eax, [http_lit]
    jne  .bad
    cmp  byte [rsi + 4], '/'
    jne  .bad
    add  rsi, 5
    EXACT 1
    LIT '.'
    EXACT 1
    LIT '"'
    ; status [1-5]\d\d, then bytes \d+ or -
    LIT ' '
    cmp  rsi, r8
    jae  .bad
    movzx eax, byte [rsi]
    sub  eax, '1'
    cmp  eax, 4
    ja   .bad
    inc  eax
    mov  [e_class], rax
    inc  rsi
    EXACT 2
    LIT ' '
    cmp  rsi, r8
    jae  .bad
    cmp  byte [rsi], '-'
    jne  .bytes_number
    inc  rsi
    xor  eax, eax
    jmp  .bytes_done
.bytes_number:
    NUMBER
.bytes_done:
    mov  [e_bytes], rax
    ; "referer" "user agent": anything but '"'
    QUOTED
    QUOTED
    ; response time \d+ up to the end of the line
    LIT ' '
    NUMBER
    cmp  rsi, r8
    jne  .bad
    mov  [e_us], rax
    ; the month must be a real month name
    lea  r9, [months]
    xor  ecx, ecx
.month:
    mov  ax, [r9]
    cmp  ax, [r10]
    jne  .month_next
    mov  al, [r9 + 2]
    cmp  al, [r10 + 2]
    je   .month_found
.month_next:
    add  r9, 3
    inc  ecx
    cmp  ecx, 12
    jb   .month
    jmp  .bad
.month_found:
    inc  ecx                            ; 1..12
    mov  eax, ecx
    xor  edx, edx
    mov  ecx, 10
    div  ecx
    add  al, '0'
    add  dl, '0'
    mov  [e_hour + 5], al
    mov  [e_hour + 6], dl
    mov  eax, 1
    ret
.bad:
    xor  eax, eax
    ret

; ---- sorting and selection ----------------------------------------------------------------------

; heapsort_i64: rsi = array, rcx = n. Sorts ascending in place.
; Leaf; clobbers rax, rcx, rdx, r8, r9, r10, r11.
heapsort_i64:
    cmp  rcx, 2
    jb   .done
    mov  r11, rcx                       ; heap size
    mov  r10, rcx
    shr  r10, 1                         ; build: sift down n/2 - 1 .. 0
.build:
    dec  r10
    mov  r8, r10
    call .sift
    test r10, r10
    jnz  .build
.extract:                               ; move the max to the end, shrink, sift the root
    dec  r11
    mov  rax, [rsi]
    mov  rdx, [rsi + r11 * 8]
    mov  [rsi], rdx
    mov  [rsi + r11 * 8], rax
    xor  r8d, r8d
    call .sift
    cmp  r11, 1
    ja   .extract
.done:
    ret
; .sift: r8 = node, r11 = heap size. Clobbers rax, rdx, r8, r9.
.sift:
    lea  r9, [r8 * 2 + 1]               ; left child
    cmp  r9, r11
    jae  .sift_done
    lea  rax, [r9 + 1]
    cmp  rax, r11
    jae  .one_child
    mov  rdx, [rsi + rax * 8]
    cmp  rdx, [rsi + r9 * 8]
    jle  .one_child
    mov  r9, rax                        ; the larger child
.one_child:
    mov  rax, [rsi + r8 * 8]
    mov  rdx, [rsi + r9 * 8]
    cmp  rax, rdx
    jge  .sift_done
    mov  [rsi + r8 * 8], rdx
    mov  [rsi + r9 * 8], rax
    mov  r8, r9
    jmp  .sift
.sift_done:
    ret

; strcmp_lt: rsi, rdi = NUL-terminated strings. CF set if rsi < rdi (unsigned bytes).
; Leaf; clobbers rax, rdx, r9.
strcmp_lt:
    xor  r9d, r9d
.next:
    movzx eax, byte [rsi + r9]
    movzx edx, byte [rdi + r9]
    cmp  eax, edx
    jne  .differ
    test eax, eax
    jz   .equal
    inc  r9
    jmp  .next
.differ:
    ret                                 ; CF from the unsigned compare
.equal:
    clc
    ret

; url_better: r10 = URL record a, r11 = URL record b, ecx = field offset (U_N or U_P95).
; CF set if a ranks before b: a larger field, then the smaller URL. Leaf; clobbers rax, rdx,
; rsi, rdi, r9.
url_better:
    mov  rax, [r10 + rcx]
    cmp  rax, [r11 + rcx]
    jg   .yes
    jl   .no
    mov  rsi, [r10 + U_KEY]
    mov  rdi, [r11 + U_KEY]
    jmp  strcmp_lt
.yes:
    stc
    ret
.no:
    clc
    ret

; select_top: ecx = field (U_N or U_P95), r8 = minimum U_N to take part. Fills top/n_top with
; the best 10 URL ids by a bounded insertion sort. Leaf; clobbers rax, rdx, rsi, rdi, r9-r11,
; and uses rbx (saved here).
select_top:
    push rbx
    push r12
    push r13
    mov  qword [n_top], 0
    xor  ebx, ebx                       ; URL id
.url:
    cmp  rbx, [urls + T_USED]
    jae  .done
    imul r10, rbx, U_SIZE
    add  r10, [url_data]                ; r10 = candidate
    cmp  [r10 + U_N], r8
    jb   .next
    mov  r12, [n_top]                   ; insertion position
    cmp  r12, 10
    jb   .shift
    ; full: only if better than the last
    lea  rax, [top]
    imul r11, [rax + 9 * 8], U_SIZE
    add  r11, [url_data]
    call url_better
    jnc  .next
    mov  r12d, 9
    jmp  .shift
.shift:
    test r12, r12
    jz   .place
    lea  rax, [top]
    imul r11, [rax + r12 * 8 - 8], U_SIZE
    add  r11, [url_data]
    call url_better
    jnc  .place
    lea  rax, [top]
    mov  rdx, [rax + r12 * 8 - 8]
    mov  [rax + r12 * 8], rdx
    dec  r12
    jmp  .shift
.place:
    lea  rax, [top]
    mov  [rax + r12 * 8], rbx
    cmp  qword [n_top], 10
    jae  .next
    inc  qword [n_top]
.next:
    inc  rbx
    jmp  .url
.done:
    pop  r13
    pop  r12
    pop  rbx
    ret

; ---- main ---------------------------------------------------------------------------------------

; Register allocation in main:
;   reading: rbx FILE*, r12 buffer, r13 bytes in it, r14 capacity, r15 eof flag;
;   [rsp+LOCALS] line start, [rsp+LOCALS+8] line end, [rsp+LOCALS+16] end of the data
main:
    FUNC_BEGIN 32
    cmp  ARG1d, 2
    jge  .args_ok
    lea  ARG1, [err_usage]
    call die
.args_ok:
    mov  rax, ARG2
    mov  ARG1, [rax + 8]
    lea  ARG2, [mode_rb]
    CCALL fopen
    test rax, rax
    jnz  .opened
    lea  ARG1, [err_open]
    call die
.opened:
    mov  rbx, rax
    lea  ARG1, [ips]
    call table_init
    lea  ARG1, [urls]
    call table_init
    lea  ARG1, [hours]
    call table_init
    mov  r14d, BLOCK
    xor  ARG1d, ARG1d
    mov  ARG2, r14
    call xrealloc
    mov  r12, rax
    xor  r13d, r13d
    xor  r15d, r15d

.read:
    cmp  r13, r14                       ; one line longer than the buffer: double it
    jb   .room
    add  r14, r14
    mov  ARG1, r12
    mov  ARG2, r14
    call xrealloc
    mov  r12, rax
.room:
    lea  ARG1, [r12 + r13]
    mov  ARG2d, 1
    mov  ARG3, r14
    sub  ARG3, r13
    mov  ARG4, rbx
    CCALL fread
    add  r13, rax
    test rax, rax
    jnz  .lines
    mov  r15d, 1                        ; end of file
.lines:
    lea  rax, [r12 + r13]
    mov  [rsp + LOCALS + 16], rax
    mov  [rsp + LOCALS], r12
.line:
    mov  rsi, [rsp + LOCALS]
    mov  r8, [rsp + LOCALS + 16]
    mov  rdx, rsi
.find_nl:
    cmp  rdx, r8
    jae  .no_nl
    cmp  byte [rdx], 10
    je   .have_line
    inc  rdx
    jmp  .find_nl
.no_nl:
    test r15d, r15d                     ; incomplete line: wait for more, unless at the end
    jz   .keep_rest
    cmp  rsi, r8
    je   .keep_rest
.have_line:
    mov  [rsp + LOCALS + 8], rdx
    inc  qword [n_lines]
    mov  r8, rdx
    call parse_line
    test eax, eax
    jnz  .good
    inc  qword [n_malformed]
    jmp  .line_done
.good:
    call record_entry
.line_done:
    mov  rax, [rsp + LOCALS + 8]
    cmp  rax, [rsp + LOCALS + 16]
    jae  .at_end
    inc  rax                            ; past '\n'
.at_end:
    mov  [rsp + LOCALS], rax
    jmp  .line
.keep_rest:                             ; move the unfinished line to the front
    mov  rsi, [rsp + LOCALS]
    mov  rcx, [rsp + LOCALS + 16]
    sub  rcx, rsi
    mov  r13, rcx
    mov  rdi, r12
    rep  movsb
    test r15d, r15d
    jz   .read
    mov  ARG1, rbx
    CCALL fclose

    ; ---- report ----------------------------------------------------------------------------
    mov  r12, [n_lines]
    sub  r12, [n_malformed]             ; requests
    lea  ARG1, [fmt_head]
    mov  ARG2, [n_lines]
    mov  ARG3, r12
    mov  ARG4, [n_malformed]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_ips]
    mov  ARG2, [ips + T_USED]
    mov  ARG3, [total_bytes]
    xor  eax, eax
    CCALL printf
    mov  r13d, 1                        ; status class
.status_line:
    lea  rax, [status]
    mov  r14, [rax + r13 * 8]
    lea  ARG1, [fmt_status]
    mov  ARG2, r13
    mov  ARG3, r14
    xor  eax, eax
    CCALL printf
    xor  eax, eax                       ; percentage x 100, half-up: (count * 20000 + n) / 2n
    test r12, r12
    jz   .pct
    imul rax, r14, 20000
    add  rax, r12
    lea  rcx, [r12 + r12]
    xor  edx, edx
    div  rcx
.pct:
    xor  edx, edx
    mov  ecx, 100
    div  rcx
    lea  ARG1, [fmt_pct]
    mov  ARG3, rdx
    mov  ARG2, rax
    xor  eax, eax
    CCALL printf
    inc  r13d
    cmp  r13d, 5
    jbe  .status_line

    ; hours: collect the keys, insertion-sort them, print with their counts
    mov  r13, [hours + T_USED]
    lea  ARG1, [r13 * 8 + 8]
    xor  eax, eax
    mov  ARG2, ARG1
    xor  ARG1d, ARG1d
    call xrealloc
    mov  r14, rax                       ; key pointers
    mov  r10, [hours + T_BASE]
    mov  r11, [hours + T_MASK]
    inc  r11
    shl  r11, 5
    add  r11, r10
    xor  r15d, r15d                     ; keys collected (each slot's id is kept alongside)
.collect:
    cmp  r10, r11
    jae  .collected
    cmp  qword [r10 + E_PTR], 0
    je   .collect_next
    ; insertion: shift larger keys right
    mov  rcx, r15
.ins:
    test rcx, rcx
    jz   .ins_place
    mov  rdi, [r14 + rcx * 8 - 8]
    mov  rsi, [rdi + E_PTR]
    mov  rdi, [r10 + E_PTR]
    call strcmp_lt                      ; previous < this one? then stop
    jc   .ins_place
    mov  rax, [r14 + rcx * 8 - 8]
    mov  [r14 + rcx * 8], rax
    dec  rcx
    jmp  .ins
.ins_place:
    mov  [r14 + rcx * 8], r10           ; the entry itself (key and id)
    inc  r15
.collect_next:
    add  r10, E_SIZE
    jmp  .collect
.collected:
    xor  r13d, r13d
.hour_line:
    cmp  r13, r15
    jae  .tops
    mov  rax, [r14 + r13 * 8]
    mov  ARG2, [rax + E_PTR]
    mov  ecx, [rax + E_ID]
    mov  rax, [hour_counts]
    mov  ARG3, [rax + rcx * 8]
    lea  ARG1, [fmt_hour]
    xor  eax, eax
    CCALL printf
    inc  r13
    jmp  .hour_line

.tops:
    ; attach each URL's key to its record
    mov  r10, [urls + T_BASE]
    mov  r11, [urls + T_MASK]
    inc  r11
    shl  r11, 5
    add  r11, r10
.attach:
    cmp  r10, r11
    jae  .attached
    mov  rax, [r10 + E_PTR]
    test rax, rax
    jz   .attach_next
    mov  ecx, [r10 + E_ID]
    imul rcx, rcx, U_SIZE
    add  rcx, [url_data]
    mov  [rcx + U_KEY], rax
.attach_next:
    add  r10, E_SIZE
    jmp  .attach
.attached:
    mov  ecx, U_N
    xor  r8d, r8d
    call select_top
    xor  r13d, r13d
.count_line:
    cmp  r13, [n_top]
    jae  .p95
    lea  rax, [top]
    imul r14, [rax + r13 * 8], U_SIZE
    add  r14, [url_data]
    lea  ARG1, [fmt_count]
    lea  ARG2, [r13 + 1]
    mov  ARG3, [r14 + U_N]
    mov  ARG4, [r14 + U_KEY]
    xor  eax, eax
    CCALL printf
    inc  r13
    jmp  .count_line

.p95:                                   ; p95 of every URL with at least 20 requests
    xor  r13d, r13d
.p95_url:
    cmp  r13, [urls + T_USED]
    jae  .p95_select
    imul r14, r13, U_SIZE
    add  r14, [url_data]
    mov  rcx, [r14 + U_N]
    cmp  rcx, 20
    jb   .p95_next
    mov  rsi, [r14 + U_TIMES]
    call heapsort_i64
    mov  rax, [r14 + U_N]               ; nearest rank: ceil(0.95 n) = (95 n + 99) / 100
    imul rax, rax, 95
    add  rax, 99
    xor  edx, edx
    mov  ecx, 100
    div  rcx
    mov  rcx, [r14 + U_TIMES]
    mov  rax, [rcx + rax * 8 - 8]
    mov  [r14 + U_P95], rax
.p95_next:
    inc  r13
    jmp  .p95_url
.p95_select:
    mov  ecx, U_P95
    mov  r8d, 20
    call select_top
    xor  r13d, r13d
.p95_line:
    cmp  r13, [n_top]
    jae  .finish
    lea  rax, [top]
    imul r14, [rax + r13 * 8], U_SIZE
    add  r14, [url_data]
    lea  ARG1, [fmt_p95a]
    lea  ARG2, [r13 + 1]
    mov  ARG3, [r14 + U_P95]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_p95b]
    mov  ARG2, [r14 + U_N]
    mov  ARG3, [r14 + U_KEY]
    xor  eax, eax
    CCALL printf
    inc  r13
    jmp  .p95_line
.finish:
    xor  eax, eax
    FUNC_END

; record_entry: adds the parsed line (e_*) to the statistics.
; Register allocation: rbx scratch id, r12 URL record, r13 target length up to '?'.
record_entry:
    FUNC_BEGIN 0
    lea  ARG1, [ips]
    mov  ARG2, [e_ip]
    mov  ARG3, [e_iplen]
    call intern
    mov  rax, [e_class]
    lea  rcx, [status]
    inc  qword [rcx + rax * 8]
    mov  rax, [e_bytes]
    add  [total_bytes], rax
    ; hour
    lea  ARG1, [hours]
    lea  ARG2, [e_hour]
    mov  ARG3d, 13
    call intern
    mov  ebx, eax
    test edx, edx
    jz   .hour_known
    cmp  rbx, [hour_cap]
    jb   .hour_zero
    mov  rax, [hour_cap]
    add  rax, rax
    add  rax, 256
    mov  [hour_cap], rax
    mov  ARG1, [hour_counts]
    lea  ARG2, [rax * 8]
    call xrealloc
    mov  [hour_counts], rax
.hour_zero:
    mov  rax, [hour_counts]
    mov  qword [rax + rbx * 8], 0
.hour_known:
    mov  rax, [hour_counts]
    inc  qword [rax + rbx * 8]
    ; URL = target up to the first '?'
    mov  rsi, [e_target]
    mov  rcx, [e_tlen]
    xor  r13d, r13d
.qmark:
    cmp  r13, rcx
    jae  .url
    cmp  byte [rsi + r13], '?'
    je   .url
    inc  r13
    jmp  .qmark
.url:
    lea  ARG1, [urls]
    mov  ARG2, [e_target]
    mov  ARG3, r13
    call intern
    mov  ebx, eax
    test edx, edx
    jz   .url_known
    cmp  rbx, [url_cap]
    jb   .url_zero
    mov  rax, [url_cap]
    add  rax, rax
    add  rax, 256
    mov  [url_cap], rax
    mov  ARG1, [url_data]
    imul ARG2, rax, U_SIZE
    call xrealloc
    mov  [url_data], rax
.url_zero:
    imul rdi, rbx, U_SIZE
    add  rdi, [url_data]
    xor  eax, eax
    mov  ecx, U_SIZE
    rep  stosb
.url_known:
    imul r12, rbx, U_SIZE
    add  r12, [url_data]
    mov  rax, [r12 + U_N]
    cmp  rax, [r12 + U_CAP]
    jb   .store_time
    add  rax, rax
    add  rax, 16
    mov  [r12 + U_CAP], rax
    mov  ARG1, [r12 + U_TIMES]
    lea  ARG2, [rax * 8]
    call xrealloc
    mov  [r12 + U_TIMES], rax
.store_time:
    mov  rax, [r12 + U_N]
    mov  rcx, [r12 + U_TIMES]
    mov  rdx, [e_us]
    mov  [rcx + rax * 8], rdx
    inc  qword [r12 + U_N]
    FUNC_END
