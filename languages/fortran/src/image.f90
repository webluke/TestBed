! Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
!
! Approach: the whole PPM is read into an int8 array with one unformatted stream read, and the
! ASCII header is parsed by hand. Images are 2-D arrays indexed (x, y): Fortran is column-major,
! so x varies fastest and the memory layout is exactly the row-major pixel order of the file.
! The blur is separable: a horizontal 3-tap sum per row, then a vertical 3-tap sum of those,
! then integer division by 9 (identical to summing the 9 neighbours directly). Edge clamping
! uses max/min on the neighbour coordinates.
!
! Notes: Fortran has no unsigned bytes. Input bytes are int8 and are widened with
! iand(int(b), 255); output values 128..255 are stored into int8 by subtracting 256, which
! has the same bit pattern. Integer division of non-negative values truncates = floors.
program image
    use, intrinsic :: iso_fortran_env, only: int8, int64
    implicit none
    character(len=4096) :: src, dst
    character(len=64) :: header
    integer(int8), allocatable :: raw(:), outb(:, :)
    integer, allocatable :: gray(:, :), hsum(:, :)
    integer :: u, fsize, pos, w, h, maxval, x, y, p, r, g, b, v
    integer(int64) :: total, weighted, idx

    call get_command_argument(1, src)
    call get_command_argument(2, dst)

    open (newunit=u, file=trim(src), access='stream', form='unformatted', status='old', &
          action='read')
    inquire (unit=u, size=fsize)
    allocate (raw(fsize))
    read (u) raw
    close (u)

    ! Header: "P6" <ws> width <ws> height <ws> maxval <one ws byte> pixels
    if (raw(1) /= iachar('P', int8) .or. raw(2) /= iachar('6', int8)) error stop 'not a binary PPM'
    pos = 3
    w = next_int()
    h = next_int()
    maxval = next_int()
    pos = pos + 1                                ! the single whitespace byte after maxval

    ! Grayscale with integer math.
    allocate (gray(0:w - 1, 0:h - 1), hsum(0:w - 1, 0:h - 1), outb(0:w - 1, 0:h - 1))
    p = pos
    do y = 0, h - 1
        do x = 0, w - 1
            r = iand(int(raw(p)), 255)
            g = iand(int(raw(p + 1)), 255)
            b = iand(int(raw(p + 2)), 255)
            gray(x, y) = (299 * r + 587 * g + 114 * b) / 1000
            p = p + 3
        end do
    end do

    ! Horizontal 3-tap sums with clamped edges.
    do y = 0, h - 1
        do x = 0, w - 1
            hsum(x, y) = gray(max(x - 1, 0), y) + gray(x, y) + gray(min(x + 1, w - 1), y)
        end do
    end do

    ! Vertical 3-tap sums, divide by 9, and accumulate the checksums.
    total = 0
    weighted = 0
    idx = 0
    do y = 0, h - 1
        do x = 0, w - 1
            v = (hsum(x, max(y - 1, 0)) + hsum(x, y) + hsum(x, min(y + 1, h - 1))) / 9
            outb(x, y) = int(merge(v - 256, v, v > 127), int8)
            total = total + v
            weighted = weighted + int(v, int64) * (mod(idx, 251_int64) + 1)
            idx = idx + 1
        end do
    end do

    write (header, '(a,i0,a,i0,a)') 'P5'//achar(10), w, ' ', h, achar(10)//'255'//achar(10)
    open (newunit=u, file=trim(dst), access='stream', form='unformatted', status='replace', &
          action='write')
    write (u) header(1:len_trim(header)), outb
    close (u)

    print '(a,i0)', 'width=', w
    print '(a,i0)', 'height=', h
    print '(a,i0)', 'sum=', total
    print '(a,i0)', 'weighted=', weighted

contains

    ! Skip whitespace, then parse an unsigned ASCII decimal starting at raw(pos).
    integer function next_int()
        integer :: c
        do while (is_space(raw(pos)))
            pos = pos + 1
        end do
        next_int = 0
        do
            c = int(raw(pos))
            if (c < iachar('0') .or. c > iachar('9')) exit
            next_int = next_int * 10 + (c - iachar('0'))
            pos = pos + 1
        end do
    end function next_int

    logical function is_space(byte)
        integer(int8), intent(in) :: byte
        is_space = byte == 32 .or. byte == 9 .or. byte == 10 .or. byte == 13
    end function is_space

end program image
