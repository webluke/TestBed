! Task: primes - Sieve of Eratosthenes up to N.
!
! Approach: an allocatable array of N+1 one-byte logicals indexed from 0, so sieve(i) is the flag
! for the number i. Multiples are cleared with an array-section assignment
! sieve(i*i : n : i) = .false., Fortran's native strided-slice syntax.
! The count, sum and largest prime are then collected in one pass.
!
! Notes: Fortran arrays may start at any index (here 0). The sum needs a 64-bit integer, so
! int64 from the standard module iso_fortran_env is used for all counters.
program primes
    use, intrinsic :: iso_fortran_env, only: int64
    implicit none
    character(len=32) :: arg
    integer(int64) :: n, i, count, total, last
    logical(kind=1), allocatable :: sieve(:)

    call get_command_argument(1, arg)
    read (arg, *) n

    allocate (sieve(0:n))
    sieve = .true.
    sieve(0:min(1_int64, n)) = .false.

    i = 2
    do while (i * i <= n)
        if (sieve(i)) sieve(i * i:n:i) = .false.
        i = i + 1
    end do

    count = 0
    total = 0
    last = 0
    do i = 2, n
        if (sieve(i)) then
            count = count + 1
            total = total + i
            last = i
        end if
    end do

    print '(a,i0)', 'count=', count
    print '(a,i0)', 'sum=', total
    print '(a,i0)', 'last=', last
end program primes
