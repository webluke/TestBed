; Task: sensor-decode - scan a binary telemetry stream for CRC-checked packets and report
; per-type statistics and the scan counters.
;
; Approach:
;   * The file is read with fread in chunks of 65,536 bytes into a window buffer. When fewer bytes
;     are left than the candidate at the current position needs (at most 13), the rest (at most 12
;     bytes) moves to the front of the buffer and the next chunk is read behind it. Only after a
;     read returns nothing are short candidates counted as truncated.
;   * The scan rule is the spec's, check by check. A gap counter goes up on the first skipped byte
;     after a valid packet (or at the start).
;   * CRC-16/CCITT-FALSE with a 256-entry table built at start-up from the polynomial:
;     crc = (crc << 8) ^ table[(crc >> 8) ^ byte].
;   * Seven fields (temperature, accel x/y/z, latitude, longitude, battery) each keep min, max and
;     an exact 64-bit sum; the mean is rounded half away from zero with integer arithmetic.
;   * The report is formatted here (signed integers and fixed-point values with the sign, the
;     integer part, '.', and zero-padded decimals) into one buffer printed with printf("%s").
;
; Assembly notes: the C runtime provides fopen/fread/fclose and printf; scanning, the CRC and all
; number formatting are written here.

%include "abi.inc"

CEXTERN fopen, fread, fclose, printf, fputs, exit
%ifidn __OUTPUT_FORMAT__, win64
    CEXTERN __acrt_iob_func             ; for LOAD_STDERR (die)
%else
    CEXTERN stderr
%endif

CHUNK     equ 65536
SYNC      equ 0xA5
N_FIELDS  equ 7                         ; temp, ax, ay, az, lat, lon, battery
F_TEMP    equ 0
F_AX      equ 1
F_LAT     equ 4
F_BATT    equ 6

section RODATA
mode_rb:    db "rb", 0
fmt_s:      db "%s", 0
len_of_type: db 0, 2, 6, 8, 2           ; payload length per type 1..4
s_bytes:    db "bytes=", 0
s_packets:  db 10, "packets=", 0
s_temp:     db 10, "temperature count=", 0
s_accel:    db 10, "accel count=", 0
s_gps:      db 10, "gps count=", 0
s_batt:     db 10, "battery count=", 0
s_min:      db " min=", 0
s_max:      db " max=", 0
s_mean:     db " mean=", 0
s_x:        db " x=", 0
s_y:        db " y=", 0
s_z:        db " z=", 0
s_lat:      db " lat=", 0
s_lon:      db " lon=", 0
s_bad_hdr:  db 10, "bad_header=", 0
s_bad_crc:  db 10, "bad_crc=", 0
s_trunc:    db 10, "truncated=", 0
s_gaps:     db 10, "gaps=", 0
s_skipped:  db 10, "skipped_bytes=", 0
s_nl:       db 10, 0
err_open:   db "sensor-decode: cannot open the input", 10, 0
err_usage:  db "usage: sensor-decode input.bin", 10, 0

section .bss
alignb 16
buf:        resb CHUNK + 64             ; carry (< 16 bytes) + one chunk
crc_tab:    resw 256
alignb 8
fmin:       resq N_FIELDS
fmax:       resq N_FIELDS
fsum:       resq N_FIELDS
counts:     resq 5                      ; per type 1..4 (index 0 unused)
total_bytes: resq 1
packets:    resq 1
bad_header: resq 1
bad_crc:    resq 1
truncated:  resq 1
gaps:       resq 1
skipped:    resq 1
out:        resb 2048                   ; the report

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

; UPDATE field, reg: min/max/sum of a field with a sign-extended 64-bit value in reg.
%macro UPDATE 2
    cmp  %2, [fmin + (%1) * 8]
    jge  %%not_min
    mov  [fmin + (%1) * 8], %2
%%not_min:
    cmp  %2, [fmax + (%1) * 8]
    jle  %%not_max
    mov  [fmax + (%1) * 8], %2
%%not_max:
    add  [fsum + (%1) * 8], %2
%endmacro

; Register allocation in main:
;   rbx FILE*, r12 scan position, r13 end of the bytes in the buffer, r14 eof flag,
;   r15 "inside a gap" flag; rax/rcx/rdx/r8-r11 scratch.
main:
    FUNC_BEGIN 0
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

    ; CRC table: entry i = CRC register after shifting i << 8 through 8 rounds.
    lea  r8, [crc_tab]
    xor  ecx, ecx
.crc_entry:
    mov  eax, ecx
    shl  eax, 8
    mov  edx, 8
.crc_bit:
    add  ax, ax                         ; shift left; CF = old bit 15
    jnc  .crc_no_xor
    xor  ax, 0x1021
.crc_no_xor:
    dec  edx
    jnz  .crc_bit
    mov  [r8 + rcx * 2], ax
    inc  ecx
    cmp  ecx, 256
    jb   .crc_entry

    ; min/max start values
    xor  ecx, ecx
    mov  rax, 0x7FFFFFFFFFFFFFFF
    mov  rdx, 0x8000000000000000
.init_field:
    lea  r8, [fmin]
    mov  [r8 + rcx * 8], rax
    lea  r8, [fmax]
    mov  [r8 + rcx * 8], rdx
    inc  ecx
    cmp  ecx, N_FIELDS
    jb   .init_field

    lea  r12, [buf]
    mov  r13, r12                       ; nothing in the buffer yet
    xor  r14d, r14d
    xor  r15d, r15d
    jmp  .refill

    ; ---- the scan ----------------------------------------------------------------------------
.scan:
    cmp  r12, r13
    jae  .refill_or_done
    cmp  byte [r12], SYNC
    jne  .skip
    mov  rcx, r13
    sub  rcx, r12                       ; bytes left
    cmp  rcx, 3
    jb   .short
    movzx eax, byte [r12 + 1]           ; type
    movzx edx, byte [r12 + 2]           ; length
    dec  eax
    cmp  eax, 3
    ja   .bad_header
    lea  r8, [len_of_type]
    movzx r9d, byte [r8 + rax + 1]      ; expected L
    cmp  edx, r9d
    jne  .bad_header
    lea  r10, [rdx + 5]                 ; packet size 3 + L + 2
    cmp  rcx, r10
    jb   .short
    ; CRC over type, length and payload (2 + L bytes)
    lea  r8, [crc_tab]
    mov  r11d, 0xFFFF
    lea  r9, [r12 + 1]
    lea  rcx, [r12 + rdx + 3]           ; end of the payload
.crc:
    movzx eax, byte [r9]
    mov  edx, r11d
    shr  edx, 8
    xor  eax, edx
    shl  r11d, 8
    movzx eax, word [r8 + rax * 2]
    xor  r11d, eax
    and  r11d, 0xFFFF
    inc  r9
    cmp  r9, rcx
    jb   .crc
    movzx eax, byte [rcx]               ; stored CRC, big-endian
    shl  eax, 8
    movzx edx, byte [rcx + 1]
    or   eax, edx
    cmp  eax, r11d
    jne  .bad_crc

    ; valid packet
    inc  qword [packets]
    xor  r15d, r15d
    movzx eax, byte [r12 + 1]
    lea  rcx, [counts]
    inc  qword [rcx + rax * 8]
    cmp  eax, 2
    je   .accel
    cmp  eax, 3
    je   .gps
    cmp  eax, 4
    je   .battery
    movsx rax, word [r12 + 3]           ; temperature
    UPDATE F_TEMP, rax
    jmp  .next_packet
.accel:
    movsx rax, word [r12 + 3]
    UPDATE F_AX, rax
    movsx rax, word [r12 + 5]
    UPDATE F_AX + 1, rax
    movsx rax, word [r12 + 7]
    UPDATE F_AX + 2, rax
    jmp  .next_packet
.gps:
    movsxd rax, dword [r12 + 3]
    UPDATE F_LAT, rax
    movsxd rax, dword [r12 + 7]
    UPDATE F_LAT + 1, rax
    jmp  .next_packet
.battery:
    movzx eax, word [r12 + 3]
    UPDATE F_BATT, rax
.next_packet:
    add  r12, r10
    jmp  .scan

.short:                                 ; not enough bytes: read more first, unless at the end
    test r14, r14
    jz   .refill
    inc  qword [truncated]
    jmp  .skip
.bad_header:
    inc  qword [bad_header]
    jmp  .skip
.bad_crc:
    inc  qword [bad_crc]
.skip:
    inc  qword [skipped]
    test r15d, r15d
    jnz  .in_gap
    inc  qword [gaps]
    mov  r15d, 1
.in_gap:
    inc  r12
    jmp  .scan

.refill_or_done:
    test r14, r14
    jnz  .report
.refill:                                ; move the rest to the front, read the next chunk after it
    test r14, r14
    jnz  .report                        ; (not reached: .short only refills before the end)
    lea  rdi, [buf]
    mov  rsi, r12
    mov  rcx, r13
    sub  rcx, r12
    rep  movsb
    mov  r12, rdi                       ; r12 = end of the carried bytes for a moment
    mov  ARG1, r12
    mov  ARG2d, 1
    mov  ARG3d, CHUNK
    mov  ARG4, rbx
    CCALL fread
    add  [total_bytes], rax
    lea  r13, [r12 + rax]
    lea  r12, [buf]
    test rax, rax
    jnz  .scan
    mov  r14d, 1                        ; end of file: now short candidates are truncated
    jmp  .scan

    ; ---- report ------------------------------------------------------------------------------
.report:
    mov  ARG1, rbx
    CCALL fclose
    lea  rdi, [out]
    lea  rsi, [s_bytes]
    call put_cstr
    mov  rax, [total_bytes]
    call put_int
    lea  rsi, [s_packets]
    call put_cstr
    mov  rax, [packets]
    call put_int

    ; temperature
    lea  rsi, [s_temp]
    mov  r12d, 1
    call put_count
    jz   .accel_line
    lea  rsi, [s_min]
    call put_cstr
    mov  rax, [fmin + F_TEMP * 8]
    mov  ecx, 2
    call put_fixed
    lea  rsi, [s_max]
    call put_cstr
    mov  rax, [fmax + F_TEMP * 8]
    mov  ecx, 2
    call put_fixed
    lea  rsi, [s_mean]
    call put_cstr
    mov  ecx, F_TEMP
    call field_mean
    mov  ecx, 2
    call put_fixed
.accel_line:
    lea  rsi, [s_accel]
    mov  r12d, 2
    call put_count
    jz   .gps_line
    lea  rsi, [s_x]
    mov  r13d, F_AX
    xor  r14d, r14d
    call put_triple
    lea  rsi, [s_y]
    mov  r13d, F_AX + 1
    call put_triple
    lea  rsi, [s_z]
    mov  r13d, F_AX + 2
    call put_triple
.gps_line:
    lea  rsi, [s_gps]
    mov  r12d, 3
    call put_count
    jz   .batt_line
    lea  rsi, [s_lat]
    mov  r13d, F_LAT
    mov  r14d, 7
    call put_triple
    lea  rsi, [s_lon]
    mov  r13d, F_LAT + 1
    call put_triple
.batt_line:
    lea  rsi, [s_batt]
    mov  r12d, 4
    call put_count
    jz   .counters
    lea  rsi, [s_min]
    call put_cstr
    mov  rax, [fmin + F_BATT * 8]
    call put_int
    lea  rsi, [s_max]
    call put_cstr
    mov  rax, [fmax + F_BATT * 8]
    call put_int
    lea  rsi, [s_mean]
    call put_cstr
    mov  ecx, F_BATT
    call field_mean
    call put_int
.counters:
    lea  rsi, [s_bad_hdr]
    call put_cstr
    mov  rax, [bad_header]
    call put_int
    lea  rsi, [s_bad_crc]
    call put_cstr
    mov  rax, [bad_crc]
    call put_int
    lea  rsi, [s_trunc]
    call put_cstr
    mov  rax, [truncated]
    call put_int
    lea  rsi, [s_gaps]
    call put_cstr
    mov  rax, [gaps]
    call put_int
    lea  rsi, [s_skipped]
    call put_cstr
    mov  rax, [skipped]
    call put_int
    lea  rsi, [s_nl]
    call put_cstr
    mov  byte [rdi], 0
    lea  ARG1, [fmt_s]
    lea  ARG2, [out]
    xor  eax, eax
    CCALL printf
    xor  eax, eax
    FUNC_END

; ---- formatting helpers: rdi is the write cursor; all are leaves -----------------------------

; put_cstr: copy the NUL-terminated string at rsi. Clobbers rax, rsi.
put_cstr:
    mov  al, [rsi]
    test al, al
    jz   .done
    mov  [rdi], al
    inc  rsi
    inc  rdi
    jmp  put_cstr
.done:
    ret

; put_count: rsi = line prefix ("\n<name> count="), r12 = type. Writes the prefix and the
; count; ZF set if the count is 0. Clobbers rax, rcx, rdx, rsi, r8, r9.
put_count:
    call put_cstr
    lea  rax, [counts]
    mov  rax, [rax + r12 * 8]
    call put_int
    lea  rax, [counts]
    cmp  qword [rax + r12 * 8], 0
    ret

; field_mean: ecx = field, r12 = its type. Returns rax = the sum / count rounded half away from
; zero: q = (2|sum| + count) div (2 count), negated for a negative sum. Clobbers rcx, rdx, r8.
field_mean:
    lea  rax, [fsum]
    mov  rax, [rax + rcx * 8]
    lea  r8, [counts]
    mov  r8, [r8 + r12 * 8]
    mov  rcx, rax                       ; keep the sign
    test rax, rax
    jns  .positive
    neg  rax
.positive:
    add  rax, rax
    add  rax, r8
    add  r8, r8
    xor  edx, edx
    div  r8
    test rcx, rcx
    jns  .done
    neg  rax
.done:
    ret

; put_triple: rsi = " x=" label, r13 = field, r12 = type, r14 = decimals (0 = plain integer).
; Writes label min/max/mean. Clobbers rax, rcx, rdx, rsi, r8, r9, r10, r11.
put_triple:
    call put_cstr
    lea  rax, [fmin]
    mov  rax, [rax + r13 * 8]
    call .value
    mov  byte [rdi], '/'
    inc  rdi
    lea  rax, [fmax]
    mov  rax, [rax + r13 * 8]
    call .value
    mov  byte [rdi], '/'
    inc  rdi
    mov  ecx, r13d
    call field_mean
.value:
    test r14d, r14d
    jz   put_int
    mov  ecx, r14d
    jmp  put_fixed

; put_int: rax = signed value. Clobbers rax, rcx, rdx, r8, r9.
put_int:
    test rax, rax
    jns  put_uint
    mov  byte [rdi], '-'
    inc  rdi
    neg  rax
; put_uint: rax = unsigned value, written in decimal (divide by 10 via the reciprocal).
put_uint:
    sub  rsp, 24
    lea  r8, [rsp + 24]
    mov  r9, 0xCCCCCCCCCCCCCCCD         ; ceil(2^67 / 10)
.digit:
    mov  rcx, rax
    mul  r9
    shr  rdx, 3                         ; rdx = value / 10
    lea  rax, [rdx + rdx * 4]
    add  rax, rax
    sub  rcx, rax
    add  cl, '0'
    dec  r8
    mov  [r8], cl
    mov  rax, rdx
    test rax, rax
    jnz  .digit
    lea  rcx, [rsp + 24]
.copy:
    mov  al, [r8]
    mov  [rdi], al
    inc  rdi
    inc  r8
    cmp  r8, rcx
    jb   .copy
    add  rsp, 24
    ret

; put_fixed: rax = signed value in units of 10^-ecx; writes [-]int.frac with ecx decimals.
; Clobbers rax, rcx, rdx, r8, r9, r10, r11.
put_fixed:
    test rax, rax
    jns  .abs
    mov  byte [rdi], '-'
    inc  rdi
    neg  rax
.abs:
    mov  r11d, ecx                      ; decimals
    mov  r10d, 1
.scale:
    imul r10, r10, 10
    dec  ecx
    jnz  .scale
    xor  edx, edx
    div  r10
    push rdx
    call put_uint
    pop  rax
    mov  byte [rdi], '.'
    inc  rdi
    add  rdi, r11
    mov  r8, rdi
    mov  r9d, 10
.frac:
    xor  edx, edx
    div  r9
    add  dl, '0'
    dec  r8
    mov  [r8], dl
    dec  r11d
    jnz  .frac
    ret
