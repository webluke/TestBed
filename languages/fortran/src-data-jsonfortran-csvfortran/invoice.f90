! Task: invoice - an invoice run with exact integer money.
!
! Third-party variant: csv-fortran 4.0.1 (BSD-3, Jacob Williams) reads the five input files:
! csv_file%read(..., header_row=1) tokenizes every line into csv_string cells and
! csv_file%get(column, cells, ok) hands back one column at a time. csv-fortran splits each line
! on every delimiter and only strips quotes around a whole cell, which is enough here because the
! spec guarantees that no invoice field is quoted or contains a comma (it is not enough for the
! csv task, which is why this variant does not claim it).
!
! Everything after reading is the standard-library version's code: customer ids and SKUs in a
! small open-addressing hash table (Fortran has no hash map), accepted lines in parallel arrays
! grouped per customer by a stable counting sort, customers ordered by a merge sort on the id
! bytes, money as int64 ten-thousandths / cents with the spec's half-up steps, and the invoices
! file assembled in one growing buffer and written with one unformatted stream WRITE.
program invoice
    use, intrinsic :: iso_fortran_env, only: int64, error_unit
    use csv_module, only: csv_file, csv_string
    implicit none
    integer(int64), parameter :: FNV_OFFSET = 2166136261_int64, FNV_PRIME = 16777619_int64
    integer(int64), parameter :: MASK32 = 4294967295_int64

    ! String -> row number. Keys are copied into the table's own pool.
    type :: strmap_t
        integer :: cap = 0, used = 0, pool_len = 0
        character(len=:), allocatable :: pool
        integer, allocatable :: kstart(:), klen(:), val(:)    ! val = 0 marks an empty slot
        integer(int64), allocatable :: khash(:)
    end type strmap_t

    character(len=4096) :: arg(6)
    character(len=:), allocatable :: out
    integer :: out_len
    integer :: i, k, n, nc, np, nt, nd, no
    type(csv_file) :: f
    ! the columns that are used, as csv-fortran returns them
    type(csv_string), allocatable :: c_id(:), c_name(:), c_reg(:), p_sku(:), p_price(:), p_class(:)
    type(csv_string), allocatable :: t_reg(:), t_cls(:), t_bp(:), d_min(:), d_bp(:)
    type(csv_string), allocatable :: o_id(:), o_cust(:), o_sku(:), o_qty(:)
    ! products: price in ten-thousandths, standard tax class?
    integer(int64), allocatable :: price4(:)
    logical, allocatable :: standard(:)
    ! tax rates and discount tiers
    character(len=2), allocatable :: rate_region(:)
    character(len=1), allocatable :: rate_class(:)
    integer(int64), allocatable :: rate_bp(:), tier_min(:), tier_bp(:)
    ! accepted lines
    integer, allocatable :: l_row(:), l_prod(:), l_cust(:), first(:), sorted(:), cust_order(:)
    integer(int64), allocatable :: l_qty(:), l_bp(:), l_amount(:)
    integer :: nlines, rejected, ncust_with, c, j, p, largest
    integer(int64) :: qty, gross4, discount4, bp, taxable_s, taxable_r, subtotal, tax_s, tax_r, total
    integer(int64) :: rs, rr, g_sub, g_tax, largest_total
    type(strmap_t) :: customers, products
    integer :: u

    do i = 1, 6
        call get_command_argument(i, arg(i))
    end do
    call load(arg(1)); call column(1, c_id); call column(2, c_name); call column(3, c_reg)
    call load(arg(2)); call column(1, p_sku); call column(3, p_price); call column(4, p_class)
    call load(arg(4)); call column(1, t_reg); call column(2, t_cls); call column(3, t_bp)
    call load(arg(5)); call column(1, d_min); call column(2, d_bp)
    call load(arg(3)); call column(1, o_id); call column(3, o_cust); call column(4, o_sku); call column(5, o_qty)
    call f%destroy()

    ! ---- customers ----
    nc = size(c_id)
    call map_init(customers, 2 * nc + 16)
    do k = 1, nc
        call map_put(customers, c_id(k)%str, k)
    end do

    ! ---- products ----
    np = size(p_sku)
    allocate (price4(np), standard(np))
    call map_init(products, 2 * np + 16)
    do k = 1, np
        price4(k) = parse_price4(p_price(k)%str)
        standard(k) = p_class(k)%str == 'S'
        call map_put(products, p_sku(k)%str, k)
    end do

    ! ---- tax rates ----
    nt = size(t_reg)
    allocate (rate_region(nt), rate_class(nt), rate_bp(nt))
    do k = 1, nt
        rate_region(k) = t_reg(k)%str
        rate_class(k) = t_cls(k)%str
        rate_bp(k) = to_int(t_bp(k)%str)
    end do

    ! ---- discount tiers, sorted by threshold descending (insertion sort; 5 rows) ----
    nd = size(d_min)
    allocate (tier_min(nd), tier_bp(nd))
    do k = 1, nd
        qty = to_int(d_min(k)%str)
        bp = to_int(d_bp(k)%str)
        j = k
        do while (j > 1)
            if (tier_min(j - 1) >= qty) exit
            tier_min(j) = tier_min(j - 1)
            tier_bp(j) = tier_bp(j - 1)
            j = j - 1
        end do
        tier_min(j) = qty
        tier_bp(j) = bp
    end do

    ! ---- order lines ----
    no = size(o_id)
    allocate (l_row(no), l_prod(no), l_cust(no), l_qty(no), l_bp(no), l_amount(no))
    nlines = 0
    rejected = 0
    do k = 1, no
        c = map_get(customers, o_cust(k)%str)
        p = map_get(products, o_sku(k)%str)
        qty = to_int(o_qty(k)%str)
        if (c == 0 .or. p == 0 .or. qty < 1 .or. qty > 999) then
            rejected = rejected + 1
            cycle
        end if
        bp = 0
        do i = 1, nd                                   ! largest threshold first
            if (qty >= tier_min(i)) then
                bp = tier_bp(i)
                exit
            end if
        end do
        gross4 = qty * price4(p)
        discount4 = (gross4 * bp + 5000) / 10000         ! half-up to 1/10000
        nlines = nlines + 1
        l_row(nlines) = k
        l_prod(nlines) = p
        l_cust(nlines) = c
        l_qty(nlines) = qty
        l_bp(nlines) = bp
        l_amount(nlines) = (gross4 - discount4 + 50) / 100  ! half-up to cents
    end do

    ! ---- group the lines per customer (stable counting sort) ----
    allocate (first(nc + 1), sorted(nlines))
    first = 0
    do k = 1, nlines
        first(l_cust(k) + 1) = first(l_cust(k) + 1) + 1
    end do
    first(1) = 1
    do c = 2, nc + 1
        first(c) = first(c) + first(c - 1)
    end do
    ! first(c) is now where customer c's lines start; fill in file order
    block
        integer, allocatable :: fill(:)
        fill = first
        do k = 1, nlines
            sorted(fill(l_cust(k))) = k
            fill(l_cust(k)) = fill(l_cust(k)) + 1
        end do
    end block
    ! customers with lines, in ascending id order
    ncust_with = 0
    allocate (cust_order(nc))
    do c = 1, nc
        if (first(c + 1) > first(c)) then
            ncust_with = ncust_with + 1
            cust_order(ncust_with) = c
        end if
    end do
    call merge_sort(cust_order(1:ncust_with))

    ! ---- invoices ----
    out_len = 0
    allocate (character(len=1048576) :: out)
    g_sub = 0
    g_tax = 0
    largest = 0
    largest_total = -1
    do i = 1, ncust_with
        c = cust_order(i)
        call put('INVOICE|'); call put_int(int(i, int64)); call put('|')
        call put(c_id(c)%str); call put('|')
        call put(c_name(c)%str); call put('|')
        call put(c_reg(c)%str); call put(achar(10))
        taxable_s = 0
        taxable_r = 0
        do j = first(c), first(c + 1) - 1
            k = sorted(j)
            call put('LINE|'); call put(o_id(l_row(k))%str); call put('|')
            call put(p_sku(l_prod(k))%str); call put('|')
            call put_int(l_qty(k)); call put('|')
            call put_fixed(price4(l_prod(k)), 10000_int64, 4); call put('|')
            call put_int(l_bp(k)); call put('|')
            call put_fixed(l_amount(k), 100_int64, 2); call put(achar(10))
            if (standard(l_prod(k))) then
                taxable_s = taxable_s + l_amount(k)
            else
                taxable_r = taxable_r + l_amount(k)
            end if
        end do
        subtotal = taxable_s + taxable_r
        rs = rate_of(c_reg(c)%str, 'S')
        rr = rate_of(c_reg(c)%str, 'R')
        tax_s = (taxable_s * rs + 5000) / 10000            ! half-up to cents, per class
        tax_r = (taxable_r * rr + 5000) / 10000
        total = subtotal + tax_s + tax_r
        call put('SUBTOTAL|'); call put_fixed(subtotal, 100_int64, 2); call put(achar(10))
        call put('TAX|S|'); call put_int(rs); call put('|'); call put_fixed(taxable_s, 100_int64, 2)
        call put('|'); call put_fixed(tax_s, 100_int64, 2); call put(achar(10))
        call put('TAX|R|'); call put_int(rr); call put('|'); call put_fixed(taxable_r, 100_int64, 2)
        call put('|'); call put_fixed(tax_r, 100_int64, 2); call put(achar(10))
        call put('TOTAL|'); call put_fixed(total, 100_int64, 2); call put(achar(10))
        call put('END'); call put(achar(10))
        g_sub = g_sub + subtotal
        g_tax = g_tax + tax_s + tax_r
        if (total > largest_total) then                  ! ids ascend: the first wins ties
            largest = c
            largest_total = total
        end if
    end do
    call put('GRAND|'); call put_int(int(ncust_with, int64)); call put('|'); call put_int(int(nlines, int64))
    call put('|'); call put_fixed(g_sub, 100_int64, 2); call put('|'); call put_fixed(g_tax, 100_int64, 2)
    call put('|'); call put_fixed(g_sub + g_tax, 100_int64, 2); call put(achar(10))

    open (newunit=u, file=trim(arg(6)), access='stream', form='unformatted', status='replace', action='write')
    write (u) out(1:out_len)
    close (u)

    print '(a,i0)', 'customers=', nc
    print '(a,i0)', 'invoices=', ncust_with
    print '(a,i0)', 'lines=', nlines
    print '(a,i0)', 'rejected=', rejected
    print '(a,a)', 'subtotal=', money(g_sub)
    print '(a,a)', 'tax=', money(g_tax)
    print '(a,a)', 'total=', money(g_sub + g_tax)
    if (largest > 0) then
        print '(a,a,a,a)', 'largest=', c_id(largest)%str, '|', money(largest_total)
    else
        print '(a,a)', 'largest=|', money(largest_total)
    end if

contains

    ! Reads one CSV file (first row = header) into f with csv-fortran.
    subroutine load(path)
        character(len=*), intent(in) :: path
        logical :: ok
        call f%read(trim(path), header_row=1, status_ok=ok)
        if (.not. ok) then
            write (error_unit, '(a)') 'invoice: cannot read ' // trim(path)
            stop 1
        end if
    end subroutine load

    ! Column i of the file last loaded, as csv-fortran's csv_string cells.
    subroutine column(i, cells)
        integer, intent(in) :: i
        type(csv_string), allocatable, intent(out) :: cells(:)
        logical :: ok
        call f%get(i, cells, ok)
        if (.not. ok) then
            write (error_unit, '(a,i0)') 'invoice: no column ', i
            stop 1
        end if
    end subroutine column

    integer(int64) function to_int(s)
        character(len=*), intent(in) :: s
        integer :: i
        to_int = 0
        do i = 1, len(s)
            to_int = to_int * 10 + (ichar(s(i:i)) - 48)
        end do
    end function to_int

    ! "1907.4015" -> 19074015: digits before the point * 10000 + the four digits after it.
    integer(int64) function parse_price4(s)
        character(len=*), intent(in) :: s
        integer :: dot
        dot = index(s, '.')
        parse_price4 = to_int(s(1:dot - 1)) * 10000 + to_int(s(dot + 1:))
    end function parse_price4

    integer(int64) function rate_of(region, cls)
        character(len=*), intent(in) :: region, cls
        integer :: i
        do i = 1, size(rate_bp)
            if (rate_region(i) == region .and. rate_class(i) == cls) then
                rate_of = rate_bp(i)
                return
            end if
        end do
        write (error_unit, '(a)') 'no tax rate for ' // region // ' ' // cls
        stop 1
    end function rate_of

    ! ---- output buffer ----

    subroutine put(s)
        character(len=*), intent(in) :: s
        character(len=:), allocatable :: bigger
        if (out_len + len(s) > len(out)) then
            allocate (character(len=2 * (len(out) + len(s))) :: bigger)
            bigger(1:out_len) = out(1:out_len)
            call move_alloc(bigger, out)
        end if
        out(out_len + 1:out_len + len(s)) = s
        out_len = out_len + len(s)
    end subroutine put

    subroutine put_int(v)
        integer(int64), intent(in) :: v
        character(len=20) :: digits
        integer :: n
        integer(int64) :: x
        x = v
        n = 20
        do
            digits(n:n) = achar(48 + int(mod(x, 10_int64)))
            x = x / 10
            if (x == 0) exit
            n = n - 1
        end do
        call put(digits(n:20))
    end subroutine put_int

    ! v / scale as "<whole>.<fraction, d digits>" (v >= 0)
    subroutine put_fixed(v, scale, d)
        integer(int64), intent(in) :: v, scale
        integer, intent(in) :: d
        character(len=4) :: frac
        integer(int64) :: f
        integer :: i
        call put_int(v / scale)
        call put('.')
        f = mod(v, scale)
        do i = d, 1, -1
            frac(i:i) = achar(48 + int(mod(f, 10_int64)))
            f = f / 10
        end do
        call put(frac(1:d))
    end subroutine put_fixed

    function money(c) result(s)
        integer(int64), intent(in) :: c
        character(len=:), allocatable :: s
        character(len=32) :: buf
        write (buf, '(i0,a,i2.2)') c / 100, '.', mod(c, 100_int64)
        s = trim(buf)
    end function money

    ! ---- string -> row hash table ----

    subroutine map_init(m, cap_hint)
        type(strmap_t), intent(inout) :: m
        integer, intent(in) :: cap_hint
        m%cap = 16
        do while (m%cap < cap_hint)
            m%cap = 2 * m%cap
        end do
        m%used = 0
        m%pool_len = 0
        allocate (character(len=1024) :: m%pool)
        allocate (m%kstart(m%cap), m%klen(m%cap), m%val(m%cap), m%khash(m%cap))
        m%val = 0
    end subroutine map_init

    integer(int64) function fnv1a(s)
        character(len=*), intent(in) :: s
        integer :: i
        fnv1a = FNV_OFFSET
        do i = 1, len(s)
            fnv1a = iand(ieor(fnv1a, int(ichar(s(i:i)), int64)) * FNV_PRIME, MASK32)
        end do
    end function fnv1a

    ! Linear probing: the slot holding s, or the empty slot where it belongs.
    integer function probe(m, h, s) result(p)
        type(strmap_t), intent(in) :: m
        integer(int64), intent(in) :: h
        character(len=*), intent(in) :: s
        p = int(iand(h, int(m%cap - 1, int64))) + 1
        do
            if (m%val(p) == 0) return
            if (m%khash(p) == h .and. m%klen(p) == len(s)) then
                if (m%pool(m%kstart(p):m%kstart(p) + len(s) - 1) == s) return
            end if
            p = iand(p, m%cap - 1) + 1
        end do
    end function probe

    ! Insert s -> v (the capacity was sized for all keys at map_init, load factor <= 1/2).
    subroutine map_put(m, s, v)
        type(strmap_t), intent(inout) :: m
        character(len=*), intent(in) :: s
        integer, intent(in) :: v
        integer(int64) :: h
        integer :: p
        character(len=:), allocatable :: bigger
        h = fnv1a(s)
        p = probe(m, h, s)
        if (m%val(p) == 0) then
            if (m%pool_len + len(s) > len(m%pool)) then
                allocate (character(len=2 * (len(m%pool) + len(s))) :: bigger)
                bigger(1:m%pool_len) = m%pool(1:m%pool_len)
                call move_alloc(bigger, m%pool)
            end if
            m%pool(m%pool_len + 1:m%pool_len + len(s)) = s
            m%kstart(p) = m%pool_len + 1
            m%klen(p) = len(s)
            m%khash(p) = h
            m%pool_len = m%pool_len + len(s)
            m%used = m%used + 1
        end if
        m%val(p) = v
    end subroutine map_put

    ! The row stored for s, or 0.
    integer function map_get(m, s)
        type(strmap_t), intent(in) :: m
        character(len=*), intent(in) :: s
        map_get = m%val(probe(m, fnv1a(s), s))
    end function map_get

    ! ---- ordering ----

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

    ! Sort customer rows by their id bytes (stable merge sort).
    subroutine merge_sort(a)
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
                    else if (less(c_id(a(j))%str, c_id(a(i))%str)) then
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

end program invoice
