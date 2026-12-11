! Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
!
! Third-party variant: json-fortran 9.3.1 (BSD-style, Jacob Williams), built with its default
! kinds (character kind 1, 32-bit integers, real64). json_core%load parses the file into a tree of
! json_value nodes; the records are walked with get_child / get_next and their members read with
! get_child(by name) + get. The output array is built as json_value objects and written with
! json_core%print (json-fortran's number and string formatting; the harness compares the file
! semantically).
!
! One gap is filled by hand: with character kind 1, json-fortran resolves the short escapes but
! keeps every \uXXXX escape as its six source characters (by design). decode_u turns them into
! UTF-8, a surrogate pair into one 4-byte code point and an unpaired surrogate into U+FFFD, so the
! code-point count and the output strings are those of the decoded text. (A source string whose
! text really is backslash-u-hex, written "\\u0041" in JSON, cannot be told apart after
! json-fortran's unescaping; the input has none.)
!
! Fortran has no dictionary, so distinct tags and per-city counts use a small open-addressing hash
! table (FNV-1a, linear probing) of allocatable strings; the picks are sorted with a merge sort.
program json
    use, intrinsic :: iso_fortran_env, only: int64, real64, error_unit
    use json_module, only: json_core, json_value, json_string, IK => json_IK, RK => json_RK, CK => json_CK
    implicit none
    integer(int64), parameter :: FNV_OFFSET = 2166136261_int64, FNV_PRIME = 16777619_int64
    integer(int64), parameter :: MASK32 = 4294967295_int64

    type :: str_t
        character(len=:), allocatable :: s
    end type str_t

    ! String-keyed counting hash table.
    type :: table_t
        integer :: cap = 0, used = 0
        type(str_t), allocatable :: key(:)
        integer, allocatable :: cnt(:)
        logical, allocatable :: full(:)
    end type table_t

    type :: pick_t
        integer(IK) :: id
        real(RK) :: score
        character(len=:), allocatable :: name, city
    end type pick_t

    character(len=4096) :: inpath, outpath
    type(json_core) :: core
    type(json_value), pointer :: root, recs, rec, next, p, addr, out, obj, tmp_p
    type(table_t) :: tags, cities
    type(pick_t), allocatable :: picks(:), tmp(:)
    integer, allocatable :: order(:), work(:)
    character(len=:), allocatable :: s, city, name
    real(RK) :: score
    real(real64) :: score_sum
    integer(IK) :: id
    logical :: active, found
    integer :: nrec, nactive, npick, k, j, ntop, top(5)
    integer(int64) :: codepoints

    call get_command_argument(1, inpath)
    call get_command_argument(2, outpath)
    call core%initialize()
    call core%load(file=trim(inpath), p=root)
    if (core%failed()) call fail_json()
    call core%get_child(root, 'records', recs, found)
    if (.not. found) call fail('no "records" array')

    call table_init(tags, 256)
    call table_init(cities, 256)
    nrec = 0
    nactive = 0
    npick = 0
    score_sum = 0
    codepoints = 0
    allocate (picks(1024))
    call core%get_child(recs, rec)
    do while (associated(rec))
        nrec = nrec + 1
        call core%get_child(rec, 'score', p, found)
        if (.not. found) call fail('record without a score')
        call core%get(p, score)
        score_sum = score_sum + score

        call core%get_child(rec, 'tags', p, found)
        if (found) then
            call core%get_child(p, next)
            do while (associated(next))
                call core%get(next, s)
                k = table_slot(tags, decode_u(s))
                call core%get_next(next, tmp_p)
                next => tmp_p
            end do
        end if

        call core%get_child(rec, 'notes', p, found)
        if (found) then
            if (is_string(p)) then
                call core%get(p, s)
                codepoints = codepoints + count_codepoints(decode_u(s))
            end if
        end if

        call core%get_child(rec, 'address', addr, found)
        if (found) call core%get_child(addr, 'city', p, found)
        if (.not. found) call fail('record without address.city')
        call core%get(p, s)
        city = decode_u(s)
        k = table_slot(cities, city)
        cities%cnt(k) = cities%cnt(k) + 1

        active = .false.
        call core%get_child(rec, 'active', p, found)
        if (found) call core%get(p, active)
        if (active) then
            nactive = nactive + 1
            if (score >= 90) then
                call core%get(rec, 'id', id)
                call core%get(rec, 'name', s)
                name = decode_u(s)
                if (core%failed()) call fail_json()
                if (npick == size(picks)) then
                    allocate (tmp(2 * npick))
                    tmp(1:npick) = picks
                    call move_alloc(tmp, picks)
                end if
                npick = npick + 1
                picks(npick) = pick_t(id, score, name, city)
            end if
        end if
        call core%get_next(rec, tmp_p)
        rec => tmp_p
    end do
    if (core%failed()) call fail_json()

    ! Top 5 cities: bounded insertion sort, count descending then name ascending.
    ntop = 0
    do k = 1, cities%cap
        if (.not. cities%full(k)) cycle
        if (ntop == 5) then
            if (.not. city_before(k, top(5))) cycle
            j = 5
        else
            ntop = ntop + 1
            j = ntop
        end if
        do while (j > 1)
            if (.not. city_before(k, top(j - 1))) exit
            top(j) = top(j - 1)
            j = j - 1
        end do
        top(j) = k
    end do

    ! --- write the selected records: score descending, then id ascending ---
    allocate (order(npick), work(npick))
    order = [(k, k = 1, npick)]
    call merge_sort(order, work, 1, npick)
    call core%create_array(out, '')
    do k = 1, npick
        call core%create_object(obj, '')
        call core%add(obj, 'id', picks(order(k))%id)
        call core%add(obj, 'name', picks(order(k))%name)
        call core%add(obj, 'city', picks(order(k))%city)
        call core%add(obj, 'score', picks(order(k))%score)
        call core%add(out, obj)
    end do
    call core%print(out, trim(outpath))
    if (core%failed()) call fail_json()

    print '(a,i0)', 'records=', nrec
    print '(a,i0)', 'active=', nactive
    print '(a,f0.2)', 'score_sum=', score_sum
    print '(a,i0)', 'unique_tags=', tags%used
    print '(a,i0)', 'note_codepoints=', codepoints
    do j = 1, ntop
        print '(a,a,1x,i0)', 'city=', cities%key(top(j))%s, cities%cnt(top(j))
    end do
    call core%destroy(root)
    call core%destroy(out)

contains

    subroutine fail(msg)
        character(len=*), intent(in) :: msg
        write (error_unit, '(a)') 'json: ' // msg
        stop 1
    end subroutine fail

    subroutine fail_json()
        character(kind=CK, len=:), allocatable :: msg
        logical :: status_ok
        call core%check_for_errors(status_ok, msg)
        call fail(msg)
    end subroutine fail_json

    logical function is_string(v)
        type(json_value), pointer, intent(in) :: v
        integer(IK) :: var_type
        call core%info(v, var_type=var_type)
        is_string = var_type == json_string
    end function is_string

    ! The \uXXXX escapes json-fortran leaves in a string, decoded to UTF-8.
    function decode_u(str) result(r)
        character(len=*), intent(in) :: str
        character(len=:), allocatable :: r
        integer :: i, n, cp, lo
        if (index(str, '\u') == 0) then
            r = str
            return
        end if
        allocate (character(len=len(str)) :: r)       ! decoding never makes a string longer
        n = 0
        i = 1
        do while (i <= len(str))
            if (str(i:i) == '\' .and. i + 5 <= len(str)) then
                if (str(i + 1:i + 1) == 'u' .and. is_hex4(str(i + 2:i + 5))) then
                    cp = hex4(str(i + 2:i + 5))
                    i = i + 6
                    if (cp >= 55296 .and. cp <= 56319) then          ! high surrogate D800-DBFF
                        lo = -1
                        if (i + 5 <= len(str)) then
                            if (str(i:i + 1) == '\u' .and. is_hex4(str(i + 2:i + 5))) lo = hex4(str(i + 2:i + 5))
                        end if
                        if (lo >= 56320 .and. lo <= 57343) then      ! low surrogate DC00-DFFF
                            cp = 65536 + (cp - 55296) * 1024 + (lo - 56320)
                            i = i + 6
                        else
                            cp = 65533
                        end if
                    else if (cp >= 56320 .and. cp <= 57343) then
                        cp = 65533
                    end if
                    call put_utf8(r, n, cp)
                    cycle
                end if
            end if
            n = n + 1
            r(n:n) = str(i:i)
            i = i + 1
        end do
        r = r(1:n)
    end function decode_u

    ! Appends code point c to r(1:n) as UTF-8.
    subroutine put_utf8(r, n, c)
        character(len=*), intent(inout) :: r
        integer, intent(inout) :: n
        integer, intent(in) :: c
        if (c < 128) then
            r(n + 1:n + 1) = achar(c); n = n + 1
        else if (c < 2048) then
            r(n + 1:n + 2) = achar(192 + c / 64) // achar(128 + mod(c, 64)); n = n + 2
        else if (c < 65536) then
            r(n + 1:n + 3) = achar(224 + c / 4096) // achar(128 + mod(c / 64, 64)) // achar(128 + mod(c, 64))
            n = n + 3
        else
            r(n + 1:n + 4) = achar(240 + c / 262144) // achar(128 + mod(c / 4096, 64)) // &
                             achar(128 + mod(c / 64, 64)) // achar(128 + mod(c, 64))
            n = n + 4
        end if
    end subroutine put_utf8

    logical function is_hex4(h)
        character(len=4), intent(in) :: h
        is_hex4 = verify(h, '0123456789abcdefABCDEF') == 0
    end function is_hex4

    integer function hex4(h)
        character(len=4), intent(in) :: h
        integer :: i, d
        hex4 = 0
        do i = 1, 4
            d = index('0123456789abcdef', h(i:i))
            if (d == 0) d = index('0123456789ABCDEF', h(i:i))
            hex4 = hex4 * 16 + d - 1
        end do
    end function hex4

    ! Code points = bytes that are not UTF-8 continuation bytes (10xxxxxx).
    integer function count_codepoints(str)
        character(len=*), intent(in) :: str
        integer :: i
        count_codepoints = 0
        do i = 1, len(str)
            if (iand(ichar(str(i:i)), 192) /= 128) count_codepoints = count_codepoints + 1
        end do
    end function count_codepoints

    ! Byte-order "a < b" (Fortran's < would blank-pad the shorter string).
    logical function less(a, b)
        character(len=*), intent(in) :: a, b
        integer :: i
        do i = 1, min(len(a), len(b))
            if (a(i:i) /= b(i:i)) then
                less = ichar(a(i:i)) < ichar(b(i:i))
                return
            end if
        end do
        less = len(a) < len(b)
    end function less

    logical function city_before(a, b)
        integer, intent(in) :: a, b
        if (cities%cnt(a) /= cities%cnt(b)) then
            city_before = cities%cnt(a) > cities%cnt(b)
        else
            city_before = less(cities%key(a)%s, cities%key(b)%s)
        end if
    end function city_before

    logical function pick_before(a, b)
        integer, intent(in) :: a, b
        if (picks(a)%score /= picks(b)%score) then
            pick_before = picks(a)%score > picks(b)%score
        else
            pick_before = picks(a)%id < picks(b)%id
        end if
    end function pick_before

    recursive subroutine merge_sort(a, w, lo, hi)
        integer, intent(inout) :: a(:), w(:)
        integer, intent(in) :: lo, hi
        integer :: mid, i, j, k
        if (hi <= lo) return
        mid = (lo + hi) / 2
        call merge_sort(a, w, lo, mid)
        call merge_sort(a, w, mid + 1, hi)
        i = lo; j = mid + 1
        do k = lo, hi
            if (j > hi) then
                w(k) = a(i); i = i + 1
            else if (i > mid) then
                w(k) = a(j); j = j + 1
            else if (pick_before(a(j), a(i))) then
                w(k) = a(j); j = j + 1
            else
                w(k) = a(i); i = i + 1
            end if
        end do
        a(lo:hi) = w(lo:hi)
    end subroutine merge_sort

    ! ---- string-keyed counting hash table ----

    subroutine table_init(t, cap)
        type(table_t), intent(inout) :: t
        integer, intent(in) :: cap
        t%cap = cap
        t%used = 0
        if (allocated(t%key)) deallocate (t%key, t%cnt, t%full)
        allocate (t%key(cap), t%cnt(cap), t%full(cap))
        t%cnt = 0
        t%full = .false.
    end subroutine table_init

    integer(int64) function fnv1a(str)
        character(len=*), intent(in) :: str
        integer :: i
        fnv1a = FNV_OFFSET
        do i = 1, len(str)
            fnv1a = iand(ieor(fnv1a, int(ichar(str(i:i)), int64)) * FNV_PRIME, MASK32)
        end do
    end function fnv1a

    ! The slot of key str, inserted (count 0) if new; grows the table at half full.
    recursive integer function table_slot(t, str) result(k)
        type(table_t), intent(inout) :: t
        character(len=*), intent(in) :: str
        type(table_t) :: bigger
        integer :: i
        k = int(mod(fnv1a(str), int(t%cap, int64))) + 1
        do while (t%full(k))
            if (t%key(k)%s == str .and. len(t%key(k)%s) == len(str)) return
            k = mod(k, t%cap) + 1
        end do
        if (2 * (t%used + 1) > t%cap) then
            call table_init(bigger, 2 * t%cap)
            do i = 1, t%cap
                if (.not. t%full(i)) cycle
                k = table_slot(bigger, t%key(i)%s)
                bigger%cnt(k) = t%cnt(i)
            end do
            call move_alloc(bigger%key, t%key)
            call move_alloc(bigger%cnt, t%cnt)
            call move_alloc(bigger%full, t%full)
            t%cap = bigger%cap
            k = table_slot(t, str)
            return
        end if
        t%full(k) = .true.
        t%key(k)%s = str
        t%used = t%used + 1
    end function table_slot

end program json
