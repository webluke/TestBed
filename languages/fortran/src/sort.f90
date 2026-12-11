! Task: sort - generate N LCG integers, sort them ascending, print statistics.
!
! Approach: Fortran has no growable list, so (as the spec allows) a plain allocatable array of
! size N is used. Fortran also has NO sort in its standard library, so this file implements one:
! a quicksort with median-of-three pivot selection and Hoare-style partitioning, which recurses
! into the smaller part and loops on the larger one (so the recursion depth is O(log N)), and
! finishes partitions of <= 16 elements with insertion sort.
!
! Notes: every LCG value is below 2^31, so the array uses 32-bit integers (half the memory of
! int64); the LCG itself and the checksum use int64 arithmetic.
program sort_task
    use, intrinsic :: iso_fortran_env, only: int32, int64
    implicit none
    integer(int64), parameter :: MODULUS = 2147483647_int64
    integer, parameter :: CUTOFF = 16
    character(len=32) :: arg
    integer :: n, i
    integer(int64) :: state, checksum
    integer(int32), allocatable :: v(:)

    call get_command_argument(1, arg)
    read (arg, *) n
    allocate (v(n))

    state = 12345
    do i = 1, n
        state = mod(state * 48271_int64, MODULUS)
        v(i) = int(state, int32)
    end do

    call quicksort(v, 1, n)

    ! The spec's indexes are zero-based: element i here has index i-1.
    checksum = 0
    do i = 1, n
        checksum = checksum + int(mod(v(i), 1000), int64) * int(mod(i - 1, 1000), int64)
    end do

    print '(a,i0)', 'min=', v(1)
    print '(a,i0)', 'max=', v(n)
    print '(a,i0)', 'median=', v(n / 2 + 1)
    print '(a,i0)', 'checksum=', checksum

contains

    ! Sort v(lo:hi) in place.
    recursive subroutine quicksort(v, lo_in, hi_in)
        integer(int32), intent(inout) :: v(:)
        integer, value :: lo_in, hi_in
        integer :: lo, hi, i, j, mid
        integer(int32) :: pivot, tmp

        lo = lo_in
        hi = hi_in
        do while (hi - lo > CUTOFF)
            ! Median of three: order v(lo) <= v(mid) <= v(hi) and use v(mid) as the pivot.
            mid = lo + (hi - lo) / 2
            if (v(mid) < v(lo)) call swap(v(mid), v(lo))
            if (v(hi) < v(lo)) call swap(v(hi), v(lo))
            if (v(hi) < v(mid)) call swap(v(hi), v(mid))
            pivot = v(mid)

            ! Partition: afterwards v(lo:j) <= pivot and v(i:hi) >= pivot.
            i = lo
            j = hi
            do while (i <= j)
                do while (v(i) < pivot)
                    i = i + 1
                end do
                do while (v(j) > pivot)
                    j = j - 1
                end do
                if (i <= j) then
                    tmp = v(i); v(i) = v(j); v(j) = tmp
                    i = i + 1
                    j = j - 1
                end if
            end do

            ! Recurse into the smaller side, keep looping on the larger one.
            if (j - lo < hi - i) then
                call quicksort(v, lo, j)
                lo = i
            else
                call quicksort(v, i, hi)
                hi = j
            end if
        end do

        ! Insertion sort for the small remainder.
        do i = lo + 1, hi
            tmp = v(i)
            j = i - 1
            do while (j >= lo)
                if (v(j) <= tmp) exit
                v(j + 1) = v(j)
                j = j - 1
            end do
            v(j + 1) = tmp
        end do
    end subroutine quicksort

    subroutine swap(x, y)
        integer(int32), intent(inout) :: x, y
        integer(int32) :: t
        t = x; x = y; y = t
    end subroutine swap

end program sort_task
