! Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
!
! Approach: both files are opened with access='stream', form='unformatted' (Fortran 2003's
! byte-stream I/O, no record markers). Fortran has no "read up to N bytes and tell me how many"
! call, so the file size is taken from INQUIRE and each chunk reads exactly
! min(65536, bytes remaining). The CRC-32 table and update loop are written by hand.
!
! Notes: Fortran has no unsigned integers, so the 32-bit CRC lives in an int64 and only its low
! 32 bits are ever set; ishft is a logical (zero-filling) shift. Bytes are read as int8
! (signed), and masking with 255 after the XOR recovers the unsigned byte value. The Z edit
! descriptor prints upper-case hex digits, so the result is lower-cased by hand.
program fileio
    use, intrinsic :: iso_fortran_env, only: int8, int64
    implicit none
    integer, parameter :: CHUNK = 65536
    integer(int64), parameter :: POLY = int(z'EDB88320', int64), MASK32 = int(z'FFFFFFFF', int64)
    character(len=4096) :: src, dst
    character(len=8) :: hex
    integer(int8) :: buf(CHUNK)
    integer(int64) :: table(0:255), crc, total, fsize, remaining, c
    integer :: uin, uout, k, j, n, bit

    call get_command_argument(1, src)
    call get_command_argument(2, dst)

    ! Build the CRC table.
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

    open (newunit=uin, file=trim(src), access='stream', form='unformatted', status='old', &
          action='read')
    open (newunit=uout, file=trim(dst), access='stream', form='unformatted', status='replace', &
          action='write')
    inquire (unit=uin, size=fsize)

    crc = MASK32
    total = 0
    remaining = fsize
    do while (remaining > 0)
        k = int(min(int(CHUNK, int64), remaining))
        read (uin) buf(1:k)
        do j = 1, k
            crc = ieor(table(iand(ieor(crc, int(buf(j), int64)), 255_int64)), ishft(crc, -8))
        end do
        write (uout) buf(1:k)
        total = total + k
        remaining = remaining - k
    end do
    close (uin)
    close (uout)
    crc = ieor(crc, MASK32)

    write (hex, '(z8.8)') crc
    do j = 1, 8
        if (hex(j:j) >= 'A' .and. hex(j:j) <= 'F') hex(j:j) = achar(iachar(hex(j:j)) + 32)
    end do
    print '(a,i0)', 'bytes=', total
    print '(a,a)', 'crc32=', hex
end program fileio
