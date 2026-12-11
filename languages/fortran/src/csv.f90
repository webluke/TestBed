! Task: csv - parse an RFC 4180 file and aggregate quantity and revenue per category and
! revenue per customer.
!
! Approach:
!   * The whole file is read into one character variable with a single stream read.
!   * Fortran has no CSV reader, so an RFC 4180 state machine is written here. It decodes each
!     field IN PLACE: a write cursor trails the read cursor and receives the field's bytes with
!     the surrounding quotes removed and "" turned into ". Decoded text is never longer than
!     the raw text, so this never overwrites unread input, and every field becomes a plain
!     substring text(fs:fe) without copying or allocation.
!   * Columns are found by name from the header record.
!   * Money is exact integer cents in int64 (unit_price "642.68" -> 64268).
!   * Fortran has no hash map, so categories and customers are counted in a small open-
!     addressing hash table (FNV-1a, linear probing, doubling at 50% load) whose keys are
!     (start, length) references into the decoded text.
!   * Categories are sorted by an insertion sort (there are only a dozen); the top customer is
!     a linear scan.
!
! Notes: string comparison uses an explicit byte loop (less) because Fortran's < pads the
! shorter operand with blanks, which is not byte order for strings containing bytes below ' '.
program csv
    use, intrinsic :: iso_fortran_env, only: int64, error_unit
    implicit none
    integer(int64), parameter :: FNV_OFFSET = 2166136261_int64, FNV_PRIME = 16777619_int64
    integer(int64), parameter :: MASK32 = 4294967295_int64

    ! A string-keyed table with three int64 accumulators per key. Keys live in `text`.
    type :: table_t
        integer :: cap = 0, used = 0
        integer, allocatable :: kstart(:), klen(:)        ! kstart = 0 marks an empty slot
        integer(int64), allocatable :: khash(:), acc(:, :)
    end type table_t
    integer, parameter :: MAXF = 64
    character(len=4096) :: path
    character(len=:), allocatable :: text
    integer :: u, fsize, rd, wr, nf, k, i, j, best, ncat
    integer :: fs(MAXF), fe(MAXF)                ! decoded field k = text(fs(k):fe(k))
    integer :: ci, qi, pi, ui, mi
    integer(int64) :: rows, multiline, qty, rev
    logical :: more, header
    type(table_t) :: cats, custs
    integer, allocatable :: order(:)

    call get_command_argument(1, path)
    open (newunit=u, file=trim(path), access='stream', form='unformatted', status='old', &
          action='read')
    inquire (unit=u, size=fsize)
    allocate (character(len=fsize) :: text)
    if (fsize > 0) read (u) text
    close (u)

    call table_init(cats, 64)
    call table_init(custs, 4096)
    ci = 0; qi = 0; pi = 0; ui = 0; mi = 0
    rows = 0
    multiline = 0
    rd = 1
    wr = 1
    header = .true.
    do while (rd <= fsize)
        call read_record(more)
        if (nf == 1 .and. fe(1) < fs(1)) cycle      ! blank line: no record
        if (header) then
            do k = 1, nf
                select case (text(fs(k):fe(k)))
                case ('category'); ci = k
                case ('quantity'); qi = k
                case ('unit_price'); pi = k
                case ('customer'); ui = k
                case ('comment'); mi = k
                end select
            end do
            if (min(ci, qi, pi, ui, mi) == 0) call fail('missing column in header')
            header = .false.
            cycle
        end if
        if (nf < max(ci, qi, pi, ui, mi)) call fail('record with too few fields')
        rows = rows + 1
        if (scan(text(fs(mi):fe(mi)), achar(10) // achar(13)) > 0) multiline = multiline + 1
        qty = to_int(fs(qi), fe(qi))
        rev = qty * cents(fs(pi), fe(pi))
        k = table_slot(cats, fs(ci), fe(ci) - fs(ci) + 1)
        cats%acc(1, k) = cats%acc(1, k) + 1
        cats%acc(2, k) = cats%acc(2, k) + qty
        cats%acc(3, k) = cats%acc(3, k) + rev
        k = table_slot(custs, fs(ui), fe(ui) - fs(ui) + 1)
        custs%acc(1, k) = custs%acc(1, k) + rev
    end do

    ! Categories in byte order (insertion sort over the occupied slots).
    allocate (order(cats%used))
    ncat = 0
    do k = 1, cats%cap
        if (cats%kstart(k) == 0) cycle
        ncat = ncat + 1
        j = ncat
        do while (j > 1)
            if (.not. less(key(cats, k), key(cats, order(j - 1)))) exit
            order(j) = order(j - 1)
            j = j - 1
        end do
        order(j) = k
    end do

    ! Top customer: highest revenue, ties to the smaller name.
    best = 0
    do k = 1, custs%cap
        if (custs%kstart(k) == 0) cycle
        if (best == 0) then
            best = k
        else if (custs%acc(1, k) > custs%acc(1, best) .or. (custs%acc(1, k) == custs%acc(1, best) &
                 .and. less(key(custs, k), key(custs, best)))) then
            best = k
        end if
    end do

    print '(a,i0)', 'rows=', rows
    print '(a,i0)', 'multiline=', multiline
    do i = 1, ncat
        k = order(i)
        print '(a,a,i0,a,i0,a,a)', key(cats, k), '|', cats%acc(1, k), '|', cats%acc(2, k), '|', &
            money(cats%acc(3, k))
    end do
    if (best > 0) print '(a,a,a,a)', 'top_customer=', key(custs, best), '|', money(custs%acc(1, best))

contains

    subroutine table_init(t, cap)
        type(table_t), intent(inout) :: t
        integer, intent(in) :: cap
        t%cap = cap
        t%used = 0
        allocate (t%kstart(cap), t%klen(cap), t%khash(cap), t%acc(3, cap))
        t%kstart = 0
        t%acc = 0
    end subroutine table_init

    integer(int64) function fnv1a(s)
        character(len=*), intent(in) :: s
        integer :: i
        fnv1a = FNV_OFFSET
        do i = 1, len(s)
            fnv1a = iand(ieor(fnv1a, int(ichar(s(i:i)), int64)) * FNV_PRIME, MASK32)
        end do
    end function fnv1a

    ! Slot of the key text(s : s+n-1), inserting it with zero accumulators if it is new.
    integer function table_slot(t, s, n) result(p)
        type(table_t), intent(inout) :: t
        integer, intent(in) :: s, n
        integer(int64) :: h
        h = fnv1a(text(s:s + n - 1))
        p = probe(t, h, s, n)
        if (t%kstart(p) /= 0) return
        if (2 * (t%used + 1) > t%cap) then          ! keep the load factor at most 1/2
            call table_grow(t)
            p = probe(t, h, s, n)
        end if
        t%kstart(p) = s
        t%klen(p) = n
        t%khash(p) = h
        t%used = t%used + 1
    end function table_slot

    ! Linear probing: the slot holding the key, or the empty slot where it belongs.
    integer function probe(t, h, s, n) result(p)
        type(table_t), intent(in) :: t
        integer(int64), intent(in) :: h
        integer, intent(in) :: s, n
        p = int(iand(h, int(t%cap - 1, int64))) + 1
        do
            if (t%kstart(p) == 0) return
            if (t%khash(p) == h .and. t%klen(p) == n) then
                if (text(t%kstart(p):t%kstart(p) + n - 1) == text(s:s + n - 1)) return
            end if
            p = iand(p, t%cap - 1) + 1
        end do
    end function probe

    subroutine table_grow(t)
        type(table_t), intent(inout) :: t
        type(table_t) :: big
        integer :: q, p
        call table_init(big, 2 * t%cap)
        do q = 1, t%cap
            if (t%kstart(q) == 0) cycle
            p = int(iand(t%khash(q), int(big%cap - 1, int64))) + 1
            do while (big%kstart(p) /= 0)
                p = iand(p, big%cap - 1) + 1
            end do
            big%kstart(p) = t%kstart(q)
            big%klen(p) = t%klen(q)
            big%khash(p) = t%khash(q)
            big%acc(:, p) = t%acc(:, q)
        end do
        big%used = t%used
        t = big
    end subroutine table_grow

    ! Byte-wise a < b (a proper prefix sorts first).
    logical function less(a, b)
        character(len=*), intent(in) :: a, b
        integer :: i, ca, cb
        do i = 1, min(len(a), len(b))
            ca = ichar(a(i:i))
            cb = ichar(b(i:i))
            if (ca /= cb) then
                less = ca < cb
                return
            end if
        end do
        less = len(a) < len(b)
    end function less


    subroutine fail(msg)
        character(len=*), intent(in) :: msg
        write (error_unit, '(a)') msg
        stop 1
    end subroutine fail

    function key(t, k) result(s)
        type(table_t), intent(in) :: t
        integer, intent(in) :: k
        character(len=t%klen(k)) :: s
        s = text(t%kstart(k):t%kstart(k) + t%klen(k) - 1)
    end function key

    ! Parse one record starting at text(rd). Sets nf, fs(:), fe(:); more = a line break ended it.
    subroutine read_record(more)
        logical, intent(out) :: more
        character :: ch
        logical :: quoted
        nf = 0
        more = .false.
        do                                       ! one field per iteration
            nf = nf + 1
            if (nf > MAXF) call fail('too many fields')
            fs(nf) = wr
            quoted = .false.
            if (rd <= fsize) quoted = text(rd:rd) == '"'
            if (quoted) then
                rd = rd + 1
                do
                    if (rd > fsize) call fail('unterminated quoted field')
                    ch = text(rd:rd)
                    rd = rd + 1
                    if (ch == '"') then
                        if (rd > fsize) exit
                        if (text(rd:rd) /= '"') exit
                        rd = rd + 1                  ! "" -> "
                    end if
                    text(wr:wr) = ch
                    wr = wr + 1
                end do
            end if
            ! Unquoted field (or anything after a closing quote) runs to , CR LF or the end.
            do while (rd <= fsize)
                ch = text(rd:rd)
                if (ch == ',' .or. ch == achar(13) .or. ch == achar(10)) exit
                text(wr:wr) = ch
                wr = wr + 1
                rd = rd + 1
            end do
            fe(nf) = wr - 1
            if (rd > fsize) return
            ch = text(rd:rd)
            rd = rd + 1
            if (ch == ',') cycle
            if (ch == achar(13) .and. rd <= fsize) then
                if (text(rd:rd) == achar(10)) rd = rd + 1
            end if
            more = .true.
            return
        end do
    end subroutine read_record

    integer(int64) function to_int(s, e)
        integer, intent(in) :: s, e
        integer :: i
        to_int = 0
        do i = s, e
            to_int = to_int * 10 + (ichar(text(i:i)) - 48)
        end do
    end function to_int

    ! "123.45" -> 12345 cents (exactly two decimals per the spec; one or none also work).
    integer(int64) function cents(s, e)
        integer, intent(in) :: s, e
        integer :: dot
        dot = index(text(s:e), '.')
        if (dot == 0) then
            cents = to_int(s, e) * 100
        else
            dot = s + dot - 1
            cents = to_int(s, dot - 1) * 100
            if (e - dot >= 1) cents = cents + 10 * (ichar(text(dot + 1:dot + 1)) - 48)
            if (e - dot >= 2) cents = cents + (ichar(text(dot + 2:dot + 2)) - 48)
        end if
    end function cents

    function money(c) result(s)
        integer(int64), intent(in) :: c
        character(len=:), allocatable :: s
        character(len=32) :: buf
        write (buf, '(i0,a,i2.2)') c / 100, '.', mod(c, 100_int64)
        s = trim(buf)
    end function money

end program csv
