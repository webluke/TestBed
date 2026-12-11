! Task: log-analyzer - web access log statistics (combined log format + response time).
!
! Approach:
!   * The log is streamed: unformatted stream reads of 1 MiB blocks (exact sizes, taken from
!     INQUIRE, since a stream read cannot report a short read); the unfinished last line of a
!     block is carried over to the next one.
!   * Fortran has no regular expressions, so each line is checked by a HAND-WRITTEN left-to-right
!     scanner that implements the spec's expression field by field (IP of four 1-3 digit groups,
!     " - ", user, "[DD/Mon/YYYY:HH:MM:SS +zzzz]", the quoted request, status, bytes, two quoted
!     strings, the response time up to the end of the line). Every part ends at a fixed delimiter
!     the part itself cannot contain (a space, a quote, a non-digit), so one forward scan without
!     backtracking accepts exactly the lines the regex accepts.
!   * Fortran has no hash map or growable list: client IPs, hours and URLs are interned in a
!     small open-addressing hash table (FNV-1a, linear probing, doubling at 50% load) that gives
!     each distinct string a dense index; counts live in arrays indexed by it, and each URL owns
!     a growable array of response times (a derived type with an allocatable component), sorted
!     by a hand-written merge sort for the nearest-rank p95.
program log_analyzer
    use, intrinsic :: iso_fortran_env, only: int64, error_unit
    implicit none
    integer(int64), parameter :: FNV_OFFSET = 2166136261_int64, FNV_PRIME = 16777619_int64
    integer(int64), parameter :: MASK32 = 4294967295_int64
    integer, parameter :: BLOCK = 1048576

    type :: intern_t                       ! string -> dense index 1..n
        integer :: cap = 0, n = 0, pool_len = 0
        character(len=:), allocatable :: pool
        integer, allocatable :: slot(:)    ! 0 = empty, else the key's index
        integer, allocatable :: kstart(:), klen(:)
        integer(int64), allocatable :: khash(:)
    end type intern_t

    type :: ivec_t                         ! growable integer list
        integer :: n = 0
        integer, allocatable :: a(:)
    end type ivec_t

    character(len=4096) :: path
    character(len=:), allocatable :: buf
    character(len=3), parameter :: months(12) = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', &
                                                 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
    integer :: u, fsize, pos_in_file, have, nread, ls, nl, i, k, j, r
    integer(int64) :: lines, malformed, total_bytes, requests, status_class(5)
    type(intern_t) :: ips, hours, urls
    integer(int64), allocatable :: hour_count(:)
    type(ivec_t), allocatable :: times(:)
    integer, allocatable :: order(:)
    ! parse results
    logical :: ok
    integer :: ip_end, dd_s, mon, yyyy_s, hh_s, url_s, url_e, status_c
    integer(int64) :: nbytes, micros
    character(len=13) :: hour_key
    integer, allocatable :: p95(:), cnt(:)
    integer :: n95
    integer :: p, n                     ! scanner cursor and line length

    call get_command_argument(1, path)
    call intern_init(ips, 4096)
    call intern_init(hours, 256)
    call intern_init(urls, 64)
    allocate (hour_count(256), times(64))
    hour_count = 0
    lines = 0; malformed = 0; total_bytes = 0; status_class = 0

    open (newunit=u, file=trim(path), access='stream', form='unformatted', status='old', action='read')
    inquire (unit=u, size=fsize)
    allocate (character(len=2 * BLOCK) :: buf)
    pos_in_file = 1
    have = 0
    do while (pos_in_file <= fsize)
        nread = min(BLOCK, fsize - pos_in_file + 1)
        read (u, pos=pos_in_file) buf(have + 1:have + nread)
        pos_in_file = pos_in_file + nread
        have = have + nread
        ls = 1
        do
            nl = index(buf(ls:have), achar(10))
            if (nl == 0) exit
            call handle_line(buf(ls:ls + nl - 2))
            ls = ls + nl
        end do
        ! keep the unfinished line
        buf(1:have - ls + 1) = buf(ls:have)
        have = have - ls + 1
    end do
    close (u)
    if (have > 0) call handle_line(buf(1:have))          ! (every line ends with LF; defensive)

    requests = lines - malformed
    print '(a,i0)', 'lines=', lines
    print '(a,i0)', 'requests=', requests
    print '(a,i0)', 'malformed=', malformed
    print '(a,i0)', 'unique_ips=', ips%n
    print '(a,i0)', 'bytes=', total_bytes
    do i = 1, 5
        print '(a,i0,a,i0,a,a)', 'status ', i, 'xx ', status_class(i), ' ', pct(status_class(i), requests)
    end do

    ! hours in ascending key order
    allocate (order(hours%n))
    order = [(i, i=1, hours%n)]
    call sort_keys(hours, order)
    do i = 1, hours%n
        k = order(i)
        print '(a,a,a,i0)', 'hour ', key(hours, k), ' ', hour_count(k)
    end do

    ! top 10 URLs by count: count descending, URL ascending (insertion sort)
    deallocate (order)
    allocate (order(urls%n))
    do i = 1, urls%n
        j = i
        do while (j > 1)
            if (.not. count_before(i, order(j - 1))) exit
            order(j) = order(j - 1)
            j = j - 1
        end do
        order(j) = i
    end do
    do r = 1, min(10, urls%n)
        k = order(r)
        print '(a,i0,a,i0,a,a)', 'top_count ', r, ' ', times(k)%n, ' ', key(urls, k)
    end do

    ! top 10 URLs by p95 among URLs with at least 20 requests
    allocate (p95(urls%n), cnt(urls%n))
    n95 = 0
    do k = 1, urls%n
        if (times(k)%n < 20) cycle
        call merge_sort(times(k)%a(1:times(k)%n))
        n95 = n95 + 1
        cnt(n95) = k
        p95(k) = times(k)%a((95 * times(k)%n + 99) / 100)     ! nearest rank: ceil(0.95 n)
    end do
    do i = 2, n95                                             ! p95 descending, URL ascending
        k = cnt(i)
        j = i
        do while (j > 1)
            if (.not. p95_before(k, cnt(j - 1))) exit
            cnt(j) = cnt(j - 1)
            j = j - 1
        end do
        cnt(j) = k
    end do
    do r = 1, min(10, n95)
        k = cnt(r)
        print '(a,i0,a,i0,a,i0,a,a)', 'top_p95 ', r, ' ', p95(k), ' ', times(k)%n, ' ', key(urls, k)
    end do

contains

    subroutine handle_line(s)
        character(len=*), intent(in) :: s
        integer :: h, k
        lines = lines + 1
        call parse_line(s)
        if (.not. ok) then
            malformed = malformed + 1
            return
        end if
        k = intern(ips, s(1:ip_end))
        status_class(status_c) = status_class(status_c) + 1
        total_bytes = total_bytes + nbytes
        hour_key = s(yyyy_s:yyyy_s + 3) // '-' // achar(48 + mon / 10) // achar(48 + mod(mon, 10)) // '-' // &
                   s(dd_s:dd_s + 1) // 'T' // s(hh_s:hh_s + 1)
        h = intern(hours, hour_key)
        if (h > size(hour_count)) call grow_counts(hour_count)
        hour_count(h) = hour_count(h) + 1
        k = intern(urls, s(url_s:url_e))
        if (k > size(times)) call grow_times()
        call push(times(k), int(micros))
    end subroutine handle_line

    ! The hand-written scanner. Sets ok and the field positions/values.
    subroutine parse_line(s)
        character(len=*), intent(in) :: s
        integer :: start, t_s, t_e, q
        n = len(s)
        p = 1
        ok = .false.
        if (.not. digits(s, 1, 3)) return
        if (.not. lit(s, '.')) return
        if (.not. digits(s, 1, 3)) return
        if (.not. lit(s, '.')) return
        if (.not. digits(s, 1, 3)) return
        if (.not. lit(s, '.')) return
        if (.not. digits(s, 1, 3)) return
        ip_end = p - 1
        if (.not. lit(s, ' - ')) return
        if (.not. until1(s, ' ')) return                       ! user
        if (.not. lit(s, ' [')) return
        dd_s = p
        if (.not. digits(s, 2, 2)) return
        if (.not. lit(s, '/')) return
        if (p + 2 > n) return
        mon = findloc(months, s(p:p + 2), 1)
        if (mon == 0) return                                ! also covers [A-Z][a-z]{2}
        p = p + 3
        if (.not. lit(s, '/')) return
        yyyy_s = p
        if (.not. digits(s, 4, 4)) return
        if (.not. lit(s, ':')) return
        hh_s = p
        if (.not. digits(s, 2, 2)) return
        if (.not. lit(s, ':')) return
        if (.not. digits(s, 2, 2)) return
        if (.not. lit(s, ':')) return
        if (.not. digits(s, 2, 2)) return
        if (.not. lit(s, ' ')) return
        if (p > n) return
        if (s(p:p) /= '+' .and. s(p:p) /= '-') return
        p = p + 1
        if (.not. digits(s, 4, 4)) return
        if (.not. lit(s, '] "')) return
        start = p                                           ! method [A-Z]+
        do while (p <= n)
            if (s(p:p) < 'A' .or. s(p:p) > 'Z') exit
            p = p + 1
        end do
        if (p == start) return
        if (.not. lit(s, ' ')) return
        t_s = p
        if (.not. until1(s, ' ')) return                       ! target
        t_e = p - 1
        if (.not. lit(s, ' HTTP/')) return
        if (.not. digits(s, 1, 1)) return
        if (.not. lit(s, '.')) return
        if (.not. digits(s, 1, 1)) return
        if (.not. lit(s, '" ')) return
        start = p
        if (.not. digits(s, 3, 3)) return
        if (s(start:start) < '1' .or. s(start:start) > '5') return
        status_c = ichar(s(start:start)) - 48
        if (.not. lit(s, ' ')) return
        if (lit(s, '-')) then
            nbytes = 0
        else
            start = p
            if (.not. digits(s, 1, n)) return
            nbytes = number(s, start, p - 1)
        end if
        if (.not. lit(s, ' "')) return
        q = index(s(p:), '"')                               ! referer: anything but a quote
        if (q == 0) return
        p = p + q - 1
        if (.not. lit(s, '" "')) return
        q = index(s(p:), '"')                               ! user agent
        if (q == 0) return
        p = p + q - 1
        if (.not. lit(s, '" ')) return
        start = p
        if (.not. digits(s, 1, n)) return
        if (p /= n + 1) return                              ! the line ends after the digits
        micros = number(s, start, n)
        q = index(s(t_s:t_e), '?')
        url_s = t_s
        url_e = merge(t_s + q - 2, t_e, q > 0)
        ok = .true.
    end subroutine parse_line

    ! ---- scanner helpers: they work on the line s at the cursor p (program variables p, n) ----

    ! a run of mn..mx digits; every digit group is followed by a non-digit in the
    ! expression, so a longer run can never match
    logical function digits(s, mn, mx)
        character(len=*), intent(in) :: s
        integer, intent(in) :: mn, mx
        integer :: s0
        s0 = p
        do while (p <= n)
            if (s(p:p) < '0' .or. s(p:p) > '9') exit
            p = p + 1
        end do
        digits = p - s0 >= mn .and. p - s0 <= mx
    end function digits

    logical function lit(s, t)
        character(len=*), intent(in) :: s, t
        lit = .false.
        if (p + len(t) - 1 > n) return
        if (s(p:p + len(t) - 1) /= t) return
        p = p + len(t)
        lit = .true.
    end function lit

    ! one or more characters other than c; stops on c
    logical function until1(s, c)
        character(len=*), intent(in) :: s
        character, intent(in) :: c
        integer :: k
        k = index(s(p:), c)
        until1 = k > 1
        if (until1) p = p + k - 1
    end function until1

    integer(int64) function number(s, a, b)
        character(len=*), intent(in) :: s
        integer, intent(in) :: a, b
        integer :: i
        number = 0
        do i = a, b
            number = number * 10 + (ichar(s(i:i)) - 48)
        end do
    end function number

    ! count/total as a percentage with two decimals, rounded half-up in integer arithmetic
    function pct(count, total) result(txt)
        integer(int64), intent(in) :: count, total
        character(len=:), allocatable :: txt
        character(len=32) :: b
        integer(int64) :: h
        h = 0
        if (total > 0) h = (count * 20000 + total) / (2 * total)
        write (b, '(i0,a,i2.2)') h / 100, '.', mod(h, 100_int64)
        txt = trim(b)
    end function pct

    logical function count_before(a, b)      ! URL a before URL b by count desc, URL asc
        integer, intent(in) :: a, b
        if (times(a)%n /= times(b)%n) then
            count_before = times(a)%n > times(b)%n
        else
            count_before = less(key(urls, a), key(urls, b))
        end if
    end function count_before

    logical function p95_before(a, b)
        integer, intent(in) :: a, b
        if (p95(a) /= p95(b)) then
            p95_before = p95(a) > p95(b)
        else
            p95_before = less(key(urls, a), key(urls, b))
        end if
    end function p95_before

    ! ---- growable arrays ----

    subroutine push(v, x)
        type(ivec_t), intent(inout) :: v
        integer, intent(in) :: x
        integer, allocatable :: bigger(:)
        if (.not. allocated(v%a)) allocate (v%a(64))
        if (v%n == size(v%a)) then
            allocate (bigger(2 * size(v%a)))
            bigger(1:v%n) = v%a(1:v%n)
            call move_alloc(bigger, v%a)
        end if
        v%n = v%n + 1
        v%a(v%n) = x
    end subroutine push

    subroutine grow_counts(a)
        integer(int64), allocatable, intent(inout) :: a(:)
        integer(int64), allocatable :: bigger(:)
        allocate (bigger(2 * size(a)))
        bigger = 0
        bigger(1:size(a)) = a
        call move_alloc(bigger, a)
    end subroutine grow_counts

    subroutine grow_times()
        type(ivec_t), allocatable :: bigger(:)
        allocate (bigger(2 * size(times)))
        bigger(1:size(times)) = times
        call move_alloc(bigger, times)
    end subroutine grow_times

    ! ---- interning hash table ----

    subroutine intern_init(t, cap)
        type(intern_t), intent(inout) :: t
        integer, intent(in) :: cap
        t%cap = cap
        t%n = 0
        t%pool_len = 0
        allocate (character(len=16 * cap) :: t%pool)
        allocate (t%slot(cap), t%kstart(cap), t%klen(cap), t%khash(cap))
        t%slot = 0
    end subroutine intern_init

    integer(int64) function fnv1a(s)
        character(len=*), intent(in) :: s
        integer :: i
        fnv1a = FNV_OFFSET
        do i = 1, len(s)
            fnv1a = iand(ieor(fnv1a, int(ichar(s(i:i)), int64)) * FNV_PRIME, MASK32)
        end do
    end function fnv1a

    function key(t, k) result(s)
        type(intern_t), intent(in) :: t
        integer, intent(in) :: k
        character(len=t%klen(k)) :: s
        s = t%pool(t%kstart(k):t%kstart(k) + t%klen(k) - 1)
    end function key

    ! The index of s, adding it if it is new.
    integer function intern(t, s) result(k)
        type(intern_t), intent(inout) :: t
        character(len=*), intent(in) :: s
        integer(int64) :: h
        integer :: p
        character(len=:), allocatable :: bigger
        h = fnv1a(s)
        p = int(iand(h, int(t%cap - 1, int64))) + 1
        do
            k = t%slot(p)
            if (k == 0) exit
            if (t%khash(k) == h .and. t%klen(k) == len(s)) then
                if (t%pool(t%kstart(k):t%kstart(k) + len(s) - 1) == s) return
            end if
            p = iand(p, t%cap - 1) + 1
        end do
        ! new key
        if (t%pool_len + len(s) > len(t%pool)) then
            allocate (character(len=2 * (len(t%pool) + len(s))) :: bigger)
            bigger(1:t%pool_len) = t%pool(1:t%pool_len)
            call move_alloc(bigger, t%pool)
        end if
        t%n = t%n + 1
        k = t%n
        t%pool(t%pool_len + 1:t%pool_len + len(s)) = s
        t%kstart(k) = t%pool_len + 1
        t%klen(k) = len(s)
        t%khash(k) = h
        t%pool_len = t%pool_len + len(s)
        t%slot(p) = k
        if (2 * t%n > t%cap) call intern_grow(t)
    end function intern

    subroutine intern_grow(t)
        type(intern_t), intent(inout) :: t
        integer, allocatable :: kstart(:), klen(:)
        integer(int64), allocatable :: khash(:)
        integer :: k, p
        t%cap = 2 * t%cap
        allocate (kstart(t%cap), klen(t%cap), khash(t%cap))
        kstart(1:t%n) = t%kstart(1:t%n)
        klen(1:t%n) = t%klen(1:t%n)
        khash(1:t%n) = t%khash(1:t%n)
        call move_alloc(kstart, t%kstart)
        call move_alloc(klen, t%klen)
        call move_alloc(khash, t%khash)
        deallocate (t%slot)
        allocate (t%slot(t%cap))
        t%slot = 0
        do k = 1, t%n
            p = int(iand(t%khash(k), int(t%cap - 1, int64))) + 1
            do while (t%slot(p) /= 0)
                p = iand(p, t%cap - 1) + 1
            end do
            t%slot(p) = k
        end do
    end subroutine intern_grow

    ! ---- ordering ----

    logical function less(a, b)              ! byte-wise a < b (a proper prefix sorts first)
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

    subroutine sort_keys(t, idx)             ! insertion sort of key indices by key bytes
        type(intern_t), intent(in) :: t
        integer, intent(inout) :: idx(:)
        integer :: i, j, k
        do i = 2, size(idx)
            k = idx(i)
            j = i
            do while (j > 1)
                if (.not. less(key(t, k), key(t, idx(j - 1)))) exit
                idx(j) = idx(j - 1)
                j = j - 1
            end do
            idx(j) = k
        end do
    end subroutine sort_keys

    subroutine merge_sort(a)                 ! ascending, bottom-up
        integer, intent(inout) :: a(:)
        integer, allocatable :: tmp(:)
        integer :: width, lo, mid, hi, i, j, k
        allocate (tmp(size(a)))
        width = 1
        do while (width < size(a))
            lo = 1
            do while (lo <= size(a))
                mid = min(lo + width - 1, size(a))
                hi = min(lo + 2 * width - 1, size(a))
                i = lo; j = mid + 1; k = lo
                do while (k <= hi)
                    if (j > hi) then
                        tmp(k) = a(i); i = i + 1
                    else if (i > mid) then
                        tmp(k) = a(j); j = j + 1
                    else if (a(j) < a(i)) then
                        tmp(k) = a(j); j = j + 1
                    else
                        tmp(k) = a(i); i = i + 1
                    end if
                    k = k + 1
                end do
                lo = lo + 2 * width
            end do
            a = tmp
            width = 2 * width
        end do
    end subroutine merge_sort

end program log_analyzer
