! Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
!
! Approach:
!   * The whole file is read into one deferred-length character variable with a single
!     unformatted stream read (access='stream' is Fortran 2003's byte-oriented file access).
!   * One pass lower-cases letters in place and splits the text into words. A word is never
!     copied: it is identified by its start position and length inside the buffer.
!   * Fortran's standard library has NO hash map, so this file implements one: open addressing
!     with linear probing over parallel arrays (start, length, hash, count), a power-of-two
!     capacity that doubles when it is half full, and the 32-bit FNV-1a hash.
!   * "Sort by count descending, then word ascending, take 10": Fortran has no sort either, so
!     the top 10 are selected with a bounded insertion sort (each distinct word is compared with
!     the current 10th place and inserted in order if it beats it). This gives exactly the
!     first 10 entries of the fully sorted list.
!
! Notes: FNV-1a is computed in int64 and masked to 32 bits after every step, because signed
! integer overflow is not allowed in standard Fortran. Character comparison (<) pads the
! shorter string with blanks; since words contain only letters (all > blank), that ordering is
! exactly byte-wise order with a prefix sorting first.
program wordfreq
    use, intrinsic :: iso_fortran_env, only: int32, int64
    implicit none
    integer(int64), parameter :: FNV_OFFSET = 2166136261_int64, FNV_PRIME = 16777619_int64
    integer(int64), parameter :: MASK32 = 4294967295_int64
    integer, parameter :: TOPN = 10

    character(len=:), allocatable :: text
    character(len=4096) :: path
    integer :: u, fsize, i, code, lc, start, ntop, k, slot
    integer(int64) :: h, total
    logical :: in_word

    ! Hash table (parallel arrays, 1-based slots; wstart = 0 marks an empty slot).
    integer :: cap, used
    integer(int32), allocatable :: wstart(:), wlen(:), wcount(:)
    integer(int64), allocatable :: whash(:)
    integer :: top(TOPN)

    call get_command_argument(1, path)
    open (newunit=u, file=trim(path), access='stream', form='unformatted', status='old', &
          action='read')
    inquire (unit=u, size=fsize)
    allocate (character(len=fsize) :: text)
    if (fsize > 0) read (u) text
    close (u)

    cap = 65536
    used = 0
    allocate (wstart(cap), wlen(cap), wcount(cap), whash(cap))
    wstart = 0

    ! Tokenise: lower-case letters in place, hash each word while scanning it.
    total = 0
    in_word = .false.
    start = 0
    h = 0
    do i = 1, fsize
        code = ichar(text(i:i))
        lc = ior(code, 32)                       ! 'A'..'Z' -> 'a'..'z', others unchanged or junk
        if (lc >= 97 .and. lc <= 122) then
            if (code /= lc) text(i:i) = achar(lc)
            if (.not. in_word) then
                in_word = .true.
                start = i
                h = FNV_OFFSET
            end if
            h = iand(ieor(h, int(lc, int64)) * FNV_PRIME, MASK32)
        else if (in_word) then
            in_word = .false.
            call add_word(start, i - start, h)
        end if
    end do
    if (in_word) call add_word(start, fsize + 1 - start, h)

    ! Select the top 10: top(1:ntop) is kept sorted best-first.
    ntop = 0
    do slot = 1, cap
        if (wstart(slot) == 0) cycle
        if (ntop == TOPN) then
            if (.not. better(slot, top(TOPN))) cycle
            k = TOPN
        else
            ntop = ntop + 1
            k = ntop
        end if
        ! Shift worse entries down one place, then insert at k.
        do while (k > 1)
            if (.not. better(slot, top(k - 1))) exit
            top(k) = top(k - 1)
            k = k - 1
        end do
        top(k) = slot
    end do

    print '(a,i0)', 'total=', total
    print '(a,i0)', 'unique=', used
    do k = 1, ntop
        slot = top(k)
        print '(a,1x,i0)', text(wstart(slot):wstart(slot) + wlen(slot) - 1), wcount(slot)
    end do

contains

    ! Count one occurrence of the word text(s : s+len-1) whose FNV-1a hash is hw.
    subroutine add_word(s, len, hw)
        integer, intent(in) :: s, len
        integer(int64), intent(in) :: hw
        integer :: p, e

        total = total + 1
        e = s + len - 1
        p = int(iand(hw, int(cap - 1, int64))) + 1
        do
            if (wstart(p) == 0) then
                wstart(p) = s
                wlen(p) = len
                whash(p) = hw
                wcount(p) = 1
                used = used + 1
                if (2 * used > cap) call grow()
                return
            end if
            if (whash(p) == hw .and. wlen(p) == len) then
                if (text(wstart(p):wstart(p) + len - 1) == text(s:e)) then
                    wcount(p) = wcount(p) + 1
                    return
                end if
            end if
            p = iand(p, cap - 1) + 1             ! next slot, wrapping cap -> 1
        end do
    end subroutine add_word

    ! Double the table capacity and re-insert every entry using its stored hash.
    subroutine grow()
        integer(int32), allocatable :: ns(:), nl(:), nc(:)
        integer(int64), allocatable :: nh(:)
        integer :: newcap, q, p

        newcap = 2 * cap
        allocate (ns(newcap), nl(newcap), nc(newcap), nh(newcap))
        ns = 0
        do q = 1, cap
            if (wstart(q) == 0) cycle
            p = int(iand(whash(q), int(newcap - 1, int64))) + 1
            do while (ns(p) /= 0)
                p = iand(p, newcap - 1) + 1
            end do
            ns(p) = wstart(q)
            nl(p) = wlen(q)
            nc(p) = wcount(q)
            nh(p) = whash(q)
        end do
        call move_alloc(ns, wstart)
        call move_alloc(nl, wlen)
        call move_alloc(nc, wcount)
        call move_alloc(nh, whash)
        cap = newcap
    end subroutine grow

    ! True if slot a sorts before slot b: higher count first, then the smaller word.
    logical function better(a, b)
        integer, intent(in) :: a, b
        if (wcount(a) /= wcount(b)) then
            better = wcount(a) > wcount(b)
        else
            better = text(wstart(a):wstart(a) + wlen(a) - 1) < text(wstart(b):wstart(b) + wlen(b) - 1)
        end if
    end function better

end program wordfreq
