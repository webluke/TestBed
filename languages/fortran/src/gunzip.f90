! Task: gunzip - decompress a single-member gzip file, verify its trailer, and report the
! original file name, the decompressed size, the number of LF bytes and the CRC-32.
!
! Approach:
!   * The whole .gz file is read into an int8 array with one stream read (access='stream').
!   * The gzip header (RFC 1952) is parsed by hand: magic, method 8, flags, then the optional
!     FEXTRA, FNAME, FCOMMENT and FHCRC fields.
!   * Fortran's standard library has no compression support, so inflate (RFC 1951) is written
!     here: stored, fixed-Huffman and dynamic-Huffman blocks, decompressed into one growable
!     output array (initial size = ISIZE from the trailer). Huffman codes are decoded with a
!     single lookup table per code: the next `maxlen` input bits (LSB-first, as deflate stores
!     them) index a table whose entry is symbol*16 + code length.
!   * The trailer CRC-32 (table-driven, as in `fileio`) and size are checked against the output;
!     a mismatch stops with an error. LF bytes are counted in the same pass.
!
! Notes: Fortran has no unsigned types. The bit buffer and the CRC live in int64 (only the low
! bits are used); bytes are int8 and widened with iand(int(b), 255). ishft is a logical shift.
! The Z edit descriptor prints upper-case hex digits, so the CRC is lower-cased by hand.
program gunzip
    use, intrinsic :: iso_fortran_env, only: int8, int32, int64, error_unit
    implicit none
    integer(int64), parameter :: POLY = int(z'EDB88320', int64), MASK32 = int(z'FFFFFFFF', int64)
    integer, parameter :: FHCRC = 2, FEXTRA = 4, FNAME = 8, FCOMMENT = 16

    ! Base values and extra-bit counts for length codes 257..285 and distance codes 0..29.
    integer, parameter :: LEN_BASE(0:28) = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, &
        31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    integer, parameter :: LEN_EXTRA(0:28) = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, &
        3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    integer, parameter :: DIST_BASE(0:29) = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, &
        129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    integer, parameter :: DIST_EXTRA(0:29) = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, &
        7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    ! Order in which code-length code lengths are stored in a dynamic block header.
    integer, parameter :: CL_ORDER(19) = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, &
        2, 14, 1, 15]

    character(len=4096) :: path
    character(len=:), allocatable :: origname
    character(len=8) :: hex
    integer(int8), allocatable :: inp(:), outb(:)
    integer(int64) :: insize, inpos, bitbuf, outlen, crc, want_crc, want_size, lines, table(0:255), c
    integer :: bitcnt, u, flags, k, bit, final, btype, n
    ! Huffman decode tables: entry = symbol * 16 + code length (0 = no such code).
    integer(int32), allocatable :: littab(:), disttab(:)
    integer :: litmax, distmax

    call get_command_argument(1, path)
    open (newunit=u, file=trim(path), access='stream', form='unformatted', status='old', &
          action='read')
    inquire (unit=u, size=insize)
    allocate (inp(insize))
    read (u) inp
    close (u)

    ! --- gzip header ---
    if (insize < 18) call fail('file too short for gzip')
    if (byte(1_int64) /= 31 .or. byte(2_int64) /= 139 .or. byte(3_int64) /= 8) &
        call fail('not a gzip/deflate file')
    flags = byte(4_int64)
    inpos = 11                                  ! 1-based index after the 10-byte fixed header
    if (iand(flags, FEXTRA) /= 0) inpos = inpos + 2 + byte(inpos) + 256 * byte(inpos + 1)
    origname = ''
    if (iand(flags, FNAME) /= 0) then
        do while (byte(inpos) /= 0)
            origname = origname // achar(byte(inpos))
            inpos = inpos + 1
        end do
        inpos = inpos + 1
    end if
    if (iand(flags, FCOMMENT) /= 0) then
        do while (byte(inpos) /= 0)
            inpos = inpos + 1
        end do
        inpos = inpos + 1
    end if
    if (iand(flags, FHCRC) /= 0) inpos = inpos + 2

    want_crc = le32(insize - 7)
    want_size = le32(insize - 3)
    allocate (outb(max(want_size, 1024_int64)))
    outlen = 0
    bitbuf = 0
    bitcnt = 0

    ! --- deflate blocks ---
    do
        final = getbits(1)
        btype = getbits(2)
        select case (btype)
        case (0)
            call stored_block()
        case (1)
            call fixed_tables()
            call huffman_block()
        case (2)
            call dynamic_tables()
            call huffman_block()
        case default
            call fail('invalid deflate block type')
        end select
        if (final == 1) exit
    end do

    ! --- trailer check: CRC-32 and size, and count LF bytes ---
    do n = 0, 255
        c = n
        do bit = 1, 8
            if (iand(c, 1_int64) /= 0) then
                c = ieor(POLY, ishft(c, -1))
            else
                c = ishft(c, -1)
            end if
        end do
        table(n) = c
    end do
    crc = MASK32
    lines = 0
    do inpos = 1, outlen
        k = iand(int(outb(inpos)), 255)
        if (k == 10) lines = lines + 1
        crc = ieor(table(iand(ieor(crc, int(k, int64)), 255_int64)), ishft(crc, -8))
    end do
    crc = ieor(crc, MASK32)
    if (crc /= want_crc .or. iand(outlen, MASK32) /= want_size) call fail('gzip trailer mismatch')

    write (hex, '(z8.8)') want_crc
    do k = 1, 8
        if (hex(k:k) >= 'A' .and. hex(k:k) <= 'F') hex(k:k) = achar(iachar(hex(k:k)) + 32)
    end do
    print '(a,a)', 'name=', origname
    print '(a,i0)', 'bytes=', outlen
    print '(a,i0)', 'lines=', lines
    print '(a,a)', 'crc32=', hex

contains

    subroutine fail(msg)
        character(len=*), intent(in) :: msg
        write (error_unit, '(a)') msg
        stop 1
    end subroutine fail

    ! Unsigned value of input byte i (1-based).
    integer function byte(i)
        integer(int64), intent(in) :: i
        if (i > insize) call fail('unexpected end of gzip data')
        byte = iand(int(inp(i)), 255)
    end function byte

    ! Little-endian 32-bit value starting at input byte i.
    integer(int64) function le32(i)
        integer(int64), intent(in) :: i
        le32 = byte(i) + ishft(int(byte(i + 1), int64), 8) + ishft(int(byte(i + 2), int64), 16) &
             + ishft(int(byte(i + 3), int64), 24)
    end function le32

    ! Fill the bit buffer to at least 57 bits. Past the end of the input it adds zero bits: the
    ! decoder may peek at a few of them near the end. A valid stream ends 8 bytes before the
    ! end of the file (the trailer), so running 16 bytes past it means a truncated stream.
    subroutine refill()
        do while (bitcnt <= 56)
            if (inpos > insize + 16) call fail('unexpected end of deflate data')
            if (inpos <= insize) bitbuf = ior(bitbuf, ishft(iand(int(inp(inpos), int64), 255_int64), bitcnt))
            inpos = inpos + 1
            bitcnt = bitcnt + 8
        end do
    end subroutine refill

    ! Take n bits (n <= 32), least significant bit first.
    integer function getbits(n)
        integer, intent(in) :: n
        if (bitcnt < n) call refill()
        getbits = int(iand(bitbuf, ishft(1_int64, n) - 1))
        bitbuf = ishft(bitbuf, -n)
        bitcnt = bitcnt - n
    end function getbits

    ! Make room for at least `extra` more output bytes.
    subroutine ensure(extra)
        integer(int64), intent(in) :: extra
        integer(int8), allocatable :: bigger(:)
        if (outlen + extra <= size(outb, kind=int64)) return
        allocate (bigger(max(2 * size(outb, kind=int64), outlen + extra)))
        bigger(1:outlen) = outb(1:outlen)
        call move_alloc(bigger, outb)
    end subroutine ensure

    ! Stored block: skip to a byte boundary, read LEN and NLEN, copy LEN bytes.
    subroutine stored_block()
        integer(int64) :: len, nlen
        ! Return the whole bytes still in the bit buffer to the input, then drop the partial byte.
        inpos = inpos - bitcnt / 8
        bitbuf = 0
        bitcnt = 0
        len = byte(inpos) + 256 * byte(inpos + 1)
        nlen = byte(inpos + 2) + 256 * byte(inpos + 3)
        if (ieor(len, nlen) /= 65535) call fail('stored block length check failed')
        inpos = inpos + 4
        if (inpos + len - 1 > insize) call fail('stored block runs past end of input')
        call ensure(len)
        outb(outlen + 1:outlen + len) = inp(inpos:inpos + len - 1)
        outlen = outlen + len
        inpos = inpos + len
    end subroutine stored_block

    ! Build a decode table from code lengths (canonical Huffman code, RFC 1951 3.2.2).
    subroutine build(lens, tab, maxlen)
        integer, intent(in) :: lens(0:)
        integer(int32), allocatable, intent(inout) :: tab(:)
        integer, intent(out) :: maxlen
        integer :: counts(0:15), next(0:15), sym, l, code, rev, i, step
        counts = 0
        do sym = 0, size(lens) - 1
            counts(lens(sym)) = counts(lens(sym)) + 1
        end do
        counts(0) = 0
        maxlen = 1
        do l = 1, 15
            if (counts(l) > 0) maxlen = l
        end do
        code = 0
        do l = 1, 15
            code = ishft(code + counts(l - 1), 1)
            next(l) = code
        end do
        if (allocated(tab)) deallocate (tab)
        allocate (tab(0:ishft(1, maxlen) - 1))
        tab = 0
        do sym = 0, size(lens) - 1
            l = lens(sym)
            if (l == 0) cycle
            code = next(l)
            next(l) = code + 1
            ! Deflate sends codes most-significant bit first, so index by the reversed code.
            rev = 0
            do i = 1, l
                rev = ior(ishft(rev, 1), iand(ishft(code, 1 - i), 1))
            end do
            step = ishft(1, l)
            do i = rev, ishft(1, maxlen) - 1, step
                tab(i) = sym * 16 + l
            end do
        end do
    end subroutine build

    ! Decode one symbol with table tab (maxlen bits wide).
    integer function decode(tab, maxlen)
        integer(int32), intent(in) :: tab(0:)
        integer, intent(in) :: maxlen
        integer :: e
        if (bitcnt < maxlen) call refill()
        e = tab(iand(int(bitbuf), ishft(1, maxlen) - 1))
        if (e == 0) call fail('invalid Huffman code')
        bitbuf = ishft(bitbuf, -iand(e, 15))
        bitcnt = bitcnt - iand(e, 15)
        decode = ishft(e, -4)
    end function decode

    subroutine fixed_tables()
        integer :: lens(0:287), dl(0:29)
        lens(0:143) = 8
        lens(144:255) = 9
        lens(256:279) = 7
        lens(280:287) = 8
        dl = 5
        call build(lens, littab, litmax)
        call build(dl, disttab, distmax)
    end subroutine fixed_tables

    ! Read the code-length code, then the literal/length and distance code lengths.
    subroutine dynamic_tables()
        integer :: hlit, hdist, hclen, i, sym, rep, prev, cl(0:18), lens(0:319), clmax
        integer(int32), allocatable :: cltab(:)
        hlit = getbits(5) + 257
        hdist = getbits(5) + 1
        hclen = getbits(4) + 4
        cl = 0
        do i = 1, hclen
            cl(CL_ORDER(i)) = getbits(3)
        end do
        call build(cl, cltab, clmax)
        i = 0
        lens = 0
        do while (i < hlit + hdist)
            sym = decode(cltab, clmax)
            if (sym < 16) then
                lens(i) = sym
                i = i + 1
                cycle
            end if
            prev = 0
            select case (sym)
            case (16)
                if (i == 0) call fail('repeat with no previous length')
                prev = lens(i - 1)
                rep = 3 + getbits(2)
            case (17)
                rep = 3 + getbits(3)
            case default
                rep = 11 + getbits(7)
            end select
            if (i + rep > hlit + hdist) call fail('too many code lengths')
            lens(i:i + rep - 1) = prev
            i = i + rep
        end do
        if (lens(256) == 0) call fail('no end-of-block code')
        call build(lens(0:hlit - 1), littab, litmax)
        call build(lens(hlit:hlit + hdist - 1), disttab, distmax)
    end subroutine dynamic_tables

    ! Decode literals and length/distance pairs until the end-of-block symbol (256).
    subroutine huffman_block()
        integer :: sym, len, dist, d
        integer(int64) :: from, j
        do
            sym = decode(littab, litmax)
            if (sym < 256) then
                if (outlen >= size(outb, kind=int64)) call ensure(1_int64)
                outlen = outlen + 1
                outb(outlen) = int(merge(sym - 256, sym, sym > 127), int8)  ! same bit pattern
            else if (sym == 256) then
                if (inpos - bitcnt / 8 > insize + 1) call fail('unexpected end of deflate data')
                return
            else
                sym = sym - 257
                if (sym > 28) call fail('invalid length code')
                len = LEN_BASE(sym) + getbits(LEN_EXTRA(sym))
                d = decode(disttab, distmax)
                if (d > 29) call fail('invalid distance code')
                dist = DIST_BASE(d) + getbits(DIST_EXTRA(d))
                if (dist > outlen) call fail('distance too far back')
                call ensure(int(len, int64))
                ! Byte by byte: the source may overlap the bytes being written (dist < len).
                from = outlen - dist
                do j = 1, len
                    outb(outlen + j) = outb(from + j)
                end do
                outlen = outlen + len
            end if
        end do
    end subroutine huffman_block

end program gunzip
