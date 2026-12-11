; Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
;
; Approach (the same design as the C version):
;   * The whole file is read into memory. Cells are 80-byte records in file order, indexed by
;     (column, row) in an open-addressing hash table on the key column << 40 | row.
;   * Each formula is tokenised and parsed by recursive descent (one routine per grammar rule) into
;     32-byte nodes in one growing array; children are node indices. A ref is resolved to its cell
;     index once (-1 = not in the file); a range is expanded once into the list of its defined
;     cells in row-major order, kept in one shared int32 array.
;   * Evaluation order is Kahn's algorithm over the formula cells with an explicit FIFO queue, so
;     the 10,000-cell chain never recurses over cells; formula cells the queue never reaches are on
;     or behind a cycle and become #CYCLE. Recursion only happens inside one formula's expression
;     tree, which is shallow.
;   * A value is a double in xmm0 plus an error code in eax (0 = none); the first error wins.
;
; Assembly notes: the C runtime provides the correctly rounded strtod, pow and floor (libm on
; Linux), qsort for the column order, and printf's "%.10g", which is exactly the spec's number
; format (only -0 needs a special case). Tokenising, parsing, the dependency graph, Kahn's
; algorithm and the evaluator are written here.

%include "abi.inc"

CEXTERN fopen, fread, fclose, fseek, ftell, malloc, calloc, realloc, strtod, pow, floor, qsort
CEXTERN printf, fputs, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif

; Cell record
C_REF    equ 0                          ; qword: "B12" in the file buffer
C_REFLEN equ 8                          ; dword
C_COLLEN equ 12                         ; dword: length of the column letters
C_COL    equ 16                         ; qword
C_ROW    equ 24                         ; qword
C_ROOT   equ 32                         ; dword: formula root node, -1 for a number cell
C_DONE   equ 36                         ; dword: 1 once the value is known
C_VAL    equ 40                         ; double
C_ERR    equ 48                         ; dword: 0 or E_*
C_WAIT   equ 52                         ; dword: unfinished formula cells this one depends on
C_CONT   equ 56                         ; qword: the text after the first '='
C_CLEN   equ 64                         ; qword
C_KEY    equ 72                         ; qword: col << 40 | row
C_SIZE   equ 80

E_CYCLE  equ 1
E_DIV0   equ 2
E_NUM    equ 3

; Node record
N_KIND   equ 0                          ; dword: N_*
N_OP     equ 4                          ; dword: N_BIN operator character / N_FN function
N_NUM    equ 8                          ; double: N_NUM
N_A      equ 16                         ; dword: child / N_REF cell / N_RANGE offset / N_FN first arg
N_B      equ 20                         ; dword: second child
N_COUNT  equ 24                         ; dword: N_RANGE cells / N_FN arguments
N_NEXT   equ 28                         ; dword: next argument of the same function, -1 at the end
N_SIZE   equ 32

N_NUMBER equ 0
N_REF    equ 1
N_RANGE  equ 2
N_NEG    equ 3
N_BIN    equ 4
N_FN     equ 5

F_SUM    equ 0
F_AVG    equ 1
F_MIN    equ 2
F_MAX    equ 3
F_IF     equ 4
F_ROUND  equ 5
F_ABS    equ 6

; Tokens: an operator is 0x100 + its character ('l' <=, 'g' >=, 'n' <>)
T_END    equ 0
T_NUM    equ 1
T_REF    equ 2
T_FN     equ 3
T_OP     equ 0x100

; Growing int32 vector: { pointer, count, capacity }
V_PTR    equ 0
V_N      equ 8
V_CAP    equ 16

section RODATA
align 8
one:        dq 1.0
ten:        dq 10.0
half:       dq 0.5
sixteen:    dq 16.0
err_names:  db "#CYCLE", 0, 0, "#DIV/0", 0, 0, "#NUM", 0, 0, 0, 0   ; 8 bytes each
fn_table:   db 3, "SUM", 3, "AVG", 3, "MIN", 3, "MAX", 2, "IF", 5, "ROUND", 3, "ABS"
op_chars:   db "+-*/^(),:=", 0
cmp_ops:    db "<>lg=n", 0
mode_rb:    db "rb", 0
fmt_counts: db "cells=%lld", 10, "formulas=%lld", 10, 0
fmt_errors: db "errors=%lld", 10, "cycles=%lld", 10, 0
fmt_cell:   db "cell %.*s ", 0
fmt_col:    db "col %.*s ", 0
fmt_errs:   db " %lld", 10, 0
fmt_ss:     db "%s%s", 0
fmt_zero:   db "0%s", 0
fmt_g:      db "%.10g%s", 0
newline:    db 10, 0
empty:      db 0
err_open:   db "spreadsheet: cannot open the sheet", 10, 0
err_mem:    db "spreadsheet: out of memory", 10, 0
err_usage:  db "usage: spreadsheet sheet.txt", 10, 0
err_ref:    db "spreadsheet: bad cell reference", 10, 0
err_formula: db "spreadsheet: bad formula", 10, 0

section .bss
alignb 8
cells:      resq 1
n_cells:    resq 1
n_formulas: resq 1
slot_keys:  resq 1
slot_cells: resq 1
slot_mask:  resq 1
nodes:      resq 1
n_nodes:    resq 1
cap_nodes:  resq 1
range_vec:  resq 3                      ; cells of all ranges
dep_vec:    resq 3                      ; cells each formula mentions
dep_start:  resq 1                      ; qword per cell + 1
user_start: resq 1                      ; qword per cell + 1
fill:       resq 1
users:      resq 1                      ; int32: reverse edges
queue:      resq 1                      ; int32
order:      resq 1                      ; int32: cells by (column, row)
; parser state (64 bytes, saved and restored whole by parse_arg)
ps_state:
ps_p:       resq 1
ps_end:     resq 1
ps_tok:     resq 1
ps_num:     resq 1
ps_col:     resq 1
ps_row:     resq 1
ps_fn:      resq 1
            resq 1

section .text
global main

; NODE reg, idx32 : reg = address of node idx32 (idx32 is left unchanged).
%macro NODE 2
    movsxd %1, %2
    shl  %1, 5
    add  %1, [nodes]
%endmacro

; NOT_FINITE_JUMP label : jumps to label if xmm0 is infinite or NaN. Clobbers rax.
%macro NOT_FINITE_JUMP 1
    movq rax, xmm0
    shl  rax, 1                         ; drop the sign
    shr  rax, 53                        ; the exponent
    cmp  eax, 0x7FF
    je   %1
%endmacro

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

; xcalloc(ARG1 = bytes) -> rax, zeroed; dies when out of memory.
xcalloc:
    FUNC_BEGIN 0
    mov  ARG2, ARG1
    mov  ARG1d, 1
    CCALL calloc
    test rax, rax
    jz   .fail
    FUNC_END
.fail:
    lea  ARG1, [err_mem]
    call die

; read_file(ARG1 = path) -> rax = buffer (NUL-terminated), rdx = length. Dies on failure.
; Register allocation: rbx FILE*, r12 length, r13 buffer.
read_file:
    FUNC_BEGIN 0
    lea  ARG2, [mode_rb]
    CCALL fopen
    test rax, rax
    jz   .fail
    mov  rbx, rax
    mov  ARG1, rbx
    xor  ARG2d, ARG2d
    mov  ARG3d, 2                       ; SEEK_END
    CCALL fseek
    mov  ARG1, rbx
    CCALL ftell
    movsxd r12, eax                     ; long is 32-bit on Windows; files are < 2 GB
    mov  ARG1, rbx
    xor  ARG2d, ARG2d
    xor  ARG3d, ARG3d                   ; SEEK_SET
    CCALL fseek
    xor  ARG1d, ARG1d
    lea  ARG2, [r12 + 1]
    call xrealloc
    mov  r13, rax
    mov  ARG1, r13
    mov  ARG2d, 1
    mov  ARG3, r12
    mov  ARG4, rbx
    CCALL fread
    mov  byte [r13 + r12], 0
    mov  ARG1, rbx
    CCALL fclose
    mov  rax, r13
    mov  rdx, r12
    FUNC_END
.fail:
    lea  ARG1, [err_open]
    call die

; push_i32(ARG1 = vector, ARG2d = value): appends value, doubling the capacity when full.
push_i32:
    FUNC_BEGIN 0
    mov  rbx, ARG1
    mov  r12d, ARG2d
    mov  rax, [rbx + V_N]
    cmp  rax, [rbx + V_CAP]
    jb   .room
    mov  rax, [rbx + V_CAP]
    add  rax, rax
    jnz  .grow
    mov  eax, 4096
.grow:
    mov  [rbx + V_CAP], rax
    mov  ARG1, [rbx + V_PTR]
    lea  ARG2, [rax * 4]
    call xrealloc
    mov  [rbx + V_PTR], rax
.room:
    mov  rax, [rbx + V_N]
    mov  rdx, [rbx + V_PTR]
    mov  [rdx + rax * 4], r12d
    inc  qword [rbx + V_N]
    FUNC_END

; find_cell: r8 = column, r9 = row -> eax = cell index or -1, rdx = its hash slot (or the empty
; slot where it belongs), r10 = the key. Leaf; clobbers rax, rdx, r10, r11.
find_cell:
    mov  r10, r8
    shl  r10, 40
    or   r10, r9
    mov  rax, 0x9E3779B97F4A7C15        ; Fibonacci hashing
    imul rax, r10
    shr  rax, 20
    and  rax, [slot_mask]
    mov  r11, [slot_cells]
    mov  rdx, [slot_keys]
.probe:
    cmp  dword [r11 + rax * 4], 0
    jl   .found                         ; empty
    cmp  [rdx + rax * 8], r10
    je   .found
    inc  rax
    and  rax, [slot_mask]
    jmp  .probe
.found:
    mov  rdx, rax
    mov  eax, [r11 + rax * 4]
    ret

; ---- tokenizer and parser ------------------------------------------------------------------------

; next_token: reads the next token at ps_p into ps_tok (and ps_num / ps_col, ps_row / ps_fn).
; Register allocation: rsi cursor, rdi end, r12 token start; locals: a 64-byte copy for strtod.
next_token:
    FUNC_BEGIN 64
    mov  rsi, [ps_p]
    mov  rdi, [ps_end]
.skip:
    cmp  rsi, rdi
    jae  .end
    cmp  byte [rsi], ' '
    jne  .start
    inc  rsi
    jmp  .skip
.end:
    mov  qword [ps_tok], T_END
    mov  [ps_p], rsi
    FUNC_END
.start:
    movzx eax, byte [rsi]
    lea  ecx, [rax - '0']
    cmp  ecx, 9
    jbe  .number
    lea  ecx, [rax - 'A']
    cmp  ecx, 25
    jbe  .word
    ; an operator: '<=' '<>' '>=' or one of op_chars
    inc  rsi
    mov  ecx, eax
    cmp  al, '<'
    jne  .greater
    cmp  rsi, rdi
    jae  .op
    cmp  byte [rsi], '='
    jne  .not_le
    mov  ecx, 'l'
    inc  rsi
    jmp  .op
.not_le:
    cmp  byte [rsi], '>'
    jne  .op
    mov  ecx, 'n'
    inc  rsi
    jmp  .op
.greater:
    cmp  al, '>'
    jne  .single
    cmp  rsi, rdi
    jae  .op
    cmp  byte [rsi], '='
    jne  .op
    mov  ecx, 'g'
    inc  rsi
    jmp  .op
.single:
    lea  rdx, [op_chars]
.check:
    movzx r8d, byte [rdx]
    test r8d, r8d
    jz   .bad
    cmp  r8d, ecx
    je   .op
    inc  rdx
    jmp  .check
.op:
    add  ecx, T_OP
    mov  [ps_tok], rcx
    mov  [ps_p], rsi
    FUNC_END

.number:                                ; [0-9]+ ( "." [0-9]+ )?
    mov  r12, rsi
.int_digit:
    inc  rsi
    cmp  rsi, rdi
    jae  .number_end
    movzx eax, byte [rsi]
    sub  eax, '0'
    cmp  eax, 9
    jbe  .int_digit
    cmp  byte [rsi], '.'
    jne  .number_end
    lea  rax, [rsi + 1]
    cmp  rax, rdi
    jae  .number_end
    movzx eax, byte [rsi + 1]
    sub  eax, '0'
    cmp  eax, 9
    ja   .number_end
    inc  rsi
.frac_digit:
    inc  rsi
    cmp  rsi, rdi
    jae  .number_end
    movzx eax, byte [rsi]
    sub  eax, '0'
    cmp  eax, 9
    jbe  .frac_digit
.number_end:                            ; strtod on a NUL-terminated copy of exactly the token
    mov  [ps_p], rsi
    mov  rcx, rsi
    sub  rcx, r12
    cmp  rcx, 63
    ja   .bad
    lea  rdi, [rsp + LOCALS]
    mov  rsi, r12
    rep  movsb
    mov  byte [rdi], 0
    lea  ARG1, [rsp + LOCALS]
    xor  ARG2d, ARG2d
    CCALL strtod
    movsd [ps_num], xmm0
    mov  qword [ps_tok], T_NUM
    FUNC_END

.word:                                  ; letters + digits = ref; letters + anything else = name
    mov  r12, rsi
    xor  r8d, r8d
.letter:
    movzx eax, byte [rsi]
    sub  eax, 'A'
    cmp  eax, 25
    ja   .letters_end
    imul r8, r8, 26
    lea  r8, [r8 + rax + 1]
    inc  rsi
    cmp  rsi, rdi
    jb   .letter
.letters_end:
    cmp  rsi, rdi
    jae  .name
    movzx eax, byte [rsi]
    sub  eax, '0'
    cmp  eax, 9
    ja   .name
    xor  r9d, r9d
.row_digit:
    imul r9, r9, 10
    add  r9, rax
    inc  rsi
    cmp  rsi, rdi
    jae  .ref
    movzx eax, byte [rsi]
    sub  eax, '0'
    cmp  eax, 9
    jbe  .row_digit
.ref:
    mov  [ps_col], r8
    mov  [ps_row], r9
    mov  qword [ps_tok], T_REF
    mov  [ps_p], rsi
    FUNC_END
.name:
    mov  rcx, rsi
    sub  rcx, r12                       ; length
    lea  rdx, [fn_table]
    xor  r8d, r8d                       ; function number
.fn_entry:
    cmp  r8d, 7
    jae  .bad
    movzx eax, byte [rdx]
    cmp  rax, rcx
    jne  .fn_next
    xor  r9d, r9d
.fn_char:
    cmp  r9, rcx
    jae  .fn_found
    mov  al, [r12 + r9]
    cmp  al, [rdx + r9 + 1]
    jne  .fn_next
    inc  r9
    jmp  .fn_char
.fn_next:
    movzx eax, byte [rdx]
    lea  rdx, [rdx + rax + 1]
    inc  r8d
    jmp  .fn_entry
.fn_found:
    mov  [ps_fn], r8
    mov  qword [ps_tok], T_FN
    mov  [ps_p], rsi
    FUNC_END
.bad:
    lea  ARG1, [err_formula]
    call die

; new_node(ARG1d = kind, ARG2d = op, ARG3d = a, ARG4d = b) -> eax = node index (num, count = 0,
; next = -1). The node array may move: callers keep indices, not addresses, across this call.
new_node:
    FUNC_BEGIN 0
    mov  ebx, ARG1d
    mov  r12d, ARG2d
    mov  r13d, ARG3d
    mov  r14d, ARG4d
    mov  rax, [n_nodes]
    cmp  rax, [cap_nodes]
    jb   .room
    mov  rax, [cap_nodes]
    add  rax, rax
    jnz  .grow
    mov  eax, 1024
.grow:
    mov  [cap_nodes], rax
    mov  ARG1, [nodes]
    mov  ARG2, rax
    shl  ARG2, 5
    call xrealloc
    mov  [nodes], rax
.room:
    mov  rax, [n_nodes]
    mov  rdx, rax
    shl  rdx, 5
    add  rdx, [nodes]
    mov  [rdx + N_KIND], ebx
    mov  [rdx + N_OP], r12d
    mov  qword [rdx + N_NUM], 0
    mov  [rdx + N_A], r13d
    mov  [rdx + N_B], r14d
    mov  dword [rdx + N_COUNT], 0
    mov  dword [rdx + N_NEXT], -1
    inc  qword [n_nodes]
    FUNC_END

; Every parse_* routine parses its rule at the current token and returns eax = node index.

; compare = additive [ ( "<" | ">" | "<=" | ">=" | "=" | "<>" ) additive ]
; Register allocation: ebx left node, r12d operator.
parse_compare:
    FUNC_BEGIN 0
    call parse_additive
    mov  ebx, eax
    mov  rax, [ps_tok]
    sub  rax, T_OP
    jb   .done
    lea  rdx, [cmp_ops]
.find:
    movzx ecx, byte [rdx]
    test ecx, ecx
    jz   .done
    cmp  ecx, eax
    je   .compare
    inc  rdx
    jmp  .find
.compare:
    mov  r12d, eax
    call next_token
    call parse_additive
    mov  ARG4d, eax
    mov  ARG3d, ebx
    mov  ARG2d, r12d
    mov  ARG1d, N_BIN
    call new_node
    FUNC_END
.done:
    mov  eax, ebx
    FUNC_END

; additive = term { ( "+" | "-" ) term }, left-associative. ebx left node, r12d operator.
parse_additive:
    FUNC_BEGIN 0
    call parse_term
    mov  ebx, eax
.loop:
    mov  rax, [ps_tok]
    cmp  rax, T_OP + '+'
    je   .op
    cmp  rax, T_OP + '-'
    jne  .done
.op:
    lea  r12d, [rax - T_OP]
    call next_token
    call parse_term
    mov  ARG4d, eax
    mov  ARG3d, ebx
    mov  ARG2d, r12d
    mov  ARG1d, N_BIN
    call new_node
    mov  ebx, eax
    jmp  .loop
.done:
    mov  eax, ebx
    FUNC_END

; term = unary { ( "*" | "/" ) unary }, left-associative. ebx left node, r12d operator.
parse_term:
    FUNC_BEGIN 0
    call parse_unary
    mov  ebx, eax
.loop:
    mov  rax, [ps_tok]
    cmp  rax, T_OP + '*'
    je   .op
    cmp  rax, T_OP + '/'
    jne  .done
.op:
    lea  r12d, [rax - T_OP]
    call next_token
    call parse_unary
    mov  ARG4d, eax
    mov  ARG3d, ebx
    mov  ARG2d, r12d
    mov  ARG1d, N_BIN
    call new_node
    mov  ebx, eax
    jmp  .loop
.done:
    mov  eax, ebx
    FUNC_END

; unary = "-" unary | power
parse_unary:
    FUNC_BEGIN 0
    cmp  qword [ps_tok], T_OP + '-'
    jne  .power
    call next_token
    call parse_unary
    mov  ARG3d, eax
    mov  ARG1d, N_NEG
    xor  ARG2d, ARG2d
    mov  ARG4d, -1
    call new_node
    FUNC_END
.power:
    call parse_power
    FUNC_END

; power = primary [ "^" unary ]  (right-associative through unary). ebx base node.
parse_power:
    FUNC_BEGIN 0
    call parse_primary
    mov  ebx, eax
    cmp  qword [ps_tok], T_OP + '^'
    jne  .done
    call next_token
    call parse_unary
    mov  ARG4d, eax
    mov  ARG3d, ebx
    mov  ARG2d, '^'
    mov  ARG1d, N_BIN
    call new_node
    FUNC_END
.done:
    mov  eax, ebx
    FUNC_END

; primary = number | ref | function | "(" compare ")"
; Register allocation (function): r12d function, r13d first argument, r14d last, r15d count.
parse_primary:
    FUNC_BEGIN 0
    mov  rax, [ps_tok]
    cmp  rax, T_NUM
    jne  .ref
    mov  ARG1d, N_NUMBER
    xor  ARG2d, ARG2d
    mov  ARG3d, -1
    mov  ARG4d, -1
    call new_node
    mov  ebx, eax
    NODE rdx, ebx
    movsd xmm0, [ps_num]
    movsd [rdx + N_NUM], xmm0
    call next_token
    mov  eax, ebx
    FUNC_END
.ref:
    cmp  rax, T_REF
    jne  .function
    mov  r8, [ps_col]
    mov  r9, [ps_row]
    call find_cell
    mov  ARG3d, eax
    mov  ARG1d, N_REF
    xor  ARG2d, ARG2d
    mov  ARG4d, -1
    call new_node
    mov  ebx, eax
    call next_token
    mov  eax, ebx
    FUNC_END
.function:                              ; name "(" arg { "," arg } ")"
    cmp  rax, T_FN
    jne  .paren
    mov  r12, [ps_fn]
    call next_token
    cmp  qword [ps_tok], T_OP + '('
    jne  .bad
    call next_token
    call parse_arg
    mov  r13d, eax
    mov  r14d, eax
    mov  r15d, 1
.more_args:
    cmp  qword [ps_tok], T_OP + ','
    jne  .close
    call next_token
    call parse_arg
    NODE rdx, r14d
    mov  [rdx + N_NEXT], eax
    mov  r14d, eax
    inc  r15d
    jmp  .more_args
.close:
    cmp  qword [ps_tok], T_OP + ')'
    jne  .bad
    call next_token
    cmp  r12d, F_IF                     ; fixed argument counts
    jne  .not_if
    cmp  r15d, 3
    jne  .bad
.not_if:
    cmp  r12d, F_ROUND
    jne  .not_round
    cmp  r15d, 2
    jne  .bad
.not_round:
    cmp  r12d, F_ABS
    jne  .make
    cmp  r15d, 1
    jne  .bad
.make:
    mov  ARG1d, N_FN
    mov  ARG2d, r12d
    mov  ARG3d, r13d
    mov  ARG4d, -1
    call new_node
    NODE rdx, eax
    mov  [rdx + N_COUNT], r15d
    FUNC_END
.paren:
    cmp  rax, T_OP + '('
    jne  .bad
    call next_token
    call parse_compare
    mov  ebx, eax
    cmp  qword [ps_tok], T_OP + ')'
    jne  .bad
    call next_token
    mov  eax, ebx
    FUNC_END
.bad:
    lea  ARG1, [err_formula]
    call die

; arg = ref ":" ref | compare. A range becomes the list of its defined cells, row-major.
; Register allocation: r12/r13 first column/row, r14/r15 last, rbx column cursor;
; locals: the saved parser state (64 bytes), then the range's offset in range_vec.
parse_arg:
    FUNC_BEGIN 64
    cmp  qword [ps_tok], T_REF
    jne  .expression
    lea  rax, [ps_state]                ; save the state to re-read the ref if it is no range
    movdqu xmm0, [rax]
    movdqu xmm1, [rax + 16]
    movdqu xmm2, [rax + 32]
    movdqu xmm3, [rax + 48]
    movdqu [rsp + LOCALS], xmm0
    movdqu [rsp + LOCALS + 16], xmm1
    movdqu [rsp + LOCALS + 32], xmm2
    movdqu [rsp + LOCALS + 48], xmm3
    mov  r12, [ps_col]
    mov  r13, [ps_row]
    call next_token
    cmp  qword [ps_tok], T_OP + ':'
    jne  .restore
    call next_token
    cmp  qword [ps_tok], T_REF
    jne  .bad
    mov  r14, [ps_col]
    mov  r15, [ps_row]
    call next_token
    cmp  r12, r14                       ; B5:A1 is A1:B5
    jle  .cols_ordered
    xchg r12, r14
.cols_ordered:
    cmp  r13, r15
    jle  .rows_ordered
    xchg r13, r15
.rows_ordered:
    mov  rax, [range_vec + V_N]
    mov  [rsp + LOCALS], rax            ; offset (the saved state is no longer needed)
.row:
    cmp  r13, r15
    jg   .rows_done
    mov  rbx, r12
.column:
    cmp  rbx, r14
    jg   .next_row
    mov  r8, rbx
    mov  r9, r13
    call find_cell
    test eax, eax
    js   .not_defined
    lea  ARG1, [range_vec]
    mov  ARG2d, eax
    call push_i32
.not_defined:
    inc  rbx
    jmp  .column
.next_row:
    inc  r13
    jmp  .row
.rows_done:
    mov  ARG1d, N_RANGE
    xor  ARG2d, ARG2d
    mov  ARG3, [rsp + LOCALS]
    mov  ARG4d, -1
    call new_node
    NODE rdx, eax
    mov  rcx, [range_vec + V_N]
    sub  rcx, [rsp + LOCALS]
    mov  [rdx + N_COUNT], ecx
    FUNC_END
.restore:
    lea  rax, [ps_state]
    movdqu xmm0, [rsp + LOCALS]
    movdqu xmm1, [rsp + LOCALS + 16]
    movdqu xmm2, [rsp + LOCALS + 32]
    movdqu xmm3, [rsp + LOCALS + 48]
    movdqu [rax], xmm0
    movdqu [rax + 16], xmm1
    movdqu [rax + 32], xmm2
    movdqu [rax + 48], xmm3
.expression:
    call parse_compare
    FUNC_END
.bad:
    lea  ARG1, [err_formula]
    call die

; collect(ARG1d = node): appends the cells the node mentions (refs and ranges, in every branch)
; to dep_vec. Register allocation: rbx node address, r12d/r13d range cursor and end or argument.
collect:
    FUNC_BEGIN 0
    NODE rbx, ARG1d
    mov  eax, [rbx + N_KIND]
    cmp  eax, N_REF
    jne  .range
    mov  edx, [rbx + N_A]
    test edx, edx
    js   .done                          ; not in the file
    lea  ARG1, [dep_vec]
    mov  ARG2d, edx
    call push_i32
    jmp  .done
.range:
    cmp  eax, N_RANGE
    jne  .neg
    mov  r12d, [rbx + N_A]
    mov  r13d, [rbx + N_COUNT]
    add  r13d, r12d
.range_cell:
    cmp  r12d, r13d
    jge  .done
    mov  rax, [range_vec + V_PTR]
    mov  edx, [rax + r12 * 4]
    lea  ARG1, [dep_vec]
    mov  ARG2d, edx
    call push_i32
    inc  r12d
    jmp  .range_cell
.neg:
    cmp  eax, N_NEG
    jne  .bin
    mov  ARG1d, [rbx + N_A]
    call collect
    jmp  .done
.bin:
    cmp  eax, N_BIN
    jne  .fn
    mov  ARG1d, [rbx + N_A]
    call collect
    mov  ARG1d, [rbx + N_B]
    call collect
    jmp  .done
.fn:
    cmp  eax, N_FN
    jne  .done
    mov  r12d, [rbx + N_A]
.argument:
    test r12d, r12d
    js   .done
    mov  ARG1d, r12d
    call collect
    NODE rax, r12d
    mov  r12d, [rax + N_NEXT]
    jmp  .argument
.done:
    FUNC_END

; ---- evaluation -------------------------------------------------------------------------------

; AGGREGATE_VALUE : folds the value in xmm0 into sum/lo/hi ([rsp+LOCALS] +0/+8/+16), r14 = count.
%macro AGGREGATE_VALUE 0
    movsd xmm1, [rsp + LOCALS]
    addsd xmm1, xmm0
    movsd [rsp + LOCALS], xmm1
    test r14, r14
    jz   %%first
    comisd xmm0, [rsp + LOCALS + 8]
    jae  %%not_lower
    movsd [rsp + LOCALS + 8], xmm0
%%not_lower:
    comisd xmm0, [rsp + LOCALS + 16]
    jbe  %%done
    movsd [rsp + LOCALS + 16], xmm0
    jmp  %%done
%%first:
    movsd [rsp + LOCALS + 8], xmm0
    movsd [rsp + LOCALS + 16], xmm0
%%done:
    inc  r14
%endmacro

; eval(ARG1d = node) -> xmm0 = value, eax = 0 or the error code. Recursive over one expression.
; Register allocation: rbx node address; IF: r12d-r14d condition/then/else; ROUND: r12d first
; argument, r13d |k|; aggregates: r12d argument, r13 its address, r14 values, r15d function,
; rsi/rdi range cursor and end (no calls inside that loop).
; Locals: +0 left operand / sum, +8 lo / scale m, +16 hi, +24 ROUND's x.
eval:
    FUNC_BEGIN 32
    NODE rbx, ARG1d
    mov  eax, [rbx + N_KIND]
    cmp  eax, N_NUMBER
    jne  .ref
    movsd xmm0, [rbx + N_NUM]
    xor  eax, eax
    FUNC_END
.ref:
    cmp  eax, N_REF
    jne  .neg
    movsxd rcx, dword [rbx + N_A]
    test rcx, rcx
    js   .zero                          ; a cell not in the file is 0
    imul rcx, rcx, C_SIZE
    add  rcx, [cells]
    movsd xmm0, [rcx + C_VAL]
    mov  eax, [rcx + C_ERR]
    FUNC_END
.zero:
    xorpd xmm0, xmm0
    xor  eax, eax
    FUNC_END
.neg:
    cmp  eax, N_NEG
    jne  .bin
    mov  ARG1d, [rbx + N_A]
    call eval
    test eax, eax
    jnz  .return
    movq rax, xmm0
    btc  rax, 63
    movq xmm0, rax
    xor  eax, eax
.return:
    FUNC_END

.bin:
    cmp  eax, N_BIN
    jne  .fn
    mov  ARG1d, [rbx + N_A]
    call eval
    test eax, eax
    jnz  .return
    movsd [rsp + LOCALS], xmm0
    mov  ARG1d, [rbx + N_B]
    call eval
    test eax, eax
    jnz  .return
    movapd xmm1, xmm0                   ; b
    movsd xmm0, [rsp + LOCALS]          ; a
    mov  eax, [rbx + N_OP]
    cmp  eax, '+'
    jne  .not_add
    addsd xmm0, xmm1
    jmp  .finite
.not_add:
    cmp  eax, '-'
    jne  .not_sub
    subsd xmm0, xmm1
    jmp  .finite
.not_sub:
    cmp  eax, '*'
    jne  .not_mul
    mulsd xmm0, xmm1
    jmp  .finite
.not_mul:
    cmp  eax, '/'
    jne  .not_div
    xorpd xmm2, xmm2
    ucomisd xmm1, xmm2
    jne  .divide
    jp   .divide
    jmp  .div0
.divide:
    divsd xmm0, xmm1
    jmp  .finite
.not_div:
    cmp  eax, '^'
    jne  .compare
    CCALL pow                           ; pow(xmm0, xmm1) in both ABIs
    jmp  .finite
.compare:                               ; 1 or 0 (operands are finite)
    xor  ecx, ecx                       ; (comisd right before each setcc: cmp changes the flags)
    cmp  eax, '<'
    jne  .not_lt
    comisd xmm0, xmm1
    setb cl
    jmp  .bool
.not_lt:
    cmp  eax, '>'
    jne  .not_gt
    comisd xmm0, xmm1
    seta cl
    jmp  .bool
.not_gt:
    cmp  eax, 'l'
    jne  .not_le
    comisd xmm0, xmm1
    setbe cl
    jmp  .bool
.not_le:
    cmp  eax, 'g'
    jne  .not_ge
    comisd xmm0, xmm1
    setae cl
    jmp  .bool
.not_ge:
    cmp  eax, '='
    jne  .not_eq
    comisd xmm0, xmm1
    sete cl
    jmp  .bool
.not_eq:
    comisd xmm0, xmm1
    setne cl
.bool:
    cvtsi2sd xmm0, ecx
    xor  eax, eax
    FUNC_END

.finite:                                ; any arithmetic or function result: #NUM unless finite
    NOT_FINITE_JUMP .num_error
    xor  eax, eax
    FUNC_END
.num_error:
    xorpd xmm0, xmm0
    mov  eax, E_NUM
    FUNC_END
.div0:
    xorpd xmm0, xmm0
    mov  eax, E_DIV0
    FUNC_END

.fn:
    mov  ecx, [rbx + N_OP]
    cmp  ecx, F_IF
    jne  .abs
    mov  r12d, [rbx + N_A]              ; IF(c, a, b): only the chosen branch is evaluated
    NODE rax, r12d
    mov  r13d, [rax + N_NEXT]
    NODE rax, r13d
    mov  r14d, [rax + N_NEXT]
    mov  ARG1d, r12d
    call eval
    test eax, eax
    jnz  .return
    xorpd xmm1, xmm1
    ucomisd xmm0, xmm1
    mov  ARG1d, r13d
    jne  .branch
    jp   .branch
    mov  ARG1d, r14d
.branch:
    call eval
    FUNC_END

.abs:
    cmp  ecx, F_ABS
    jne  .round
    mov  ARG1d, [rbx + N_A]
    call eval
    test eax, eax
    jnz  .return
    movq rax, xmm0
    btr  rax, 63
    movq xmm0, rax
    xor  eax, eax
    FUNC_END

.round:                                 ; ROUND(x, n): exactly the spec's double operations
    cmp  ecx, F_ROUND
    jne  .aggregate
    mov  r12d, [rbx + N_A]
    mov  ARG1d, r12d
    call eval
    test eax, eax
    jnz  .return
    movsd [rsp + LOCALS + 24], xmm0     ; x
    NODE rax, r12d
    mov  ARG1d, [rax + N_NEXT]
    call eval
    test eax, eax
    jnz  .return
    movq rax, xmm0                      ; |n| >= 16 means |trunc(n)| > 15
    btr  rax, 63
    movq xmm1, rax
    comisd xmm1, [sixteen]
    jae  .num_error
    cvttsd2si r12d, xmm0                ; k, truncated toward zero
    mov  r13d, r12d
    test r13d, r13d
    jns  .k_abs
    neg  r13d
.k_abs:
    movsd xmm2, [one]                   ; m = 10^|k|, exact
.scale:
    test r13d, r13d
    jz   .scaled
    mulsd xmm2, [ten]
    dec  r13d
    jmp  .scale
.scaled:
    movsd [rsp + LOCALS + 8], xmm2
    movsd xmm0, [rsp + LOCALS + 24]
    movq rax, xmm0
    btr  rax, 63
    movq xmm0, rax                      ; |x|
    test r12d, r12d
    js   .k_negative
    mulsd xmm0, xmm2
    jmp  .add_half
.k_negative:
    divsd xmm0, xmm2
.add_half:
    addsd xmm0, [half]
    NOT_FINITE_JUMP .num_error
    CCALL floor
    movsd xmm2, [rsp + LOCALS + 8]
    test r12d, r12d
    js   .k_negative2
    divsd xmm0, xmm2
    jmp  .sign
.k_negative2:
    mulsd xmm0, xmm2
.sign:
    movsd xmm1, [rsp + LOCALS + 24]
    xorpd xmm2, xmm2
    comisd xmm1, xmm2
    jae  .positive
    movq rax, xmm0
    btc  rax, 63
    movq xmm0, rax
.positive:
    xor  eax, eax
    FUNC_END

.aggregate:                             ; SUM / AVG / MIN / MAX
    mov  r15d, ecx
    xorpd xmm0, xmm0
    movsd [rsp + LOCALS], xmm0
    movsd [rsp + LOCALS + 8], xmm0
    movsd [rsp + LOCALS + 16], xmm0
    xor  r14d, r14d
    mov  r12d, [rbx + N_A]
.argument:
    test r12d, r12d
    js   .fold
    NODE r13, r12d
    cmp  dword [r13 + N_KIND], N_RANGE
    jne  .expression
    movsxd rsi, dword [r13 + N_A]       ; a range: its defined cells, row-major
    movsxd rdi, dword [r13 + N_COUNT]
    add  rdi, rsi
.range_cell:
    cmp  rsi, rdi
    jge  .next_argument
    mov  rax, [range_vec + V_PTR]
    movsxd rcx, dword [rax + rsi * 4]
    imul rcx, rcx, C_SIZE
    add  rcx, [cells]
    mov  eax, [rcx + C_ERR]
    test eax, eax
    jnz  .return
    movsd xmm0, [rcx + C_VAL]
    AGGREGATE_VALUE
    inc  rsi
    jmp  .range_cell
.expression:
    mov  ARG1d, r12d
    call eval
    test eax, eax
    jnz  .return
    AGGREGATE_VALUE
.next_argument:
    mov  r12d, [r13 + N_NEXT]
    jmp  .argument
.fold:
    cmp  r15d, F_SUM
    jne  .not_sum
    movsd xmm0, [rsp + LOCALS]
    jmp  .finite
.not_sum:
    cmp  r15d, F_AVG
    jne  .min_max
    test r14, r14
    jz   .div0
    movsd xmm0, [rsp + LOCALS]
    cvtsi2sd xmm1, r14
    divsd xmm0, xmm1
    jmp  .finite
.min_max:
    xorpd xmm0, xmm0                    ; no values: 0
    test r14, r14
    jz   .min_max_done
    movsd xmm0, [rsp + LOCALS + 8]
    cmp  r15d, F_MIN
    je   .min_max_done
    movsd xmm0, [rsp + LOCALS + 16]
.min_max_done:
    xor  eax, eax
    FUNC_END

; ---- output -----------------------------------------------------------------------------------

; print_value(ARG1d = error code, ARG2 = suffix, xmm0 = value): the value as the spec prints it
; ("%.10g", 0 and -0 as "0", errors by name), then the suffix.
print_value:
    FUNC_BEGIN 16
    mov  ebx, ARG1d
    mov  r12, ARG2
    movsd [rsp + LOCALS], xmm0
    test ebx, ebx
    jz   .number
    lea  rax, [err_names]
    lea  ARG2, [rax + rbx * 8 - 8]
    lea  ARG1, [fmt_ss]
    mov  ARG3, r12
    xor  eax, eax
    CCALL printf
    FUNC_END
.number:
    xorpd xmm1, xmm1
    ucomisd xmm0, xmm1
    jne  .nonzero
    jp   .nonzero
    lea  ARG1, [fmt_zero]
    mov  ARG2, r12
    xor  eax, eax
    CCALL printf
    FUNC_END
.nonzero:
%ifidn __OUTPUT_FORMAT__, win64
    mov  rdx, [rsp + LOCALS]            ; varargs double: integer register and xmm register
    movq xmm1, rdx
    mov  r8, r12
    lea  rcx, [fmt_g]
%else
    movsd xmm0, [rsp + LOCALS]
    mov  rsi, r12
    lea  rdi, [fmt_g]
%endif
    mov  eax, 1
    CCALL printf
    FUNC_END

; cmp_cells(ARG1, ARG2 = pointers to int32 cell indices) -> eax = -1/0/1 by (column, row).
; qsort's comparator; a leaf that only touches registers volatile in both ABIs.
cmp_cells:
    movsxd rax, dword [ARG1]
    movsxd r10, dword [ARG2]
    mov  r11, [cells]
    imul rax, rax, C_SIZE
    imul r10, r10, C_SIZE
    mov  rax, [r11 + rax + C_KEY]
    cmp  rax, [r11 + r10 + C_KEY]
    mov  eax, 0                         ; (mov keeps the flags)
    seta al
    sbb  eax, 0                         ; -1 if below
    ret

; ---- main -------------------------------------------------------------------------------------

main:
    FUNC_BEGIN 16
    cmp  ARG1d, 2
    jge  .args_ok
    lea  ARG1, [err_usage]
    call die
.args_ok:
    mov  rax, ARG2
    mov  ARG1, [rax + 8]
    call read_file
    mov  r12, rax                       ; text
    lea  r13, [rax + rdx]               ; end

    ; pass 1: split the lines into cells and index them by (column, row)
    mov  r14d, 1                        ; capacity: lines + 1
    mov  rcx, r12
.count:
    cmp  rcx, r13
    jae  .counted
    cmp  byte [rcx], 10
    jne  .count_next
    inc  r14
.count_next:
    inc  rcx
    jmp  .count
.counted:
    imul ARG1, r14, C_SIZE
    call xcalloc
    mov  [cells], rax
    mov  r15d, 16                       ; hash slots: a power of two >= 2 x cells
    lea  rax, [r14 + r14]
.slots:
    cmp  r15, rax
    jae  .slots_done
    add  r15, r15
    jmp  .slots
.slots_done:
    lea  rax, [r15 - 1]
    mov  [slot_mask], rax
    xor  ARG1d, ARG1d
    lea  ARG2, [r15 * 8]
    call xrealloc
    mov  [slot_keys], rax
    xor  ARG1d, ARG1d
    lea  ARG2, [r15 * 4]
    call xrealloc
    mov  [slot_cells], rax
    mov  rdi, rax
    mov  rcx, r15
    mov  eax, -1                        ; all empty
    rep  stosd

    ; Register allocation: rbx line start, rsi line end, rdi the first '=', r14 cell record.
    mov  rbx, r12
.line:
    cmp  rbx, r13
    jae  .pass2
    mov  rsi, rbx
.find_newline:
    cmp  rsi, r13
    jae  .have_line
    cmp  byte [rsi], 10
    je   .have_line
    inc  rsi
    jmp  .find_newline
.have_line:
    mov  rdi, rbx
.find_equals:
    cmp  rdi, rsi
    jae  .bad_ref
    cmp  byte [rdi], '='
    je   .have_equals
    inc  rdi
    jmp  .find_equals
.have_equals:
    mov  r14, [n_cells]
    imul r14, r14, C_SIZE
    add  r14, [cells]
    mov  [r14 + C_REF], rbx
    mov  rax, rdi
    sub  rax, rbx
    mov  [r14 + C_REFLEN], eax
    xor  r8d, r8d                       ; column letters
    mov  rcx, rbx
.col_letter:
    cmp  rcx, rdi
    jae  .col_done
    movzx eax, byte [rcx]
    sub  eax, 'A'
    cmp  eax, 25
    ja   .col_done
    imul r8, r8, 26
    lea  r8, [r8 + rax + 1]
    inc  rcx
    jmp  .col_letter
.col_done:
    mov  rax, rcx
    sub  rax, rbx
    jz   .bad_ref
    mov  [r14 + C_COLLEN], eax
    xor  r9d, r9d                       ; row digits up to the '='
    mov  rdx, rcx
.row_digit:
    cmp  rcx, rdi
    jae  .row_done
    movzx eax, byte [rcx]
    sub  eax, '0'
    cmp  eax, 9
    ja   .bad_ref
    imul r9, r9, 10
    add  r9, rax
    inc  rcx
    jmp  .row_digit
.row_done:
    cmp  rcx, rdx
    je   .bad_ref
    mov  [r14 + C_COL], r8
    mov  [r14 + C_ROW], r9
    lea  rax, [rdi + 1]
    mov  [r14 + C_CONT], rax
    mov  rax, rsi
    sub  rax, rdi
    dec  rax
    mov  [r14 + C_CLEN], rax
    call find_cell                      ; -> rdx slot, r10 key
    mov  [r14 + C_KEY], r10
    mov  rax, [slot_keys]
    mov  [rax + rdx * 8], r10
    mov  rax, [slot_cells]
    mov  rcx, [n_cells]
    mov  [rax + rdx * 4], ecx
    inc  qword [n_cells]
    lea  rbx, [rsi + 1]
    jmp  .line
.bad_ref:
    lea  ARG1, [err_ref]
    call die

    ; pass 2: parse the formulas (refs need the complete index), convert the numbers.
    ; Register allocation: r15 cell index, r14 cell record.
.pass2:
    xor  r15d, r15d
.parse_cell:
    cmp  r15, [n_cells]
    jae  .graph
    imul r14, r15, C_SIZE
    add  r14, [cells]
    mov  dword [r14 + C_ROOT], -1
    mov  rax, [r14 + C_CONT]
    mov  rcx, [r14 + C_CLEN]
    test rcx, rcx
    jz   .number_cell
    cmp  byte [rax], '='
    jne  .number_cell
    inc  qword [n_formulas]
    inc  rax
    dec  rcx
    mov  [ps_p], rax
    add  rax, rcx
    mov  [ps_end], rax
    call next_token
    call parse_compare
    cmp  qword [ps_tok], T_END
    jne  .bad_formula
    mov  [r14 + C_ROOT], eax
    jmp  .parsed
.number_cell:                           ; -?[0-9]+(\.[0-9]+)? followed by '\n'
    mov  ARG1, rax
    xor  ARG2d, ARG2d
    CCALL strtod
    movsd [r14 + C_VAL], xmm0
    mov  dword [r14 + C_DONE], 1
.parsed:
    inc  r15
    jmp  .parse_cell
.bad_formula:
    lea  ARG1, [err_formula]
    call die

    ; Kahn's algorithm. dep_start/dep_vec: the cells each formula mentions; C_WAIT: unfinished
    ; formula cells it depends on; user_start/users: the reverse edges.
.graph:
    mov  r12, [n_cells]
    lea  ARG1, [r12 * 8 + 8]
    call xcalloc
    mov  [dep_start], rax
    lea  ARG1, [r12 * 8 + 8]
    call xcalloc
    mov  [user_start], rax
    xor  r15d, r15d
.collect_cell:
    cmp  r15, r12
    jae  .collected
    mov  rax, [dep_vec + V_N]
    mov  rcx, [dep_start]
    mov  [rcx + r15 * 8], rax
    imul r14, r15, C_SIZE
    add  r14, [cells]
    mov  ARG1d, [r14 + C_ROOT]
    test ARG1d, ARG1d
    js   .collect_next
    call collect
.collect_next:
    inc  r15
    jmp  .collect_cell
.collected:
    mov  rax, [dep_vec + V_N]
    mov  rcx, [dep_start]
    mov  [rcx + r12 * 8], rax

    ; count the edges to formula cells: waits per cell, users per used cell
    ; Register allocation (no calls): r15 cell, r14 its record, rsi/rdi dependency cursor/end,
    ; r8 deps, r9 user_start, r10 cells, r11 dep_start.
    mov  r8, [dep_vec + V_PTR]
    mov  r9, [user_start]
    mov  r10, [cells]
    mov  r11, [dep_start]
    xor  r15d, r15d
.count_cell:
    cmp  r15, r12
    jae  .counted_edges
    imul r14, r15, C_SIZE
    add  r14, r10
    mov  rsi, [r11 + r15 * 8]
    mov  rdi, [r11 + r15 * 8 + 8]
.count_dep:
    cmp  rsi, rdi
    jae  .count_next_cell
    movsxd rax, dword [r8 + rsi * 4]
    imul rcx, rax, C_SIZE
    cmp  dword [r10 + rcx + C_ROOT], 0
    jl   .count_skip                    ; number cells are always ready
    inc  dword [r14 + C_WAIT]
    inc  qword [r9 + rax * 8 + 8]
.count_skip:
    inc  rsi
    jmp  .count_dep
.count_next_cell:
    inc  r15
    jmp  .count_cell
.counted_edges:
    xor  ecx, ecx                       ; prefix sums
    xor  eax, eax
.prefix:
    cmp  rcx, r12
    jae  .prefixed
    add  rax, [r9 + rcx * 8 + 8]
    mov  [r9 + rcx * 8 + 8], rax
    inc  rcx
    jmp  .prefix
.prefixed:
    xor  ARG1d, ARG1d
    lea  ARG2, [rax * 4 + 4]
    call xrealloc
    mov  [users], rax
    xor  ARG1d, ARG1d
    lea  ARG2, [r12 * 8 + 8]
    call xrealloc
    mov  [fill], rax
    mov  rdi, rax
    mov  rsi, [user_start]
    lea  rcx, [r12 + 1]
    rep  movsq
    ; fill in the reverse edges (same register allocation as counting, rbx = fill, rdx = users)
    mov  r8, [dep_vec + V_PTR]
    mov  r10, [cells]
    mov  r11, [dep_start]
    mov  rbx, [fill]
    mov  rdx, [users]
    xor  r15d, r15d
.edge_cell:
    cmp  r15, r12
    jae  .edges_done
    mov  rsi, [r11 + r15 * 8]
    mov  rdi, [r11 + r15 * 8 + 8]
.edge_dep:
    cmp  rsi, rdi
    jae  .edge_next_cell
    movsxd rax, dword [r8 + rsi * 4]
    imul rcx, rax, C_SIZE
    cmp  dword [r10 + rcx + C_ROOT], 0
    jl   .edge_skip
    mov  rcx, [rbx + rax * 8]
    mov  [rdx + rcx * 4], r15d
    inc  qword [rbx + rax * 8]
.edge_skip:
    inc  rsi
    jmp  .edge_dep
.edge_next_cell:
    inc  r15
    jmp  .edge_cell
.edges_done:
    xor  ARG1d, ARG1d
    lea  ARG2, [r12 * 4 + 4]
    call xrealloc
    mov  [queue], rax

    ; the queue starts with the formula cells that wait for nothing
    ; Register allocation: r13 head, r15 tail, r14 cell record, rbx user cursor.
    xor  r13d, r13d
    xor  r15d, r15d
    xor  ecx, ecx
.seed:
    cmp  rcx, r12
    jae  .run
    imul rdx, rcx, C_SIZE
    add  rdx, [cells]
    cmp  dword [rdx + C_ROOT], 0
    jl   .seed_next
    cmp  dword [rdx + C_WAIT], 0
    jne  .seed_next
    mov  rax, [queue]
    mov  [rax + r15 * 4], ecx
    inc  r15
.seed_next:
    inc  rcx
    jmp  .seed
.run:
    cmp  r13, r15
    jae  .finish
    mov  rax, [queue]
    movsxd rbx, dword [rax + r13 * 4]
    inc  r13
    imul r14, rbx, C_SIZE
    add  r14, [cells]
    mov  ARG1d, [r14 + C_ROOT]
    call eval
    movsd [r14 + C_VAL], xmm0
    mov  [r14 + C_ERR], eax
    mov  dword [r14 + C_DONE], 1
    mov  rax, [user_start]              ; release the users
    mov  rcx, [rax + rbx * 8 + 8]
    mov  rbx, [rax + rbx * 8]
    mov  rdx, [users]
    mov  r8, [cells]
    mov  r9, [queue]
.release:
    cmp  rbx, rcx
    jae  .run
    movsxd rax, dword [rdx + rbx * 4]
    imul r10, rax, C_SIZE
    dec  dword [r8 + r10 + C_WAIT]
    jnz  .release_next
    mov  [r9 + r15 * 4], eax
    inc  r15
.release_next:
    inc  rbx
    jmp  .release

    ; cells the queue never reached are #CYCLE; count the errors
    ; Register allocation: r13 errors, r15 cycles.
.finish:
    xor  r13d, r13d
    xor  r15d, r15d
    xor  ecx, ecx
.tally:
    cmp  rcx, r12
    jae  .report
    imul rdx, rcx, C_SIZE
    add  rdx, [cells]
    cmp  dword [rdx + C_DONE], 0
    jne  .tally_error
    mov  dword [rdx + C_ERR], E_CYCLE
    mov  qword [rdx + C_VAL], 0
    inc  r15
.tally_error:
    cmp  dword [rdx + C_ERR], 0
    je   .tally_next
    inc  r13
.tally_next:
    inc  rcx
    jmp  .tally

.report:
    lea  ARG1, [fmt_counts]
    mov  ARG2, r12
    mov  ARG3, [n_formulas]
    xor  eax, eax
    CCALL printf
    lea  ARG1, [fmt_errors]
    mov  ARG2, r13
    mov  ARG3, r15
    xor  eax, eax
    CCALL printf
    xor  r13d, r13d                     ; every 97th cell in file order
.cell_line:
    cmp  r13, r12
    jae  .columns
    imul r14, r13, C_SIZE
    add  r14, [cells]
    lea  ARG1, [fmt_cell]
    mov  ARG2d, [r14 + C_REFLEN]
    mov  ARG3, [r14 + C_REF]
    xor  eax, eax
    CCALL printf
    mov  ARG1d, [r14 + C_ERR]
    lea  ARG2, [newline]
    movsd xmm0, [r14 + C_VAL]
    call print_value
    add  r13, 97
    jmp  .cell_line

    ; column sums: cells sorted by (column, row), summed in that order
    ; Register allocation: r13 position in order, r14 the column's first cell, r15 its errors,
    ; rbx the column; local: the sum.
.columns:
    xor  ARG1d, ARG1d
    lea  ARG2, [r12 * 4 + 4]
    call xrealloc
    mov  [order], rax
    xor  ecx, ecx
.order_init:
    cmp  rcx, r12
    jae  .order_ready
    mov  [rax + rcx * 4], ecx
    inc  rcx
    jmp  .order_init
.order_ready:
    mov  ARG1, rax
    mov  ARG2, r12
    mov  ARG3d, 4
    lea  ARG4, [cmp_cells]
    CCALL qsort
    xor  r13d, r13d
.column:
    cmp  r13, r12
    jae  .done
    mov  rax, [order]
    movsxd r14, dword [rax + r13 * 4]
    imul r14, r14, C_SIZE
    add  r14, [cells]
    mov  rbx, [r14 + C_COL]
    xorpd xmm0, xmm0
    movsd [rsp + LOCALS], xmm0
    xor  r15d, r15d
.column_cell:
    cmp  r13, r12
    jae  .column_done
    mov  rax, [order]
    movsxd rcx, dword [rax + r13 * 4]
    imul rcx, rcx, C_SIZE
    add  rcx, [cells]
    cmp  [rcx + C_COL], rbx
    jne  .column_done
    cmp  dword [rcx + C_ERR], 0
    je   .column_add
    inc  r15
    jmp  .column_next
.column_add:
    movsd xmm0, [rsp + LOCALS]
    addsd xmm0, [rcx + C_VAL]
    movsd [rsp + LOCALS], xmm0
.column_next:
    inc  r13
    jmp  .column_cell
.column_done:
    lea  ARG1, [fmt_col]
    mov  ARG2d, [r14 + C_COLLEN]
    mov  ARG3, [r14 + C_REF]
    xor  eax, eax
    CCALL printf
    xor  ARG1d, ARG1d
    lea  ARG2, [empty]
    movsd xmm0, [rsp + LOCALS]
    call print_value
    lea  ARG1, [fmt_errs]
    mov  ARG2, r15
    xor  eax, eax
    CCALL printf
    jmp  .column
.done:
    xor  eax, eax
    FUNC_END
