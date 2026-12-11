! Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
!
! Approach:
!   * Fortran's standard library has no JSON support (and no dictionaries), so this file
!     contains a complete RFC 8259 parser and a small serializer:
!       - The file is read with one stream read. A recursive-descent parser builds a DOM in
!         parallel "node" arrays: kind, first child, next sibling, member key, string value,
!         number value. Arrays and objects are linked lists of children, in document order.
!       - Strings (keys and values) are decoded into one UTF-8 string pool: escapes are
!         resolved, \uXXXX becomes UTF-8 and a surrogate pair becomes ONE 4-byte code point.
!         An unpaired surrogate becomes U+FFFD, so the output is always valid UTF-8.
!         A decoded string is never longer than its source, so the pool is sized like the file.
!       - Numbers are validated against the JSON grammar, then converted with the exact
!         "fast path" (at most 15 significant digits and a power of ten up to 1e22, where one
!         IEEE multiplication or division is correctly rounded); anything else goes through
!         Fortran's own internal READ.
!   * The aggregation walks the DOM. Distinct tags and per-city counts use a hand-written
!     open-addressing hash table (FNV-1a, linear probing) keyed by pool substrings.
!   * Code points in a UTF-8 string = bytes that are not continuation bytes (10xxxxxx).
!   * The selected records are ordered with a merge sort (Fortran has no sort), then
!     serialized: strings escape only " \ and control characters (UTF-8 is written as is);
!     ids are written as integers and scores with 17 significant digits (round-trip exact).
!
! Notes: Fortran has no unsigned bytes; ichar() of a character gives 0..255 with gfortran.
! Byte-order string comparison is written out (less) because Fortran's < blank-pads.
program json
    use, intrinsic :: iso_fortran_env, only: int8, int64, real64, error_unit
    implicit none
    integer(int64), parameter :: FNV_OFFSET = 2166136261_int64, FNV_PRIME = 16777619_int64
    integer(int64), parameter :: MASK32 = 4294967295_int64
    integer, parameter :: J_NULL = 0, J_FALSE = 1, J_TRUE = 2, J_NUM = 3, J_STR = 4, J_ARR = 5, &
                          J_OBJ = 6
    real(real64), parameter :: POW10(0:22) = [1e0_real64, 1e1_real64, 1e2_real64, 1e3_real64, &
        1e4_real64, 1e5_real64, 1e6_real64, 1e7_real64, 1e8_real64, 1e9_real64, 1e10_real64, &
        1e11_real64, 1e12_real64, 1e13_real64, 1e14_real64, 1e15_real64, 1e16_real64, &
        1e17_real64, 1e18_real64, 1e19_real64, 1e20_real64, 1e21_real64, 1e22_real64]

    ! String-keyed counting hash table; keys are pool substrings.
    type :: table_t
        integer :: cap = 0, used = 0
        integer, allocatable :: kstart(:), klen(:), cnt(:)      ! kstart = 0 marks an empty slot
        integer(int64), allocatable :: khash(:)
    end type table_t

    character(len=4096) :: inpath, outpath
    character(len=:), allocatable :: src, pool, obuf
    integer :: srclen, pos, plen, olen

    ! DOM node arrays (node ids from 1; id 0 = "none", a permanent null node).
    integer :: nnodes
    integer(int8), allocatable :: nkind(:)
    integer, allocatable :: nfirst(:), nnext(:), nks(:), nkl(:), nss(:), nsl(:)
    real(real64), allocatable :: nnum(:)

    integer :: u, root, recs, rec, t, addr, city, notes, nrec, nactive, npick, k, j, i
    integer(int64) :: codepoints
    real(real64) :: score_sum
    type(table_t) :: tags, cities
    integer :: top(5), ntop
    integer, allocatable :: picked(:), tmp(:)

    call get_command_argument(1, inpath)
    call get_command_argument(2, outpath)
    open (newunit=u, file=trim(inpath), access='stream', form='unformatted', status='old', &
          action='read')
    inquire (unit=u, size=srclen)
    allocate (character(len=srclen) :: src, pool)
    if (srclen > 0) read (u) src
    close (u)

    ! --- parse ---
    plen = 0
    nnodes = 0
    call grow_nodes(max(1024, srclen / 16))
    pos = 1
    root = parse_value()
    call skip_ws()
    if (pos <= srclen) call fail('trailing characters after the JSON value')

    ! --- aggregate ---
    recs = member(root, 'records')
    if (recs == 0) call fail('no "records" array')
    call table_init(tags, 256)
    call table_init(cities, 256)
    nrec = 0
    nactive = 0
    score_sum = 0
    codepoints = 0
    allocate (picked(1024))
    npick = 0
    rec = nfirst(recs)
    do while (rec /= 0)
        nrec = nrec + 1
        score_sum = score_sum + nnum(member(rec, 'score'))
        t = nfirst(member(rec, 'tags'))
        do while (t /= 0)
            k = table_slot(tags, nss(t), nsl(t))
            t = nnext(t)
        end do
        notes = member(rec, 'notes')
        if (nkind(notes) == J_STR) codepoints = codepoints + count_codepoints(nss(notes), nsl(notes))
        addr = member(rec, 'address')
        city = member(addr, 'city')
        k = table_slot(cities, nss(city), nsl(city))
        cities%cnt(k) = cities%cnt(k) + 1
        if (nkind(member(rec, 'active')) == J_TRUE) then
            nactive = nactive + 1
            if (nnum(member(rec, 'score')) >= 90) then
                if (npick == size(picked)) then
                    allocate (tmp(2 * npick))
                    tmp(1:npick) = picked
                    call move_alloc(tmp, picked)
                end if
                npick = npick + 1
                picked(npick) = rec
            end if
        end if
        rec = nnext(rec)
    end do

    ! Top 5 cities: bounded insertion sort, count descending then name ascending.
    ntop = 0
    do k = 1, cities%cap
        if (cities%kstart(k) == 0) cycle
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

    ! --- write the selected records ---
    allocate (tmp(npick))
    call merge_sort(picked, tmp, 1, npick)
    olen = 0
    allocate (character(len=65536) :: obuf)
    call emit('[')
    do i = 1, npick
        rec = picked(i)
        if (i > 1) call emit(',')
        call emit('{"id":')
        call emit_number(nnum(member(rec, 'id')))
        call emit(',"name":')
        k = member(rec, 'name')
        call emit_string(pool(nss(k):nss(k) + nsl(k) - 1))
        call emit(',"city":')
        k = member(member(rec, 'address'), 'city')
        call emit_string(pool(nss(k):nss(k) + nsl(k) - 1))
        call emit(',"score":')
        call emit_number(nnum(member(rec, 'score')))
        call emit('}')
    end do
    call emit(']')
    open (newunit=u, file=trim(outpath), access='stream', form='unformatted', status='replace', &
          action='write')
    write (u) obuf(1:olen)
    close (u)

    print '(a,i0)', 'records=', nrec
    print '(a,i0)', 'active=', nactive
    print '(a,f0.2)', 'score_sum=', score_sum
    print '(a,i0)', 'unique_tags=', tags%used
    print '(a,i0)', 'note_codepoints=', codepoints
    do j = 1, ntop
        k = top(j)
        print '(a,a,1x,i0)', 'city=', pool(cities%kstart(k):cities%kstart(k) + cities%klen(k) - 1), &
            cities%cnt(k)
    end do

contains

    subroutine fail(msg)
        character(len=*), intent(in) :: msg
        write (error_unit, '(a,i0)') 'json: ' // msg // ' at byte ', pos
        stop 1
    end subroutine fail

    ! ================================ parser ================================

    subroutine grow_nodes(cap)
        integer, intent(in) :: cap
        integer(int8), allocatable :: k8(:)
        integer, allocatable :: a(:)
        real(real64), allocatable :: r(:)
        if (.not. allocated(nkind)) then
            ! Node 0 is a permanent null node, so a missing member reads as null / empty.
            allocate (nkind(0:cap), nfirst(0:cap), nnext(0:cap), nks(0:cap), nkl(0:cap), &
                      nss(0:cap), nsl(0:cap), nnum(0:cap))
            nkind(0) = J_NULL; nfirst(0) = 0; nnext(0) = 0; nks(0) = 1; nkl(0) = 0
            nss(0) = 1; nsl(0) = 0; nnum(0) = 0
            return
        end if
        allocate (k8(0:cap)); k8(0:nnodes) = nkind(0:nnodes); call move_alloc(k8, nkind)
        allocate (a(0:cap)); a(0:nnodes) = nfirst(0:nnodes); call move_alloc(a, nfirst)
        allocate (a(0:cap)); a(0:nnodes) = nnext(0:nnodes); call move_alloc(a, nnext)
        allocate (a(0:cap)); a(0:nnodes) = nks(0:nnodes); call move_alloc(a, nks)
        allocate (a(0:cap)); a(0:nnodes) = nkl(0:nnodes); call move_alloc(a, nkl)
        allocate (a(0:cap)); a(0:nnodes) = nss(0:nnodes); call move_alloc(a, nss)
        allocate (a(0:cap)); a(0:nnodes) = nsl(0:nnodes); call move_alloc(a, nsl)
        allocate (r(0:cap)); r(0:nnodes) = nnum(0:nnodes); call move_alloc(r, nnum)
    end subroutine grow_nodes

    integer function new_node(kind) result(n)
        integer, intent(in) :: kind
        if (nnodes == ubound(nkind, 1)) call grow_nodes(2 * nnodes)
        nnodes = nnodes + 1
        n = nnodes
        nkind(n) = int(kind, int8)
        nfirst(n) = 0
        nnext(n) = 0
        nks(n) = 1
        nkl(n) = 0
        nss(n) = 1
        nsl(n) = 0
        nnum(n) = 0
    end function new_node

    subroutine skip_ws()
        character :: c
        do while (pos <= srclen)
            c = src(pos:pos)
            if (c /= ' ' .and. c /= achar(10) .and. c /= achar(13) .and. c /= achar(9)) return
            pos = pos + 1
        end do
    end subroutine skip_ws

    subroutine expect(c)
        character, intent(in) :: c
        call skip_ws()
        if (pos > srclen) call fail('unexpected end of input, expected ' // c)
        if (src(pos:pos) /= c) call fail('expected ' // c)
        pos = pos + 1
    end subroutine expect

    recursive integer function parse_value() result(n)
        integer :: child, last, ks, kl
        character :: c
        call skip_ws()
        if (pos > srclen) call fail('unexpected end of input')
        c = src(pos:pos)
        select case (c)
        case ('{')
            n = new_node(J_OBJ)
            pos = pos + 1
            call skip_ws()
            if (pos <= srclen) then
                if (src(pos:pos) == '}') then
                    pos = pos + 1
                    return
                end if
            end if
            last = 0
            do
                call skip_ws()
                if (pos > srclen) call fail('unexpected end of input in object')
                if (src(pos:pos) /= '"') call fail('expected a member name')
                call parse_string(ks, kl)
                call expect(':')
                child = parse_value()
                nks(child) = ks
                nkl(child) = kl
                if (last == 0) then
                    nfirst(n) = child
                else
                    nnext(last) = child
                end if
                last = child
                call skip_ws()
                if (pos > srclen) call fail('unexpected end of input in object')
                c = src(pos:pos)
                pos = pos + 1
                if (c == '}') exit
                if (c /= ',') call fail('expected , or }')
            end do
        case ('[')
            n = new_node(J_ARR)
            pos = pos + 1
            call skip_ws()
            if (pos <= srclen) then
                if (src(pos:pos) == ']') then
                    pos = pos + 1
                    return
                end if
            end if
            last = 0
            do
                child = parse_value()
                if (last == 0) then
                    nfirst(n) = child
                else
                    nnext(last) = child
                end if
                last = child
                call skip_ws()
                if (pos > srclen) call fail('unexpected end of input in array')
                c = src(pos:pos)
                pos = pos + 1
                if (c == ']') exit
                if (c /= ',') call fail('expected , or ]')
            end do
        case ('"')
            n = new_node(J_STR)
            call parse_string(nss(n), nsl(n))
        case ('t')
            call literal('true')
            n = new_node(J_TRUE)
        case ('f')
            call literal('false')
            n = new_node(J_FALSE)
        case ('n')
            call literal('null')
            n = new_node(J_NULL)
        case ('-', '0':'9')
            n = new_node(J_NUM)
            nnum(n) = parse_number()
        case default
            call fail('unexpected character')
        end select
    end function parse_value

    subroutine literal(word)
        character(len=*), intent(in) :: word
        if (pos + len(word) - 1 > srclen) call fail('invalid literal')
        if (src(pos:pos + len(word) - 1) /= word) call fail('invalid literal')
        pos = pos + len(word)
    end subroutine literal

    ! Decode the string at src(pos) (opening quote) into the pool; return its start and length.
    subroutine parse_string(s, l)
        integer, intent(out) :: s, l
        integer :: c, cp, lo
        pos = pos + 1
        s = plen + 1
        do
            if (pos > srclen) call fail('unterminated string')
            c = ichar(src(pos:pos))
            if (c == 34) then                              ! closing "
                pos = pos + 1
                exit
            else if (c == 92) then                         ! backslash escape
                if (pos + 1 > srclen) call fail('unterminated escape')
                pos = pos + 2
                select case (src(pos - 1:pos - 1))
                case ('"'); call put(34)
                case ('\'); call put(92)
                case ('/'); call put(47)
                case ('b'); call put(8)
                case ('f'); call put(12)
                case ('n'); call put(10)
                case ('r'); call put(13)
                case ('t'); call put(9)
                case ('u')
                    cp = hex4()
                    if (cp >= 55296 .and. cp <= 56319) then          ! high surrogate D800-DBFF
                        if (pos + 1 <= srclen) then
                            if (src(pos:pos + 1) == '\u') then
                                pos = pos + 2
                                lo = hex4()
                                if (lo >= 56320 .and. lo <= 57343) then  ! low surrogate DC00-DFFF
                                    cp = 65536 + ishft(cp - 55296, 10) + (lo - 56320)
                                else
                                    pos = pos - 6                   ! not a pair: decode it alone
                                end if
                            end if
                        end if
                    end if
                    ! An unpaired surrogate is not a character: write U+FFFD instead.
                    if (cp >= 55296 .and. cp <= 57343) cp = 65533
                    call put_utf8(cp)
                case default
                    call fail('invalid escape')
                end select
            else if (c < 32) then
                call fail('control character in string')
            else
                plen = plen + 1
                pool(plen:plen) = src(pos:pos)
                pos = pos + 1
            end if
        end do
        l = plen - s + 1
    end subroutine parse_string

    subroutine put(b)
        integer, intent(in) :: b
        plen = plen + 1
        pool(plen:plen) = achar(b)
    end subroutine put

    subroutine put_utf8(cp)
        integer, intent(in) :: cp
        if (cp < 128) then
            call put(cp)
        else if (cp < 2048) then
            call put(ior(192, ishft(cp, -6)))
            call put(ior(128, iand(cp, 63)))
        else if (cp < 65536) then
            call put(ior(224, ishft(cp, -12)))
            call put(ior(128, iand(ishft(cp, -6), 63)))
            call put(ior(128, iand(cp, 63)))
        else
            call put(ior(240, ishft(cp, -18)))
            call put(ior(128, iand(ishft(cp, -12), 63)))
            call put(ior(128, iand(ishft(cp, -6), 63)))
            call put(ior(128, iand(cp, 63)))
        end if
    end subroutine put_utf8

    integer function hex4()
        integer :: i, c
        if (pos + 3 > srclen) call fail('short \u escape')
        hex4 = 0
        do i = 0, 3
            c = ichar(src(pos + i:pos + i))
            select case (c)
            case (48:57); c = c - 48
            case (65:70); c = c - 55
            case (97:102); c = c - 87
            case default; call fail('bad hex digit in \u escape')
            end select
            hex4 = hex4 * 16 + c
        end do
        pos = pos + 4
    end function hex4

    ! Validate a JSON number at src(pos) and convert it.
    real(real64) function parse_number() result(v)
        integer :: s, ndig, exp10, e, esign, ios
        integer(int64) :: mant
        logical :: neg
        s = pos
        neg = src(pos:pos) == '-'
        if (neg) pos = pos + 1
        mant = 0
        ndig = 0
        exp10 = 0
        if (.not. is_digit(pos)) call fail('invalid number')
        if (src(pos:pos) == '0') then
            pos = pos + 1
        else
            do while (is_digit(pos))
                call add_digit(mant, ndig)
                pos = pos + 1
            end do
        end if
        if (pos <= srclen) then
            if (src(pos:pos) == '.') then
                pos = pos + 1
                if (.not. is_digit(pos)) call fail('invalid number')
                do while (is_digit(pos))
                    call add_digit(mant, ndig)
                    exp10 = exp10 - 1
                    pos = pos + 1
                end do
            end if
        end if
        if (pos <= srclen) then
            if (src(pos:pos) == 'e' .or. src(pos:pos) == 'E') then
                pos = pos + 1
                esign = 1
                if (pos <= srclen) then
                    if (src(pos:pos) == '+' .or. src(pos:pos) == '-') then
                        if (src(pos:pos) == '-') esign = -1
                        pos = pos + 1
                    end if
                end if
                if (.not. is_digit(pos)) call fail('invalid number')
                e = 0
                do while (is_digit(pos))
                    if (e < 100000) e = e * 10 + (ichar(src(pos:pos)) - 48)
                    pos = pos + 1
                end do
                exp10 = exp10 + esign * e
            end if
        end if
        if (ndig <= 15 .and. abs(exp10) <= 22) then
            v = real(mant, real64)                       ! exact: mant < 10^15 < 2^53
            if (exp10 >= 0) then
                v = v * POW10(exp10)
            else
                v = v / POW10(-exp10)
            end if
            if (neg) v = -v
        else
            read (src(s:pos - 1), *, iostat=ios) v
            if (ios /= 0) call fail('number out of range')
        end if
    end function parse_number

    ! Append digit src(pos) to the mantissa (only significant digits are counted: leading
    ! zeros such as in 0.0001 are not; past 18 digits the fast path is not used anyway).
    subroutine add_digit(mant, ndig)
        integer(int64), intent(inout) :: mant
        integer, intent(inout) :: ndig
        if (ndig > 0 .or. src(pos:pos) /= '0') ndig = ndig + 1
        if (ndig <= 18) mant = mant * 10 + (ichar(src(pos:pos)) - 48)
    end subroutine add_digit

    logical function is_digit(p)
        integer, intent(in) :: p
        is_digit = .false.
        if (p <= srclen) is_digit = src(p:p) >= '0' .and. src(p:p) <= '9'
    end function is_digit

    ! Child of object node obj whose key equals name (0 if absent or obj is not an object).
    integer function member(obj, name) result(c)
        integer, intent(in) :: obj
        character(len=*), intent(in) :: name
        c = 0
        if (obj == 0) return
        if (nkind(obj) /= J_OBJ) return
        c = nfirst(obj)
        do while (c /= 0)
            if (nkl(c) == len(name)) then
                if (pool(nks(c):nks(c) + nkl(c) - 1) == name) return
            end if
            c = nnext(c)
        end do
    end function member

    ! ============================== aggregation =============================

    integer function count_codepoints(s, l) result(n)
        integer, intent(in) :: s, l
        integer :: i
        n = 0
        do i = s, s + l - 1
            if (iand(ichar(pool(i:i)), 192) /= 128) n = n + 1
        end do
    end function count_codepoints

    subroutine table_init(t, cap)
        type(table_t), intent(inout) :: t
        integer, intent(in) :: cap
        t%cap = cap
        t%used = 0
        if (allocated(t%kstart)) deallocate (t%kstart, t%klen, t%cnt, t%khash)
        allocate (t%kstart(cap), t%klen(cap), t%cnt(cap), t%khash(cap))
        t%kstart = 0
        t%cnt = 0
    end subroutine table_init

    integer(int64) function fnv1a(s, l) result(h)
        integer, intent(in) :: s, l
        integer :: i
        h = FNV_OFFSET
        do i = s, s + l - 1
            h = iand(ieor(h, int(ichar(pool(i:i)), int64)) * FNV_PRIME, MASK32)
        end do
    end function fnv1a

    ! Slot of the key pool(s : s+l-1), inserted with count 0 if new.
    integer function table_slot(t, s, l) result(p)
        type(table_t), intent(inout) :: t
        integer, intent(in) :: s, l
        integer(int64) :: h
        h = fnv1a(s, l)
        p = probe(t, h, s, l)
        if (t%kstart(p) /= 0) return
        if (2 * (t%used + 1) > t%cap) then
            call table_grow(t)
            p = probe(t, h, s, l)
        end if
        t%kstart(p) = s
        t%klen(p) = l
        t%khash(p) = h
        t%used = t%used + 1
    end function table_slot

    integer function probe(t, h, s, l) result(p)
        type(table_t), intent(in) :: t
        integer(int64), intent(in) :: h
        integer, intent(in) :: s, l
        p = int(iand(h, int(t%cap - 1, int64))) + 1
        do
            if (t%kstart(p) == 0) return
            if (t%khash(p) == h .and. t%klen(p) == l) then
                if (pool(t%kstart(p):t%kstart(p) + l - 1) == pool(s:s + l - 1)) return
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
            big%cnt(p) = t%cnt(q)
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

    logical function city_before(a, b)
        integer, intent(in) :: a, b
        if (cities%cnt(a) /= cities%cnt(b)) then
            city_before = cities%cnt(a) > cities%cnt(b)
        else
            city_before = less(pool(cities%kstart(a):cities%kstart(a) + cities%klen(a) - 1), &
                               pool(cities%kstart(b):cities%kstart(b) + cities%klen(b) - 1))
        end if
    end function city_before

    ! Output order of two records: score descending, then id ascending.
    logical function rec_before(a, b)
        integer, intent(in) :: a, b
        real(real64) :: sa, sb
        sa = nnum(member(a, 'score'))
        sb = nnum(member(b, 'score'))
        if (sa /= sb) then
            rec_before = sa > sb
        else
            rec_before = nnum(member(a, 'id')) < nnum(member(b, 'id'))
        end if
    end function rec_before

    ! Stable top-down merge sort of x(lo:hi) using scratch w.
    recursive subroutine merge_sort(x, w, lo, hi)
        integer, intent(inout) :: x(:), w(:)
        integer, intent(in) :: lo, hi
        integer :: mid, i, j, k
        if (hi - lo < 1) return
        mid = (lo + hi) / 2
        call merge_sort(x, w, lo, mid)
        call merge_sort(x, w, mid + 1, hi)
        i = lo
        j = mid + 1
        do k = lo, hi
            if (j > hi) then
                w(k) = x(i); i = i + 1
            else if (i > mid) then
                w(k) = x(j); j = j + 1
            else if (rec_before(x(j), x(i))) then
                w(k) = x(j); j = j + 1
            else
                w(k) = x(i); i = i + 1
            end if
        end do
        x(lo:hi) = w(lo:hi)
    end subroutine merge_sort

    ! ============================== serializer ==============================

    subroutine emit(s)
        character(len=*), intent(in) :: s
        character(len=:), allocatable :: bigger
        if (olen + len(s) > len(obuf)) then
            allocate (character(len=max(2 * len(obuf), olen + len(s))) :: bigger)
            bigger(1:olen) = obuf(1:olen)
            call move_alloc(bigger, obuf)
        end if
        obuf(olen + 1:olen + len(s)) = s
        olen = olen + len(s)
    end subroutine emit

    subroutine emit_string(s)
        character(len=*), intent(in) :: s
        character(len=6) :: esc
        integer :: i, c
        call emit('"')
        do i = 1, len(s)
            c = ichar(s(i:i))
            if (c == 34) then
                call emit('\"')
            else if (c == 92) then
                call emit('\\')
            else if (c < 32) then
                write (esc, '(a,z4.4)') '\u', c
                call emit(esc)
            else
                call emit(s(i:i))
            end if
        end do
        call emit('"')
    end subroutine emit_string

    subroutine emit_number(v)
        real(real64), intent(in) :: v
        character(len=32) :: buf
        if (v == aint(v) .and. abs(v) < 1e15_real64) then
            write (buf, '(i0)') int(v, int64)
        else
            write (buf, '(es24.16e3)') v                 ! 17 significant digits: round-trips
        end if
        call emit(trim(adjustl(buf)))
    end subroutine emit_number

end program json
