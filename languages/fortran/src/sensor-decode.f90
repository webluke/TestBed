! Task: sensor-decode - decode a binary sensor packet stream with resynchronisation.
!
! Approach:
!   * The file is read with unformatted stream READs of 65,536 bytes (the last one shorter; the
!     size comes from INQUIRE because a stream read cannot report a short read) into a character
!     buffer; before each read the unscanned tail (less than one packet) is moved to the front, so
!     memory stays bounded and packets may straddle chunk boundaries. ICHAR gives each byte as
!     0..255 (Fortran has no unsigned integers).
!   * The scan follows the spec's rule exactly: a byte other than 0xA5 is skipped (INDEX jumps to
!     the next sync byte); a 0xA5 byte starts a candidate that is truncated, has a bad header, a
!     bad CRC, or is valid and taken whole. A rejected candidate costs one byte. Skipped bytes
!     are counted and grouped into gaps.
!   * The CRC-16/CCITT-FALSE is hand-written and table-driven (256 entries), with IAND/IEOR/ISHFT
!     on default integers. Payload fields are assembled from bytes (little-endian) and sign-
!     extended by hand; statistics are int64 min/max/sum per field, and the mean is rounded half
!     away from zero in integers.
program sensor_decode
    use, intrinsic :: iso_fortran_env, only: int64
    implicit none
    integer, parameter :: CHUNK = 65536, MAX_PACKET = 13
    character(len=4096) :: path
    character(len=CHUNK + MAX_PACKET) :: buf
    integer :: crc_table(0:255)
    integer :: u, fsize, next_read, nread, blen, pos, avail, ptype, plen, nxt, i, c, k, p
    integer(int64) :: counts(4), bad_header, bad_crc, truncated, gaps, skipped
    ! fields: 1 temp, 2-4 accel x y z, 5-6 gps lat lon, 7 battery
    integer(int64) :: lo(7), hi(7), total(7)
    logical :: in_gap, eof
    character(len=:), allocatable :: line

    ! CRC table
    do i = 0, 255
        c = ishft(i, 8)
        do k = 1, 8
            if (iand(c, int(z'8000')) /= 0) then
                c = ieor(ishft(c, 1), int(z'1021'))
            else
                c = ishft(c, 1)
            end if
        end do
        crc_table(i) = iand(c, int(z'FFFF'))
    end do

    counts = 0; bad_header = 0; bad_crc = 0; truncated = 0; gaps = 0; skipped = 0
    lo = huge(1_int64); hi = -huge(1_int64); total = 0
    in_gap = .false.

    call get_command_argument(1, path)
    open (newunit=u, file=trim(path), access='stream', form='unformatted', status='old', action='read')
    inquire (unit=u, size=fsize)
    next_read = 1
    blen = 0
    pos = 1
    eof = fsize == 0
    do
        ! keep at least one whole packet of look-ahead unless the file has ended
        if (.not. eof .and. blen - pos + 1 < MAX_PACKET) then
            buf(1:blen - pos + 1) = buf(pos:blen)
            blen = blen - pos + 1
            pos = 1
            nread = min(CHUNK, fsize - next_read + 1)
            read (u, pos=next_read) buf(blen + 1:blen + nread)
            next_read = next_read + nread
            blen = blen + nread
            eof = next_read > fsize
            cycle
        end if
        if (pos > blen) exit
        if (ichar(buf(pos:pos)) /= 165) then
            nxt = index(buf(pos:blen), achar(165))
            if (nxt == 0) then
                call skip(blen - pos + 1)
            else
                call skip(nxt - 1)
            end if
            cycle
        end if
        ! a candidate packet at pos
        avail = blen - pos + 1
        if (avail < 3) then
            truncated = truncated + 1
            call skip(1)
            cycle
        end if
        ptype = byte(pos + 1)
        select case (ptype)
        case (1); plen = 2
        case (2); plen = 6
        case (3); plen = 8
        case (4); plen = 2
        case default; plen = -1
        end select
        if (plen /= byte(pos + 2)) then
            bad_header = bad_header + 1
            call skip(1)
        else if (avail < 3 + plen + 2) then
            truncated = truncated + 1
            call skip(1)
        else if (crc16(pos + 1, pos + 2 + plen) /= ior(ishft(byte(pos + 3 + plen), 8), byte(pos + 4 + plen))) then
            bad_crc = bad_crc + 1
            call skip(1)
        else
            p = pos + 3
            counts(ptype) = counts(ptype) + 1
            select case (ptype)
            case (1)
                call add(1, s16(p))
            case (2)
                call add(2, s16(p)); call add(3, s16(p + 2)); call add(4, s16(p + 4))
            case (3)
                call add(5, s32(p)); call add(6, s32(p + 4))
            case (4)
                call add(7, int(u16(p), int64))
            end select
            pos = pos + 3 + plen + 2
            in_gap = .false.
        end if
    end do
    close (u)

    print '(a,i0)', 'bytes=', fsize
    print '(a,i0)', 'packets=', sum(counts)
    if (counts(1) > 0) then
        line = 'temperature count=' // itoa(counts(1)) // ' min=' // fixed(lo(1), 2) // ' max=' // fixed(hi(1), 2) &
               // ' mean=' // fixed(mean(1, counts(1)), 2)
    else
        line = 'temperature count=0'
    end if
    print '(a)', line
    if (counts(2) > 0) then
        line = 'accel count=' // itoa(counts(2)) // ' x=' // triple(2, counts(2), 0) // ' y=' // triple(3, counts(2), 0) &
               // ' z=' // triple(4, counts(2), 0)
    else
        line = 'accel count=0'
    end if
    print '(a)', line
    if (counts(3) > 0) then
        line = 'gps count=' // itoa(counts(3)) // ' lat=' // triple(5, counts(3), 7) // ' lon=' // triple(6, counts(3), 7)
    else
        line = 'gps count=0'
    end if
    print '(a)', line
    if (counts(4) > 0) then
        line = 'battery count=' // itoa(counts(4)) // ' min=' // itoa(lo(7)) // ' max=' // itoa(hi(7)) &
               // ' mean=' // itoa(mean(7, counts(4)))
    else
        line = 'battery count=0'
    end if
    print '(a)', line
    print '(a,i0)', 'bad_header=', bad_header
    print '(a,i0)', 'bad_crc=', bad_crc
    print '(a,i0)', 'truncated=', truncated
    print '(a,i0)', 'gaps=', gaps
    print '(a,i0)', 'skipped_bytes=', skipped

contains

    integer function byte(i)
        integer, intent(in) :: i
        byte = ichar(buf(i:i))
    end function byte

    integer function u16(i)                        ! little-endian unsigned 16-bit
        integer, intent(in) :: i
        u16 = ior(byte(i), ishft(byte(i + 1), 8))
    end function u16

    integer(int64) function s16(i)                 ! little-endian signed 16-bit
        integer, intent(in) :: i
        s16 = u16(i)
        if (s16 >= 32768) s16 = s16 - 65536
    end function s16

    integer(int64) function s32(i)                 ! little-endian signed 32-bit
        integer, intent(in) :: i
        s32 = ior(int(u16(i), int64), ishft(int(u16(i + 2), int64), 16))
        if (s32 >= 2147483648_int64) s32 = s32 - 4294967296_int64
    end function s32

    integer function crc16(from, to)               ! over buf(from:to)
        integer, intent(in) :: from, to
        integer :: i
        crc16 = int(z'FFFF')
        do i = from, to
            crc16 = ieor(iand(ishft(crc16, 8), int(z'FFFF')), crc_table(ieor(ishft(crc16, -8), byte(i))))
        end do
    end function crc16

    subroutine skip(n)
        integer, intent(in) :: n
        if (.not. in_gap) then
            gaps = gaps + 1
            in_gap = .true.
        end if
        skipped = skipped + n
        pos = pos + n
    end subroutine skip

    subroutine add(f, v)
        integer, intent(in) :: f
        integer(int64), intent(in) :: v
        lo(f) = min(lo(f), v)
        hi(f) = max(hi(f), v)
        total(f) = total(f) + v
    end subroutine add

    integer(int64) function mean(f, n)             ! sum / n rounded half away from zero
        integer, intent(in) :: f
        integer(int64), intent(in) :: n
        mean = (2 * abs(total(f)) + n) / (2 * n)
        if (total(f) < 0) mean = -mean
    end function mean

    function itoa(v) result(s)
        integer(int64), intent(in) :: v
        character(len=:), allocatable :: s
        character(len=24) :: b
        write (b, '(i0)') v
        s = trim(b)
    end function itoa

    ! v in units of 10**-d as a decimal string: -5, 2 -> "-0.05"
    function fixed(v, d) result(s)
        integer(int64), intent(in) :: v
        integer, intent(in) :: d
        character(len=:), allocatable :: s
        character(len=32) :: b
        integer(int64) :: scale
        scale = 10_int64**d
        write (b, '(i0,a,i0.' // achar(48 + d) // ')') abs(v) / scale, '.', mod(abs(v), scale)
        s = trim(b)
        if (v < 0) s = '-' // s
    end function fixed

    function triple(f, n, d) result(s)              ! min/max/mean; d = 0: plain integers
        integer, intent(in) :: f, d
        integer(int64), intent(in) :: n
        character(len=:), allocatable :: s
        if (d == 0) then
            s = itoa(lo(f)) // '/' // itoa(hi(f)) // '/' // itoa(mean(f, n))
        else
            s = fixed(lo(f), d) // '/' // fixed(hi(f), d) // '/' // fixed(mean(f, n), d)
        end if
    end function triple

end program sensor_decode
