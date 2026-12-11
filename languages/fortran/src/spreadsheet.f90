! Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
!
! Approach:
!   * The sheet is read with one stream read and split into lines. Each formula is tokenised by a
!     hand-written scanner and parsed by recursive descent (one RECURSIVE function per grammar
!     level) into a tree kept in parallel node arrays (kind, operator, number, children, cell
!     coordinates; function arguments are a linked list through `nxt`).
!   * Cells are found by (column, row) in an open-addressing hash table of int64 keys (Fortran
!     has no hash map). The defined cells a formula mentions (refs and range members, in every IF
!     branch) are its static dependencies, de-duplicated by sorting.
!   * Evaluation follows Kahn's algorithm with an explicit queue array and a compressed list of
!     each cell's users, so the 10,000-cell chain cannot overflow the stack; formula cells the
!     queue never reaches are on, or downstream of, a cycle and become #CYCLE. Recursion is used
!     only inside one formula's tree.
!   * A value is a real64 plus an error code (0 = number, else #CYCLE / #DIV/0 / #NUM).
!     Number literals are converted with an internal list-directed READ (gfortran rounds that
!     correctly); ** on real64 is C's pow from libm (negative base with a fractional exponent
!     gives NaN, 10**400 gives Infinity: both #NUM, tested with IEEE_IS_FINITE).
!   * %.10g: the value is written with ES17.9E3 (rounded to 10 significant digits), then the
!     digits and exponent are laid out by hand in fixed or scientific form as the spec says.
program spreadsheet
    use, intrinsic :: iso_fortran_env, only: int64, real64, error_unit
    use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
    implicit none
    integer, parameter :: E_NONE = 0, E_CYCLE = 1, E_DIV0 = 2, E_NUM = 3
    integer, parameter :: K_NUM = 1, K_REF = 2, K_RANGE = 3, K_NEG = 4, K_BIN = 5, K_FN = 6
    integer, parameter :: O_ADD = 1, O_SUB = 2, O_MUL = 3, O_DIV = 4, O_POW = 5, O_LT = 6, O_GT = 7, &
                          O_LE = 8, O_GE = 9, O_EQ = 10, O_NE = 11
    integer, parameter :: F_SUM = 1, F_AVG = 2, F_MIN = 3, F_MAX = 4, F_IF = 5, F_ROUND = 6, F_ABS = 7
    integer, parameter :: T_NUM = 1, T_REF = 2, T_NAME = 3, T_OP = 4, T_END = 5

    character(len=4096) :: path
    character(len=:), allocatable :: text
    integer :: u, fsize, ncells, i, j, k, ls, le, eq, nformulas, ncycles, nerrors
    ! cells
    integer, allocatable :: ref_s(:), ref_e(:), con_s(:), con_e(:), ccol(:), crow(:), cast(:), cerr(:)
    real(real64), allocatable :: cval(:)
    logical, allocatable :: done(:)
    ! cell hash table: key = col * 2^32 + row
    integer(int64), allocatable :: hkey(:)
    integer, allocatable :: hval(:)
    integer :: hcap
    ! AST nodes
    integer :: nnodes = 0
    integer, allocatable :: nkind(:), nop(:), na(:), nb(:), nxt(:), nc1(:), nr1(:), nc2(:), nr2(:)
    real(real64), allocatable :: nnum(:)
    ! tokens of the formula being parsed
    integer :: ntok, tpos
    integer, allocatable :: tkind(:), tcol(:), trow(:)
    real(real64), allocatable :: tnum(:)
    character(len=2), allocatable :: top(:)
    ! dependencies and Kahn's algorithm
    integer, allocatable :: dep_list(:), dep_first(:), waiting(:), ufirst(:), users(:), queue(:), fill(:)
    integer :: ndeps, head, tail, nedges
    ! output
    integer, allocatable :: by_key(:)
    real(real64) :: s, v
    integer :: errs, c

    call get_command_argument(1, path)
    open (newunit=u, file=trim(path), access='stream', form='unformatted', status='old', action='read')
    inquire (unit=u, size=fsize)
    allocate (character(len=fsize) :: text)
    if (fsize > 0) read (u) text
    close (u)

    ncells = 0
    do i = 1, fsize
        if (text(i:i) == achar(10)) ncells = ncells + 1
    end do
    allocate (ref_s(ncells), ref_e(ncells), con_s(ncells), con_e(ncells), ccol(ncells), crow(ncells), &
              cast(ncells), cerr(ncells), cval(ncells), done(ncells))
    hcap = 16
    do while (hcap < 2 * ncells)
        hcap = 2 * hcap
    end do
    allocate (hkey(hcap), hval(hcap))
    hval = 0
    allocate (nkind(1024), nop(1024), na(1024), nb(1024), nxt(1024), nc1(1024), nr1(1024), nc2(1024), nr2(1024), nnum(1024))
    allocate (tkind(256), tcol(256), trow(256), tnum(256), top(256))

    ! ---- read the cells ----
    ls = 1
    do k = 1, ncells
        le = ls + index(text(ls:), achar(10)) - 2
        eq = ls + index(text(ls:le), '=') - 1
        ref_s(k) = ls
        ref_e(k) = eq - 1
        j = ls
        ccol(k) = 0
        do while (text(j:j) >= 'A' .and. text(j:j) <= 'Z')
            ccol(k) = ccol(k) * 26 + (ichar(text(j:j)) - 64)
            j = j + 1
        end do
        crow(k) = int(to_int(text(j:eq - 1)))
        call hput(key_of(ccol(k), crow(k)), k)
        con_s(k) = eq + 1                 ! the content is text(con_s(k):con_e(k))
        con_e(k) = le
        ls = le + 2
    end do

    ! ---- parse the formulas, numbers become values ----
    nformulas = 0
    do k = 1, ncells
        i = con_s(k)
        le = con_e(k)
        cerr(k) = E_NONE
        done(k) = .false.
        if (i <= le .and. text(i:i) == '=') then
            nformulas = nformulas + 1
            call tokenize(text(i + 1:le))
            tpos = 1
            cast(k) = p_compare()
            if (tkind(tpos) /= T_END) call fail('trailing tokens in ' // text(i:le))
        else
            cast(k) = 0
            cval(k) = to_real(text(i:le))
            done(k) = .true.
        end if
    end do

    ! ---- dependencies (distinct defined cells per formula) ----
    allocate (dep_first(ncells + 1), dep_list(1024))
    ndeps = 0
    do k = 1, ncells
        dep_first(k) = ndeps + 1
        if (cast(k) /= 0) then
            call collect(cast(k))
            call sort_unique(dep_first(k))
        end if
    end do
    dep_first(ncells + 1) = ndeps + 1

    ! ---- Kahn's algorithm over the formula cells ----
    allocate (waiting(ncells), ufirst(ncells + 1), queue(ncells), fill(ncells + 1))
    waiting = 0
    ufirst = 0
    nedges = 0
    do k = 1, ncells
        if (cast(k) == 0) cycle
        do j = dep_first(k), dep_first(k + 1) - 1
            if (cast(dep_list(j)) == 0) cycle        ! number cells are ready from the start
            waiting(k) = waiting(k) + 1
            ufirst(dep_list(j)) = ufirst(dep_list(j)) + 1
            nedges = nedges + 1
        end do
    end do
    ! prefix sums: users of cell c are users(ufirst(c) : ufirst(c+1)-1)
    fill(1) = 1
    do c = 1, ncells
        fill(c + 1) = fill(c) + ufirst(c)
    end do
    ufirst = fill
    allocate (users(max(1, nedges)))
    do k = 1, ncells
        if (cast(k) == 0) cycle
        do j = dep_first(k), dep_first(k + 1) - 1
            if (cast(dep_list(j)) == 0) cycle
            users(fill(dep_list(j))) = k
            fill(dep_list(j)) = fill(dep_list(j)) + 1
        end do
    end do
    head = 1
    tail = 0
    do k = 1, ncells
        if (cast(k) /= 0 .and. waiting(k) == 0) then
            tail = tail + 1
            queue(tail) = k
        end if
    end do
    do while (head <= tail)
        k = queue(head)
        head = head + 1
        call eval(cast(k), cval(k), cerr(k))
        done(k) = .true.
        do j = ufirst(k), ufirst(k + 1) - 1
            waiting(users(j)) = waiting(users(j)) - 1
            if (waiting(users(j)) == 0) then
                tail = tail + 1
                queue(tail) = users(j)
            end if
        end do
    end do
    ncycles = 0
    nerrors = 0
    do k = 1, ncells
        if (.not. done(k)) then
            cerr(k) = E_CYCLE
            ncycles = ncycles + 1
        end if
        if (cerr(k) /= E_NONE) nerrors = nerrors + 1
    end do

    ! ---- output ----
    print '(a,i0)', 'cells=', ncells
    print '(a,i0)', 'formulas=', nformulas
    print '(a,i0)', 'errors=', nerrors
    print '(a,i0)', 'cycles=', ncycles
    do k = 1, ncells, 97
        print '(a,a,a,a)', 'cell ', text(ref_s(k):ref_e(k)), ' ', value_text(cval(k), cerr(k))
    end do
    ! per column, in ascending row order: sort the cells by (column, row)
    allocate (by_key(ncells))
    by_key = [(k, k=1, ncells)]
    call merge_sort_cells(by_key)
    i = 1
    do while (i <= ncells)
        c = ccol(by_key(i))
        s = 0
        errs = 0
        j = i
        do while (j <= ncells)
            if (ccol(by_key(j)) /= c) exit
            k = by_key(j)
            if (cerr(k) == E_NONE) then
                s = s + cval(k)
            else
                errs = errs + 1
            end if
            j = j + 1
        end do
        k = by_key(i)
        print '(a,a,a,a,a,i0)', 'col ', text(ref_s(k):ref_s(k) + letters_len(k) - 1), ' ', &
            value_text(s, E_NONE), ' ', errs
        i = j
    end do

contains

    subroutine fail(msg)
        character(len=*), intent(in) :: msg
        write (error_unit, '(a)') msg
        stop 1
    end subroutine fail

    integer(int64) function key_of(col, row)
        integer, intent(in) :: col, row
        key_of = int(col, int64) * 4294967296_int64 + int(row, int64)
    end function key_of

    integer function letters_len(k)
        integer, intent(in) :: k
        letters_len = 0
        do while (text(ref_s(k) + letters_len:ref_s(k) + letters_len) >= 'A' .and. &
                  text(ref_s(k) + letters_len:ref_s(k) + letters_len) <= 'Z')
            letters_len = letters_len + 1
        end do
    end function letters_len

    integer(int64) function to_int(s)
        character(len=*), intent(in) :: s
        integer :: i
        to_int = 0
        do i = 1, len(s)
            to_int = to_int * 10 + (ichar(s(i:i)) - 48)
        end do
    end function to_int

    real(real64) function to_real(s)
        character(len=*), intent(in) :: s
        read (s, *) to_real
    end function to_real

    ! ---- cell hash table ----

    subroutine hput(key, val)
        integer(int64), intent(in) :: key
        integer, intent(in) :: val
        integer :: p
        p = hslot(key)
        hkey(p) = key
        hval(p) = val
    end subroutine hput

    integer function hslot(key) result(p)
        integer(int64), intent(in) :: key
        integer(int64) :: h
        h = key * 2654435761_int64 + ishft(key, -29)
        p = int(iand(h, int(hcap - 1, int64))) + 1
        do while (hval(p) /= 0)
            if (hkey(p) == key) return
            p = iand(p, hcap - 1) + 1
        end do
    end function hslot

    integer function cell_at(col, row)          ! 0 if the cell is not in the file
        integer, intent(in) :: col, row
        cell_at = hval(hslot(key_of(col, row)))
    end function cell_at

    ! ---- tokenizer ----

    subroutine tokenize(f)
        character(len=*), intent(in) :: f
        integer :: p, n, s0, col
        n = len(f)
        p = 1
        ntok = 0
        do
            do while (p <= n)
                if (f(p:p) /= ' ') exit
                p = p + 1
            end do
            if (ntok + 1 > size(tkind)) call grow_tokens()
            ntok = ntok + 1
            if (p > n) then
                tkind(ntok) = T_END
                return
            end if
            if (f(p:p) >= '0' .and. f(p:p) <= '9') then
                s0 = p
                do while (p <= n)
                    if (f(p:p) < '0' .or. f(p:p) > '9') exit
                    p = p + 1
                end do
                if (p < n) then
                    if (f(p:p) == '.' .and. f(p + 1:p + 1) >= '0' .and. f(p + 1:p + 1) <= '9') then
                        p = p + 1
                        do while (p <= n)
                            if (f(p:p) < '0' .or. f(p:p) > '9') exit
                            p = p + 1
                        end do
                    end if
                end if
                tkind(ntok) = T_NUM
                tnum(ntok) = to_real(f(s0:p - 1))
            else if (f(p:p) >= 'A' .and. f(p:p) <= 'Z') then
                s0 = p
                col = 0
                do while (p <= n)
                    if (f(p:p) < 'A' .or. f(p:p) > 'Z') exit
                    col = col * 26 + (ichar(f(p:p)) - 64)
                    p = p + 1
                end do
                if (p <= n .and. f(min(p, n):min(p, n)) >= '0' .and. f(min(p, n):min(p, n)) <= '9') then
                    tkind(ntok) = T_REF
                    tcol(ntok) = col
                    s0 = p
                    do while (p <= n)
                        if (f(p:p) < '0' .or. f(p:p) > '9') exit
                        p = p + 1
                    end do
                    trow(ntok) = int(to_int(f(s0:p - 1)))
                else
                    tkind(ntok) = T_NAME
                    select case (f(s0:p - 1))
                    case ('SUM'); tcol(ntok) = F_SUM
                    case ('AVG'); tcol(ntok) = F_AVG
                    case ('MIN'); tcol(ntok) = F_MIN
                    case ('MAX'); tcol(ntok) = F_MAX
                    case ('IF'); tcol(ntok) = F_IF
                    case ('ROUND'); tcol(ntok) = F_ROUND
                    case ('ABS'); tcol(ntok) = F_ABS
                    case default; call fail('unknown function ' // f(s0:p - 1))
                    end select
                end if
            else if (p < n .and. (f(p:min(p + 1, n)) == '<>' .or. f(p:min(p + 1, n)) == '<=' &
                                  .or. f(p:min(p + 1, n)) == '>=')) then
                tkind(ntok) = T_OP
                top(ntok) = f(p:p + 1)
                p = p + 2
            else if (index('+-*/^(),:<>=', f(p:p)) > 0) then
                tkind(ntok) = T_OP
                top(ntok) = f(p:p)
                p = p + 1
            else
                call fail('bad character in formula ' // f)
            end if
        end do
    end subroutine tokenize

    subroutine grow_tokens()
        integer, allocatable :: i1(:), i2(:), i3(:)
        real(real64), allocatable :: r1(:)
        character(len=2), allocatable :: c1(:)
        integer :: n
        n = size(tkind)
        allocate (i1(2 * n), i2(2 * n), i3(2 * n), r1(2 * n), c1(2 * n))
        i1(1:n) = tkind; i2(1:n) = tcol; i3(1:n) = trow; r1(1:n) = tnum; c1(1:n) = top
        call move_alloc(i1, tkind); call move_alloc(i2, tcol); call move_alloc(i3, trow)
        call move_alloc(r1, tnum); call move_alloc(c1, top)
    end subroutine grow_tokens

    logical function is_op(t)
        character(len=*), intent(in) :: t
        is_op = tkind(tpos) == T_OP
        if (is_op) is_op = trim(top(tpos)) == t
    end function is_op

    subroutine expect(t)
        character(len=*), intent(in) :: t
        if (.not. is_op(t)) call fail('expected ' // t)
        tpos = tpos + 1
    end subroutine expect

    ! ---- parser: one recursive function per grammar level, each returns a node index ----

    integer function new_node(kind, op, a, b)
        integer, intent(in) :: kind, op, a, b
        if (nnodes + 1 > size(nkind)) call grow_nodes()
        nnodes = nnodes + 1
        new_node = nnodes
        nkind(nnodes) = kind
        nop(nnodes) = op
        na(nnodes) = a
        nb(nnodes) = b
        nxt(nnodes) = 0
    end function new_node

    subroutine grow_nodes()
        integer, allocatable :: t(:)
        real(real64), allocatable :: r(:)
        integer :: n
        n = size(nkind)
        allocate (t(2 * n)); t(1:n) = nkind; call move_alloc(t, nkind)
        allocate (t(2 * n)); t(1:n) = nop; call move_alloc(t, nop)
        allocate (t(2 * n)); t(1:n) = na; call move_alloc(t, na)
        allocate (t(2 * n)); t(1:n) = nb; call move_alloc(t, nb)
        allocate (t(2 * n)); t(1:n) = nxt; call move_alloc(t, nxt)
        allocate (t(2 * n)); t(1:n) = nc1; call move_alloc(t, nc1)
        allocate (t(2 * n)); t(1:n) = nr1; call move_alloc(t, nr1)
        allocate (t(2 * n)); t(1:n) = nc2; call move_alloc(t, nc2)
        allocate (t(2 * n)); t(1:n) = nr2; call move_alloc(t, nr2)
        allocate (r(2 * n)); r(1:n) = nnum; call move_alloc(r, nnum)
    end subroutine grow_nodes

    recursive integer function p_compare() result(node)
        integer :: op, b
        node = p_additive()
        op = 0
        if (is_op('<')) op = O_LT
        if (is_op('>')) op = O_GT
        if (is_op('<=')) op = O_LE
        if (is_op('>=')) op = O_GE
        if (is_op('=')) op = O_EQ
        if (is_op('<>')) op = O_NE
        if (op /= 0) then
            tpos = tpos + 1
            b = p_additive()
            node = new_node(K_BIN, op, node, b)
        end if
    end function p_compare

    recursive integer function p_additive() result(node)
        integer :: op, b
        node = p_term()
        do
            if (is_op('+')) then
                op = O_ADD
            else if (is_op('-')) then
                op = O_SUB
            else
                exit
            end if
            tpos = tpos + 1
            b = p_term()
            node = new_node(K_BIN, op, node, b)
        end do
    end function p_additive

    recursive integer function p_term() result(node)
        integer :: op, b
        node = p_unary()
        do
            if (is_op('*')) then
                op = O_MUL
            else if (is_op('/')) then
                op = O_DIV
            else
                exit
            end if
            tpos = tpos + 1
            b = p_unary()
            node = new_node(K_BIN, op, node, b)
        end do
    end function p_term

    recursive integer function p_unary() result(node)
        integer :: a
        if (is_op('-')) then
            tpos = tpos + 1
            a = p_unary()
            node = new_node(K_NEG, 0, a, 0)
        else
            node = p_power()
        end if
    end function p_unary

    recursive integer function p_power() result(node)
        integer :: b
        node = p_primary()
        if (is_op('^')) then                              ! right-associative; exponent may be negated
            tpos = tpos + 1
            b = p_unary()
            node = new_node(K_BIN, O_POW, node, b)
        end if
    end function p_power

    recursive integer function p_primary() result(node)
        integer :: last, arg, fn
        select case (tkind(tpos))
        case (T_NUM)
            node = new_node(K_NUM, 0, 0, 0)
            nnum(node) = tnum(tpos)
            tpos = tpos + 1
        case (T_REF)
            node = new_node(K_REF, 0, 0, 0)
            nc1(node) = tcol(tpos)
            nr1(node) = trow(tpos)
            tpos = tpos + 1
        case (T_NAME)
            fn = tcol(tpos)
            tpos = tpos + 1
            call expect('(')
            node = new_node(K_FN, fn, 0, 0)
            arg = p_argument()
            na(node) = arg
            last = arg
            do while (is_op(','))
                tpos = tpos + 1
                arg = p_argument()
                nxt(last) = arg
                last = arg
            end do
            call expect(')')
        case default
            call expect('(')
            node = p_compare()
            call expect(')')
        end select
    end function p_primary

    recursive integer function p_argument() result(node)
        if (tpos + 2 <= ntok .and. tkind(tpos) == T_REF) then
            if (tkind(tpos + 1) == T_OP .and. tkind(tpos + 2) == T_REF .and. top(tpos + 1) == ':') then
                node = new_node(K_RANGE, 0, 0, 0)
                nc1(node) = min(tcol(tpos), tcol(tpos + 2))
                nr1(node) = min(trow(tpos), trow(tpos + 2))
                nc2(node) = max(tcol(tpos), tcol(tpos + 2))
                nr2(node) = max(trow(tpos), trow(tpos + 2))
                tpos = tpos + 3
                return
            end if
        end if
        node = p_compare()
    end function p_argument

    ! ---- dependencies ----

    subroutine add_dep(c)
        integer, intent(in) :: c
        integer, allocatable :: bigger(:)
        if (ndeps + 1 > size(dep_list)) then
            allocate (bigger(2 * size(dep_list)))
            bigger(1:ndeps) = dep_list(1:ndeps)
            call move_alloc(bigger, dep_list)
        end if
        ndeps = ndeps + 1
        dep_list(ndeps) = c
    end subroutine add_dep

    recursive subroutine collect(node)
        integer, intent(in) :: node
        integer :: r, c, a
        select case (nkind(node))
        case (K_REF)
            c = cell_at(nc1(node), nr1(node))
            if (c /= 0) call add_dep(c)
        case (K_RANGE)
            do r = nr1(node), nr2(node)
                do c = nc1(node), nc2(node)
                    if (cell_at(c, r) /= 0) call add_dep(cell_at(c, r))
                end do
            end do
        case (K_NEG)
            call collect(na(node))
        case (K_BIN)
            call collect(na(node))
            call collect(nb(node))
        case (K_FN)
            a = na(node)
            do while (a /= 0)
                call collect(a)
                a = nxt(a)
            end do
        end select
    end subroutine collect

    ! Sort dep_list(first:ndeps) (insertion sort; lists are short) and drop duplicates.
    subroutine sort_unique(first)
        integer, intent(in) :: first
        integer :: i, j, x, m
        do i = first + 1, ndeps
            x = dep_list(i)
            j = i
            do while (j > first)
                if (dep_list(j - 1) <= x) exit
                dep_list(j) = dep_list(j - 1)
                j = j - 1
            end do
            dep_list(j) = x
        end do
        m = first - 1
        do i = first, ndeps
            if (m >= first) then
                if (dep_list(m) == dep_list(i)) cycle
            end if
            m = m + 1
            dep_list(m) = dep_list(i)
        end do
        ndeps = m
    end subroutine sort_unique

    ! ---- evaluation ----

    subroutine finite(x, err)
        real(real64), intent(in) :: x
        integer, intent(inout) :: err
        if (.not. ieee_is_finite(x)) err = E_NUM
    end subroutine finite

    recursive subroutine eval(node, x, err)
        integer, intent(in) :: node
        real(real64), intent(out) :: x
        integer, intent(out) :: err
        real(real64) :: y
        integer :: e2, c
        x = 0
        err = E_NONE
        select case (nkind(node))
        case (K_NUM)
            x = nnum(node)
        case (K_REF)
            c = cell_at(nc1(node), nr1(node))
            if (c /= 0) then
                x = cval(c)
                err = cerr(c)
            end if
        case (K_NEG)
            call eval(na(node), x, err)
            if (err == E_NONE) x = -x
        case (K_BIN)
            call eval(na(node), x, err)
            if (err /= E_NONE) return
            call eval(nb(node), y, e2)
            if (e2 /= E_NONE) then
                err = e2
                return
            end if
            select case (nop(node))
            case (O_ADD); x = x + y; call finite(x, err)
            case (O_SUB); x = x - y; call finite(x, err)
            case (O_MUL); x = x * y; call finite(x, err)
            case (O_DIV)
                if (y == 0) then
                    err = E_DIV0
                else
                    x = x / y
                    call finite(x, err)
                end if
            case (O_POW); x = x**y; call finite(x, err)
            case (O_LT); x = merge(1.0_real64, 0.0_real64, x < y)
            case (O_GT); x = merge(1.0_real64, 0.0_real64, x > y)
            case (O_LE); x = merge(1.0_real64, 0.0_real64, x <= y)
            case (O_GE); x = merge(1.0_real64, 0.0_real64, x >= y)
            case (O_EQ); x = merge(1.0_real64, 0.0_real64, x == y)
            case (O_NE); x = merge(1.0_real64, 0.0_real64, x /= y)
            end select
        case (K_FN)
            call call_fn(node, x, err)
        end select
    end subroutine eval

    recursive subroutine call_fn(node, x, err)
        integer, intent(in) :: node
        real(real64), intent(out) :: x
        integer, intent(out) :: err
        real(real64) :: d, m, t, r, acc
        integer :: k, a, nvals, row, col, c
        x = 0
        err = E_NONE
        a = na(node)
        select case (nop(node))
        case (F_IF)
            call eval(a, d, err)
            if (err /= E_NONE) return
            if (d /= 0) then                                ! only the chosen branch
                call eval(nxt(a), x, err)
            else
                call eval(nxt(nxt(a)), x, err)
            end if
        case (F_ABS)
            call eval(a, x, err)
            x = abs(x)
        case (F_ROUND)
            call eval(a, x, err)
            if (err /= E_NONE) return
            call eval(nxt(a), d, err)
            if (err /= E_NONE) return
            if (abs(d) >= 16) then                         ! |truncate(d)| > 15
                err = E_NUM
                return
            end if
            k = int(d)                                      ! truncates toward zero
            m = 10.0_real64**abs(k)                         ! exact
            if (k >= 0) then
                t = abs(x) * m + 0.5_real64
            else
                t = abs(x) / m + 0.5_real64
            end if
            if (.not. ieee_is_finite(t)) then
                err = E_NUM
                return
            end if
            if (k >= 0) then
                r = aint(t) / m                             ! t > 0, so aint = floor
            else
                r = aint(t) * m
            end if
            x = merge(-r, r, x < 0)
        case default                                        ! SUM AVG MIN MAX
            acc = 0
            nvals = 0
            do while (a /= 0)
                if (nkind(a) == K_RANGE) then
                    do row = nr1(a), nr2(a)                 ! row-major, defined cells only
                        do col = nc1(a), nc2(a)
                            c = cell_at(col, row)
                            if (c == 0) cycle
                            if (cerr(c) /= E_NONE) then
                                err = cerr(c)
                                return
                            end if
                            call take(nop(node), cval(c), acc, nvals)
                        end do
                    end do
                else
                    call eval(a, d, err)
                    if (err /= E_NONE) return
                    call take(nop(node), d, acc, nvals)
                end if
                a = nxt(a)
            end do
            select case (nop(node))
            case (F_SUM)
                x = acc
                call finite(x, err)
            case (F_AVG)
                if (nvals == 0) then
                    err = E_DIV0
                else
                    x = acc / nvals
                    call finite(x, err)
                end if
            case default
                x = merge(acc, 0.0_real64, nvals > 0)
            end select
        end select
    end subroutine call_fn

    ! Add one SUM/AVG/MIN/MAX operand to the running result.
    subroutine take(fn, val, acc, nvals)
        integer, intent(in) :: fn
        real(real64), intent(in) :: val
        real(real64), intent(inout) :: acc
        integer, intent(inout) :: nvals
        nvals = nvals + 1
        select case (fn)
        case (F_MIN)
            if (nvals == 1 .or. val < acc) acc = val
        case (F_MAX)
            if (nvals == 1 .or. val > acc) acc = val
        case default
            acc = acc + val
        end select
    end subroutine take

    ! ---- output ----

    ! C's %.10g as the spec spells it out; errors print their names.
    function value_text(x, err) result(txt)
        real(real64), intent(in) :: x
        integer, intent(in) :: err
        character(len=:), allocatable :: txt
        character(len=32) :: es
        character(len=10) :: digits
        integer :: e, decimals, p
        select case (err)
        case (E_CYCLE); txt = '#CYCLE'; return
        case (E_DIV0); txt = '#DIV/0'; return
        case (E_NUM); txt = '#NUM'; return
        end select
        if (x == 0) then
            txt = '0'
            return
        end if
        write (es, '(es17.9e3)') abs(x)                     ! d.ddddddddde+XXX, 10 significant digits
        es = adjustl(es)
        digits = es(1:1) // es(3:11)
        read (es(13:16), *) e
        if (e >= -4 .and. e < 10) then
            decimals = 9 - e
            if (e >= 0) then
                txt = digits(1:e + 1) // '.' // digits(e + 2:10)
            else
                txt = '0.' // repeat('0', -e - 1) // digits
            end if
            if (decimals == 0) txt = digits
            txt = trim_zeros(txt)
        else
            txt = trim_zeros(digits(1:1) // '.' // digits(2:10))
            p = abs(e)
            if (p < 10) then
                txt = txt // 'e' // merge('-', '+', e < 0) // '0' // achar(48 + p)
            else
                write (es, '(i0)') p
                txt = txt // 'e' // merge('-', '+', e < 0) // trim(es)
            end if
        end if
        if (x < 0) txt = '-' // txt
    end function value_text

    function trim_zeros(s) result(t)
        character(len=*), intent(in) :: s
        character(len=:), allocatable :: t
        integer :: n
        t = s
        if (index(t, '.') == 0) return
        n = len(t)
        do while (t(n:n) == '0')
            n = n - 1
        end do
        if (t(n:n) == '.') n = n - 1
        t = t(1:n)
    end function trim_zeros

    ! Sort cell indices by (column, row) (stable bottom-up merge sort).
    subroutine merge_sort_cells(a)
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
                    else if (key_of(ccol(a(j)), crow(a(j))) < key_of(ccol(a(i)), crow(a(i)))) then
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
    end subroutine merge_sort_cells

end program spreadsheet
