! Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
!
! Approach: A, B and C are 2-D real64 arrays. Fortran stores arrays column-major, so the spec's
! "row-major fill" is done with the column index j varying fastest: a(i, j) for i = row.
! The product uses the j-k-i loop order, so the innermost loop walks down a column of C and
! A (contiguous memory) while b(k, j) stays constant - the cache-friendly order for Fortran.
!
! Notes: the MATMUL intrinsic exists (and gfortran may call an optimised library routine for
! it), but the task asks for an explicit triple loop, so it is deliberately not used.
program matmul_task
    use, intrinsic :: iso_fortran_env, only: int64, real64
    implicit none
    integer(int64), parameter :: MODULUS = 2147483647_int64
    character(len=32) :: arg
    integer :: n, i, j, k
    integer(int64) :: state
    real(real64), allocatable :: a(:, :), b(:, :), c(:, :)
    real(real64) :: bkj, trace, total

    call get_command_argument(1, arg)
    read (arg, *) n
    allocate (a(n, n), b(n, n), c(n, n))

    state = 42
    call fill(a)
    call fill(b)

    c = 0.0_real64
    do j = 1, n
        do k = 1, n
            bkj = b(k, j)
            do i = 1, n
                c(i, j) = c(i, j) + a(i, k) * bkj
            end do
        end do
    end do

    trace = 0.0_real64
    do i = 1, n
        trace = trace + c(i, i)
    end do
    total = sum(c)

    print '(a,f0.6)', 'trace=', trace
    print '(a,f0.6)', 'sum=', total

contains

    ! Fill m in row-major order from the shared Park-Miller LCG (state is host-associated).
    subroutine fill(m)
        real(real64), intent(out) :: m(:, :)
        integer :: row, col
        do row = 1, n
            do col = 1, n
                state = mod(state * 48271_int64, MODULUS)
                m(row, col) = real(state, real64) / real(MODULUS, real64)
            end do
        end do
    end subroutine fill

end program matmul_task
