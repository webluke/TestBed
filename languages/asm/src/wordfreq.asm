; Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
;
; Approach:
;   * Read the whole file into one malloc'ed buffer (fread in a loop, doubling with realloc).
;   * One pass lower-cases letters in place and finds words. A letter test is a single range
;     check: (c | 0x20) - 'a' <= 25 unsigned. Words are never copied; a word is a pointer into
;     the buffer plus a length.
;   * There is no hash map in assembly, so this file implements one: open addressing with linear
;     probing, 32-byte entries, power-of-two capacity doubled when half full, 32-bit FNV-1a hash
;     computed while the word is scanned. Words are compared with `repe cmpsb`.
;   * "Sort by count descending, then word ascending, take 10": rather than sorting every
;     distinct word, the top 10 are selected with a bounded insertion sort (each entry is
;     compared with the current 10th place and inserted in order if it beats it). This yields
;     exactly the first 10 entries of the fully sorted list.
;
; Assembly notes: the C runtime provides fopen/fread/fclose, malloc/realloc/calloc/free and
; printf. Everything else (tokenising, hashing, table, selection) is below.

%include "abi.inc"

CEXTERN fopen, fread, fclose, malloc, realloc, calloc, free, printf, perror

FNV_OFFSET  equ 2166136261
FNV_PRIME   equ 16777619
INITIAL_CAP equ 65536                   ; hash table slots (power of two)
TOPN        equ 10

; Hash table entry layout (32 bytes; ptr = 0 marks an empty slot)
E_PTR   equ 0                           ; qword: address of the word in the text buffer
E_LEN   equ 8                           ; dword: word length
E_HASH  equ 12                          ; dword: FNV-1a hash
E_COUNT equ 16                          ; qword: occurrences
E_SHIFT equ 5                           ; log2(entry size)

section RODATA
mode_rb:    db "rb", 0
fmt_total:  db "total=%lld", 10, 0
fmt_unique: db "unique=%lld", 10, 0
fmt_word:   db "%.*s %lld", 10, 0

section .bss
alignb 8
table:      resq 1                      ; entry array
table_mask: resq 1                      ; capacity - 1
table_used: resq 1                      ; distinct words
top:        resq TOPN                   ; best entries, best first

section .text
global main

; Register allocation in main:
;   read phase:      rbx path, r12 buffer, r13 bytes read, r14 FILE*, r15 buffer capacity
;   tokenise phase:  rbx cursor, r13 end of text, r14 start of current word, r15d its hash,
;                    r12 total word count
;                    lookup: r8 table, r9 mask, r10 slot index, r11 entry, edx word length
;   select phase:    rbx entry cursor, r13 table end, r14 number of entries in top[], rdi/rsi
;                    arguments of `better`, rcx insertion position
main:
    FUNC_BEGIN 0

    ; ---- read the whole file -----------------------------------------------------------
    mov  rax, ARG2
    mov  rbx, [rax + 8]                 ; path (kept for the error message)
    mov  ARG1, rbx
    lea  ARG2, [mode_rb]
    CCALL fopen
    test rax, rax
    jz   .open_failed
    mov  r14, rax
    mov  r15d, 1 << 20
    mov  ARG1, r15
    CCALL malloc
    mov  r12, rax
    xor  r13d, r13d
.read_more:
    lea  ARG1, [r12 + r13]              ; fread(buf + len, 1, cap - len, f)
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
    add  r15, r15                       ; buffer full: double it
    mov  ARG1, r12
    mov  ARG2, r15
    CCALL realloc
    mov  r12, rax
    jmp  .read_more
.read_done:
    mov  ARG1, r14
    CCALL fclose

    ; ---- empty hash table ----------------------------------------------------------------
    mov  ARG1d, INITIAL_CAP
    mov  ARG2d, 32
    CCALL calloc
    mov  [table], rax
    mov  qword [table_mask], INITIAL_CAP - 1
    mov  qword [table_used], 0

    ; ---- tokenise and count --------------------------------------------------------------
    mov  rbx, r12                       ; cursor
    add  r13, r12                       ; end of text
    xor  r12d, r12d                     ; total words (the buffer start is no longer needed)
.skip:                                  ; outside a word
    cmp  rbx, r13
    jae  .count_done
    movzx eax, byte [rbx]
    or   eax, 0x20                      ; fold case: 'A'..'Z' -> 'a'..'z'
    lea  ecx, [rax - 'a']
    cmp  ecx, 25
    jbe  .word_start
    inc  rbx
    jmp  .skip
.word_start:
    mov  r14, rbx
    mov  r15d, FNV_OFFSET
.in_word:                               ; eax = lower-case letter at [rbx]
    mov  [rbx], al                      ; store it lower-cased
    xor  r15d, eax                      ; FNV-1a: hash = (hash ^ c) * prime  (mod 2^32)
    imul r15d, r15d, FNV_PRIME
    inc  rbx
    cmp  rbx, r13
    jae  .word_end
    movzx eax, byte [rbx]
    or   eax, 0x20
    lea  ecx, [rax - 'a']
    cmp  ecx, 25
    jbe  .in_word
.word_end:                              ; word = [r14, rbx), hash r15d
    inc  r12
    mov  rdx, rbx
    sub  rdx, r14                       ; length
    mov  r8, [table]
    mov  r9, [table_mask]
    mov  r10d, r15d
.probe:
    and  r10, r9
    mov  r11, r10
    shl  r11, E_SHIFT
    add  r11, r8                        ; r11 = &table[slot]
    mov  rax, [r11 + E_PTR]
    test rax, rax
    jz   .insert
    cmp  [r11 + E_HASH], r15d
    jne  .next_slot
    cmp  [r11 + E_LEN], edx
    jne  .next_slot
    mov  rsi, rax                       ; compare the stored word with this one
    mov  rdi, r14
    mov  ecx, edx
    repe cmpsb
    jne  .next_slot
    inc  qword [r11 + E_COUNT]          ; found: count it
    jmp  .skip
.next_slot:
    inc  r10
    jmp  .probe
.insert:                                ; empty slot: new word
    mov  [r11 + E_PTR], r14
    mov  [r11 + E_LEN], edx
    mov  [r11 + E_HASH], r15d
    mov  qword [r11 + E_COUNT], 1
    mov  rax, [table_used]
    inc  rax
    mov  [table_used], rax
    add  rax, rax                       ; grow when 2 * used > capacity
    lea  rcx, [r9 + 1]
    cmp  rax, rcx
    jbe  .skip
    call grow_table
    jmp  .skip

    ; ---- select the top 10 ---------------------------------------------------------------
.count_done:
    mov  rbx, [table]
    mov  r13, [table_mask]
    inc  r13
    shl  r13, E_SHIFT
    add  r13, rbx                       ; end of the entry array
    xor  r14d, r14d                     ; entries in top[]
    lea  r15, [top]
.select:
    cmp  rbx, r13
    jae  .print
    cmp  qword [rbx + E_PTR], 0
    je   .select_next
    cmp  r14, TOPN
    jb   .append
    mov  rdi, rbx                       ; full: must beat the current 10th place
    mov  rsi, [r15 + (TOPN - 1) * 8]
    call better
    test eax, eax
    jz   .select_next
    mov  ecx, TOPN - 1
    jmp  .sift
.append:
    mov  rcx, r14
    inc  r14
.sift:                                  ; move worse entries down until rbx fits at rcx
    test rcx, rcx
    jz   .place
    mov  rdi, rbx
    mov  rsi, [r15 + rcx * 8 - 8]
    call better                         ; (preserves rcx)
    test eax, eax
    jz   .place
    mov  rax, [r15 + rcx * 8 - 8]
    mov  [r15 + rcx * 8], rax
    dec  rcx
    jmp  .sift
.place:
    mov  [r15 + rcx * 8], rbx
.select_next:
    add  rbx, 32
    jmp  .select

    ; ---- output --------------------------------------------------------------------------
.print:
    PRINT_INT fmt_total, r12
    PRINT_INT fmt_unique, [table_used]
    xor  ebx, ebx
.print_word:
    cmp  rbx, r14
    jae  .finished
    mov  rax, [r15 + rbx * 8]           ; printf("%.*s %lld\n", len, ptr, count)
    lea  ARG1, [fmt_word]
    mov  ARG2d, [rax + E_LEN]
    mov  ARG4, [rax + E_COUNT]
    mov  ARG3, [rax + E_PTR]
    xor  eax, eax
    CCALL printf
    inc  rbx
    jmp  .print_word
.finished:
    xor  eax, eax
    FUNC_END

.open_failed:
    mov  ARG1, rbx
    CCALL perror
    mov  eax, 1
    FUNC_END

; better - internal helper: does entry rdi sort before entry rsi?
;   Higher count first; equal counts: byte-wise smaller word first (a prefix sorts first).
;   in:  rdi, rsi = entry addresses       out: eax = 1 if yes, 0 if no
;   clobbers rax, rdx, r8-r11 (preserves rcx)
better:
    mov  rax, [rdi + E_COUNT]
    cmp  rax, [rsi + E_COUNT]
    ja   .yes
    jb   .no
    mov  r8, [rdi + E_PTR]
    mov  r9, [rsi + E_PTR]
    mov  r10d, [rdi + E_LEN]
    mov  edx, [rsi + E_LEN]
    cmp  r10d, edx
    cmova r10d, edx                     ; r10 = shorter length
    xor  r11d, r11d
.compare:
    cmp  r11, r10
    jae  .prefix
    movzx eax, byte [r8 + r11]
    cmp  al, [r9 + r11]
    jb   .yes
    ja   .no
    inc  r11
    jmp  .compare
.prefix:                                ; equal up to the shorter length: shorter first
    cmp  r10d, edx
    jb   .yes                           ; min(len a, len b) < len b  <=>  len a < len b
.no:
    xor  eax, eax
    ret
.yes:
    mov  eax, 1
    ret

; grow_table - double the hash table and re-insert every entry by its stored hash.
; A C-style function (FUNC_BEGIN) because it calls calloc and free.
; Register allocation: rbx old entry cursor, r12 old table, r13 old end, r14 new table,
;                      r15 new mask, rax probe index, rdx new entry address
grow_table:
    FUNC_BEGIN 0
    mov  r12, [table]
    mov  r13, [table_mask]
    inc  r13                            ; old capacity
    lea  ARG1, [r13 * 2]
    mov  ARG2d, 32
    CCALL calloc
    mov  r14, rax
    lea  r15, [r13 * 2 - 1]             ; new mask
    shl  r13, E_SHIFT
    add  r13, r12                       ; old end
    mov  rbx, r12
.entry:
    cmp  rbx, r13
    jae  .moved
    cmp  qword [rbx + E_PTR], 0
    je   .next
    mov  eax, [rbx + E_HASH]
.probe:
    and  rax, r15
    mov  rdx, rax
    shl  rdx, E_SHIFT
    add  rdx, r14
    cmp  qword [rdx + E_PTR], 0
    je   .put
    inc  rax
    jmp  .probe
.put:
    movdqu xmm0, [rbx]                  ; copy the 32-byte entry
    movdqu xmm1, [rbx + 16]
    movdqu [rdx], xmm0
    movdqu [rdx + 16], xmm1
.next:
    add  rbx, 32
    jmp  .entry
.moved:
    mov  ARG1, r12
    CCALL free
    mov  [table], r14
    mov  [table_mask], r15
    FUNC_END
