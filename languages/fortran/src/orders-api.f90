! Task: orders-api - JSON REST service for orders with a status workflow and an append-only
! journal that is replayed on start-up.
!
! Approach: a hand-written HTTP/1.1 server on the operating system's sockets through Fortran's C
! interoperability (ISO_C_BINDING, bind(C)), as in http.f90 and biz-web.f90: one request at a
! time, read the head up to the blank line and Content-Length bytes of body, route, answer with
! Content-Length and "Connection: close". Serving one request at a time makes every change atomic:
! apply it, write its journal line and FLUSH (the bytes reach the OS; no fsync), then answer. So
! ids are dense and the journal order is the change order.
!
! Request bodies must be valid UTF-8 and are parsed by a strict hand-written RFC 8259 parser; a
! number is an integer only when its text has no fraction and no exponent. Orders live in arrays
! indexed by id (ids are dense from 1); their lines in two flat arrays; each order links to the
! previous order of the same customer, so a customer's orders are listed newest first from one
! head per customer. Customer ids are kept sorted for a binary search. On start-up the journal is
! replayed line by line (a last line without a newline is ignored) with the same parser.
! ---- strings: a growable byte buffer, integer text, ASCII case, UTF-8 ----
module strutil
  use iso_fortran_env, only: int64
  implicit none
  type sbuf
    character(len=:), allocatable :: d
    integer :: n = 0
  end type
  interface itoa
    module procedure itoa64, itoa32
  end interface
contains
  subroutine sb_add(b, s)
    type(sbuf), intent(inout) :: b
    character(len=*), intent(in) :: s
    character(len=:), allocatable :: t
    integer :: need
    need = b%n + len(s)
    if (.not. allocated(b%d)) allocate(character(len=max(256, need)) :: b%d)
    if (need > len(b%d)) then
      allocate(character(len=max(need, 2 * len(b%d))) :: t)
      t(1:b%n) = b%d(1:b%n)
      call move_alloc(t, b%d)
    end if
    b%d(b%n + 1:need) = s
    b%n = need
  end subroutine

  function sb_str(b) result(s)
    type(sbuf), intent(in) :: b
    character(len=:), allocatable :: s
    if (b%n == 0) then
      s = ''
    else
      s = b%d(1:b%n)
    end if
  end function

  function itoa64(v) result(s)
    integer(int64), intent(in) :: v
    character(len=:), allocatable :: s
    character(len=24) :: t
    integer :: p
    integer(int64) :: x
    if (v == 0) then
      s = '0'
      return
    end if
    x = abs(v)
    p = 25
    do while (x > 0)
      p = p - 1
      t(p:p) = achar(48 + int(mod(x, 10_int64)))
      x = x / 10
    end do
    if (v < 0) then
      p = p - 1
      t(p:p) = '-'
    end if
    s = t(p:24)
  end function

  function itoa32(v) result(s)
    integer, intent(in) :: v
    character(len=:), allocatable :: s
    s = itoa64(int(v, int64))
  end function

  logical function all_digits(s)
    character(len=*), intent(in) :: s
    integer :: i
    all_digits = len(s) > 0
    do i = 1, len(s)
      if (s(i:i) < '0' .or. s(i:i) > '9') all_digits = .false.
    end do
  end function

  ! Decimal digits -> int64, saturating at huge (for "is it in range" checks on long input).
  integer(int64) function digits_value(s)
    character(len=*), intent(in) :: s
    integer :: i
    digits_value = 0
    do i = 1, len(s)
      if (digits_value > (huge(0_int64) - 9) / 10) then
        digits_value = huge(0_int64)
        return
      end if
      digits_value = digits_value * 10 + (iachar(s(i:i)) - 48)
    end do
  end function

  function lower(s) result(r)
    character(len=*), intent(in) :: s
    character(len=len(s)) :: r
    integer :: i
    r = s
    do i = 1, len(s)
      if (s(i:i) >= 'A' .and. s(i:i) <= 'Z') r(i:i) = achar(iachar(s(i:i)) + 32)
    end do
  end function

  ! The code point count of valid UTF-8 (continuation bytes are not counted).
  integer function utf8_count(s)
    character(len=*), intent(in) :: s
    integer :: i
    utf8_count = 0
    do i = 1, len(s)
      if (iand(iachar(s(i:i)), 192) /= 128) utf8_count = utf8_count + 1
    end do
  end function

  function utf8_encode(cp) result(s)
    integer, intent(in) :: cp
    character(len=:), allocatable :: s
    if (cp < 128) then
      s = achar(cp)
    else if (cp < 2048) then
      s = achar(192 + ishft(cp, -6)) // achar(128 + iand(cp, 63))
    else if (cp < 65536) then
      s = achar(224 + ishft(cp, -12)) // achar(128 + iand(ishft(cp, -6), 63)) // achar(128 + iand(cp, 63))
    else
      s = achar(240 + ishft(cp, -18)) // achar(128 + iand(ishft(cp, -12), 63)) &
          // achar(128 + iand(ishft(cp, -6), 63)) // achar(128 + iand(cp, 63))
    end if
  end function

  ! Length of the valid UTF-8 sequence at s(i:), or 0 when it is invalid or truncated.
  integer function utf8_seq(s, i)
    character(len=*), intent(in) :: s
    integer, intent(in) :: i
    integer :: b, k, j, cp, lo
    b = iachar(s(i:i))
    if (b < 128) then
      utf8_seq = 1
      return
    end if
    utf8_seq = 0
    if (b >= 194 .and. b <= 223) then
      k = 2; cp = iand(b, 31); lo = 128
    else if (b >= 224 .and. b <= 239) then
      k = 3; cp = iand(b, 15); lo = 2048
    else if (b >= 240 .and. b <= 244) then
      k = 4; cp = iand(b, 7); lo = 65536
    else
      return
    end if
    if (i + k - 1 > len(s)) return
    do j = i + 1, i + k - 1
      if (iand(iachar(s(j:j)), 192) /= 128) return
      cp = ior(ishft(cp, 6), iand(iachar(s(j:j)), 63))
    end do
    if (cp < lo .or. cp > 1114111 .or. (cp >= 55296 .and. cp <= 57343)) return
    utf8_seq = k
  end function

  logical function utf8_valid(s)
    character(len=*), intent(in) :: s
    integer :: i, k
    utf8_valid = .false.
    i = 1
    do while (i <= len(s))
      k = utf8_seq(s, i)
      if (k == 0) return
      i = i + k
    end do
    utf8_valid = .true.
  end function

  ! Bytes as UTF-8 with every invalid byte replaced by U+FFFD (how browsers decode forms).
  function utf8_sanitize(s) result(r)
    character(len=*), intent(in) :: s
    character(len=:), allocatable :: r
    type(sbuf) :: b
    integer :: i, k
    if (utf8_valid(s)) then
      r = s
      return
    end if
    i = 1
    do while (i <= len(s))
      k = utf8_seq(s, i)
      if (k == 0) then
        call sb_add(b, char(239) // char(191) // char(189))
        i = i + 1
      else
        call sb_add(b, s(i:i + k - 1))
        i = i + k
      end if
    end do
    r = sb_str(b)
  end function
end module strutil
! ---- JSON: a strict RFC 8259 parser into a flat node table ----
! Nodes live in one growable array; an object's or array's children are linked through `next`.
! Strings are kept as UTF-8 bytes (escapes decoded); a number is an integer only when its text
! has no fraction and no exponent (the value saturates at +-huge for very long digit strings).
module json
  use iso_fortran_env, only: int64
  use strutil
  implicit none
  integer, parameter :: j_obj = 1, j_arr = 2, j_str = 3, j_int = 4, j_num = 5, j_true = 6, j_false = 7, j_null = 8
  type jnode
    integer :: kind = 0, first = 0, last = 0, next = 0
    integer(int64) :: ival = 0
    character(len=:), allocatable :: key, sval
  end type
  type(jnode), allocatable :: nodes(:)
  integer :: nnodes = 0
  character(len=:), allocatable, private :: t
  integer, private :: p
  logical, private :: bad
contains
  ! Parse text; returns the root node, or 0 when the text is not valid JSON. Earlier nodes are
  ! discarded.
  integer function json_parse(text) result(root)
    character(len=*), intent(in) :: text
    t = text
    p = 1
    bad = .false.
    nnodes = 0
    if (.not. allocated(nodes)) allocate(nodes(1024))
    root = value()
    call skip_ws()
    if (bad .or. p <= len(t)) root = 0
    deallocate(t)
  end function

  ! The child of an object with this key (the last one if repeated), or 0.
  integer function json_get(obj, key) result(r)
    integer, intent(in) :: obj
    character(len=*), intent(in) :: key
    integer :: c
    r = 0
    if (obj == 0) return
    if (nodes(obj)%kind /= j_obj) return
    c = nodes(obj)%first
    do while (c /= 0)
      if (nodes(c)%key == key) r = c
      c = nodes(c)%next
    end do
  end function

  integer function json_count(arr) result(n)
    integer, intent(in) :: arr
    integer :: c
    n = 0
    c = nodes(arr)%first
    do while (c /= 0)
      n = n + 1
      c = nodes(c)%next
    end do
  end function

  ! A string as JSON: " \ and control characters escaped, everything else raw.
  function json_quote(s) result(r)
    character(len=*), intent(in) :: s
    character(len=:), allocatable :: r
    type(sbuf) :: b
    character(len=16), parameter :: hex = '0123456789abcdef'
    integer :: i, c
    call sb_add(b, '"')
    do i = 1, len(s)
      c = iachar(s(i:i))
      select case (c)
      case (34); call sb_add(b, '\"')
      case (92); call sb_add(b, '\\')
      case (10); call sb_add(b, '\n')
      case (13); call sb_add(b, '\r')
      case (9); call sb_add(b, '\t')
      case (8); call sb_add(b, '\b')
      case (12); call sb_add(b, '\f')
      case (0:7, 11, 14:31); call sb_add(b, '\u00' // hex(c / 16 + 1:c / 16 + 1) // hex(mod(c, 16) + 1:mod(c, 16) + 1))
      case default; call sb_add(b, s(i:i))
      end select
    end do
    call sb_add(b, '"')
    r = sb_str(b)
  end function

  integer function new_node(kind)
    integer, intent(in) :: kind
    type(jnode), allocatable :: bigger(:)
    if (nnodes == size(nodes)) then
      allocate(bigger(2 * size(nodes)))
      bigger(1:nnodes) = nodes(1:nnodes)
      call move_alloc(bigger, nodes)
    end if
    nnodes = nnodes + 1
    nodes(nnodes)%kind = kind
    nodes(nnodes)%first = 0
    nodes(nnodes)%last = 0
    nodes(nnodes)%next = 0
    nodes(nnodes)%ival = 0
    new_node = nnodes
  end function

  subroutine skip_ws()
    do while (p <= len(t))
      if (t(p:p) /= ' ' .and. t(p:p) /= achar(10) .and. t(p:p) /= achar(13) .and. t(p:p) /= achar(9)) exit
      p = p + 1
    end do
  end subroutine

  logical function at(c)
    character, intent(in) :: c
    at = .false.
    if (p <= len(t)) at = t(p:p) == c
  end function

  subroutine add_child(parent, child)
    integer, intent(in) :: parent, child
    if (nodes(parent)%last == 0) then
      nodes(parent)%first = child
    else
      nodes(nodes(parent)%last)%next = child
    end if
    nodes(parent)%last = child
  end subroutine

  recursive integer function value() result(n)
    integer :: c
    character(len=:), allocatable :: k
    n = 0
    call skip_ws()
    if (bad .or. p > len(t)) then
      bad = .true.
      return
    end if
    select case (t(p:p))
    case ('{')
      n = new_node(j_obj)
      p = p + 1
      call skip_ws()
      if (at('}')) then
        p = p + 1
        return
      end if
      do
        call skip_ws()
        if (.not. at('"')) then
          bad = .true.
          return
        end if
        p = p + 1
        k = string()
        call skip_ws()
        if (bad .or. .not. at(':')) then
          bad = .true.
          return
        end if
        p = p + 1
        c = value()
        if (bad) return
        nodes(c)%key = k
        call add_child(n, c)
        call skip_ws()
        if (at(',')) then
          p = p + 1
        else if (at('}')) then
          p = p + 1
          return
        else
          bad = .true.
          return
        end if
      end do
    case ('[')
      n = new_node(j_arr)
      p = p + 1
      call skip_ws()
      if (at(']')) then
        p = p + 1
        return
      end if
      do
        c = value()
        if (bad) return
        call add_child(n, c)
        call skip_ws()
        if (at(',')) then
          p = p + 1
        else if (at(']')) then
          p = p + 1
          return
        else
          bad = .true.
          return
        end if
      end do
    case ('"')
      p = p + 1
      k = string()
      n = new_node(j_str)
      nodes(n)%sval = k
    case ('t')
      n = word('true', j_true)
    case ('f')
      n = word('false', j_false)
    case ('n')
      n = word('null', j_null)
    case ('-', '0':'9')
      n = number()
    case default
      bad = .true.
    end select
  end function

  integer function word(w, kind) result(n)
    character(len=*), intent(in) :: w
    integer, intent(in) :: kind
    n = 0
    if (p + len(w) - 1 > len(t)) then
      bad = .true.
    else if (t(p:p + len(w) - 1) /= w) then
      bad = .true.
    else
      p = p + len(w)
      n = new_node(kind)
    end if
  end function

  integer function digit_run()
    digit_run = 0
    do while (p <= len(t))
      if (t(p:p) < '0' .or. t(p:p) > '9') exit
      p = p + 1
      digit_run = digit_run + 1
    end do
  end function

  ! -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?
  integer function number() result(n)
    integer :: start, istart
    logical :: integral, neg
    start = p
    integral = .true.
    neg = at('-')
    if (neg) p = p + 1
    istart = p
    if (at('0')) then
      p = p + 1
    else if (digit_run() == 0) then
      bad = .true.
      n = 0
      return
    end if
    if (at('.')) then
      p = p + 1
      integral = .false.
      if (digit_run() == 0) bad = .true.
    end if
    if (at('e') .or. at('E')) then
      p = p + 1
      integral = .false.
      if (at('+') .or. at('-')) p = p + 1
      if (digit_run() == 0) bad = .true.
    end if
    if (integral) then
      n = new_node(j_int)
      nodes(n)%ival = digits_value(t(istart:p - 1))
      if (neg) nodes(n)%ival = -nodes(n)%ival
    else
      n = new_node(j_num)
    end if
  end function

  integer function hex4()
    integer :: i, c, v
    hex4 = -1
    if (p + 3 > len(t)) return
    v = 0
    do i = p, p + 3
      c = iachar(t(i:i))
      select case (c)
      case (48:57); v = v * 16 + c - 48
      case (65:70); v = v * 16 + c - 55
      case (97:102); v = v * 16 + c - 87
      case default; return
      end select
    end do
    p = p + 4
    hex4 = v
  end function

  ! The string after an opening quote (p is past it); stops after the closing quote.
  function string() result(s)
    character(len=:), allocatable :: s
    type(sbuf) :: b
    integer :: start, c, h, lo, save
    start = p
    ! fast path: no escapes
    do while (p <= len(t))
      if (t(p:p) == '"' .or. t(p:p) == '\' .or. iachar(t(p:p)) < 32) exit
      p = p + 1
    end do
    if (p <= len(t)) then
      if (t(p:p) == '"') then
        s = t(start:p - 1)
        p = p + 1
        return
      end if
    end if
    call sb_add(b, t(start:p - 1))
    do
      if (p > len(t)) then
        bad = .true.
        exit
      end if
      c = iachar(t(p:p))
      p = p + 1
      if (c == 34) exit
      if (c < 32) then
        bad = .true.
        exit
      end if
      if (c /= 92) then
        call sb_add(b, achar(c))
        cycle
      end if
      if (p > len(t)) then
        bad = .true.
        exit
      end if
      c = iachar(t(p:p))
      p = p + 1
      select case (c)
      case (34, 92, 47); call sb_add(b, achar(c))
      case (98); call sb_add(b, achar(8))
      case (102); call sb_add(b, achar(12))
      case (110); call sb_add(b, achar(10))
      case (114); call sb_add(b, achar(13))
      case (116); call sb_add(b, achar(9))
      case (117)
        h = hex4()
        if (h < 0) then
          bad = .true.
          exit
        end if
        if (h >= 55296 .and. h <= 56319 .and. at('\')) then
          save = p
          p = p + 1
          lo = -1
          if (at('u')) then
            p = p + 1
            lo = hex4()
          end if
          if (lo >= 56320 .and. lo <= 57343) then
            h = 65536 + (h - 55296) * 1024 + (lo - 56320)
          else
            p = save
          end if
        end if
        call sb_add(b, utf8_encode(h))
      case default
        bad = .true.
        exit
      end select
    end do
    s = sb_str(b)
  end function
end module json
! ---- TCP sockets of the OS through bind(C): Winsock on Windows, BSD sockets on Linux/macOS ----
module netio
  use iso_c_binding
  use strutil
  implicit none
#if defined(BENCH_WINDOWS)
  integer, parameter :: sk = c_intptr_t          ! SOCKET
  integer(c_short), parameter :: poll_in = int(z'0100', c_short)   ! POLLRDNORM
#else
  integer, parameter :: sk = c_int               ! file descriptor
  integer(c_short), parameter :: poll_in = 1_c_short               ! POLLIN
#endif
  integer(sk), parameter :: bad_sock = -1        ! INVALID_SOCKET is ~0 on Windows
  type, bind(C) :: pollfd
    integer(sk) :: fd
    integer(c_short) :: events, revents
  end type

  interface
#if defined(BENCH_WINDOWS)
    integer(c_int) function wsa_startup(version, data) bind(C, name='WSAStartup')
      import
      integer(c_short), value :: version
      type(c_ptr), value :: data
    end function
    integer(sk) function sys_socket(af, kind, proto) bind(C, name='socket')
      import
      integer(c_int), value :: af, kind, proto
    end function
    integer(c_int) function sys_bind(s, addr, n) bind(C, name='bind')
      import
      integer(sk), value :: s
      integer(c_int8_t), intent(in) :: addr(16)
      integer(c_int), value :: n
    end function
    integer(c_int) function sys_connect(s, addr, n) bind(C, name='connect')
      import
      integer(sk), value :: s
      integer(c_int8_t), intent(in) :: addr(16)
      integer(c_int), value :: n
    end function
    integer(c_int) function sys_listen(s, backlog) bind(C, name='listen')
      import
      integer(sk), value :: s
      integer(c_int), value :: backlog
    end function
    integer(sk) function sys_accept(s, addr, n) bind(C, name='accept')
      import
      integer(sk), value :: s
      type(c_ptr), value :: addr, n
    end function
    integer(c_int) function sys_recv(s, buf, n, flags) bind(C, name='recv')
      import
      integer(sk), value :: s
      character(kind=c_char) :: buf(*)
      integer(c_int), value :: n, flags
    end function
    integer(c_int) function sys_send(s, buf, n, flags) bind(C, name='send')
      import
      integer(sk), value :: s
      character(kind=c_char), intent(in) :: buf(*)
      integer(c_int), value :: n, flags
    end function
    integer(c_int) function sys_close(s) bind(C, name='closesocket')
      import
      integer(sk), value :: s
    end function
    integer(c_int) function sys_poll(fds, n, timeout) bind(C, name='WSAPoll')
      import
      type(pollfd) :: fds(*)
      integer(c_long), value :: n
      integer(c_int), value :: timeout
    end function
#else
    integer(sk) function sys_socket(af, kind, proto) bind(C, name='socket')
      import
      integer(c_int), value :: af, kind, proto
    end function
    integer(c_int) function sys_setsockopt(s, level, name, val, n) bind(C, name='setsockopt')
      import
      integer(sk), value :: s
      integer(c_int), value :: level, name
      integer(c_int), intent(in) :: val
      integer(c_int32_t), value :: n
    end function
    integer(c_int) function sys_bind(s, addr, n) bind(C, name='bind')
      import
      integer(sk), value :: s
      integer(c_int8_t), intent(in) :: addr(16)
      integer(c_int32_t), value :: n
    end function
    integer(c_int) function sys_connect(s, addr, n) bind(C, name='connect')
      import
      integer(sk), value :: s
      integer(c_int8_t), intent(in) :: addr(16)
      integer(c_int32_t), value :: n
    end function
    integer(c_int) function sys_listen(s, backlog) bind(C, name='listen')
      import
      integer(sk), value :: s
      integer(c_int), value :: backlog
    end function
    integer(sk) function sys_accept(s, addr, n) bind(C, name='accept')
      import
      integer(sk), value :: s
      type(c_ptr), value :: addr, n
    end function
    integer(c_intptr_t) function sys_recv(s, buf, n, flags) bind(C, name='recv')
      import
      integer(sk), value :: s
      character(kind=c_char) :: buf(*)
      integer(c_size_t), value :: n
      integer(c_int), value :: flags
    end function
    integer(c_intptr_t) function sys_send(s, buf, n, flags) bind(C, name='send')
      import
      integer(sk), value :: s
      character(kind=c_char), intent(in) :: buf(*)
      integer(c_size_t), value :: n
      integer(c_int), value :: flags
    end function
    integer(c_int) function sys_close(s) bind(C, name='close')
      import
      integer(sk), value :: s
    end function
    integer(c_int) function sys_poll(fds, n, timeout) bind(C, name='poll')
      import
      type(pollfd) :: fds(*)
#if defined(BENCH_MACOS)
      integer(c_int32_t), value :: n
#else
      integer(c_long), value :: n
#endif
      integer(c_int), value :: timeout
    end function
    type(c_funptr) function sys_signal(sig, handler) bind(C, name='signal')
      import
      integer(c_int), value :: sig
      type(c_funptr), value :: handler
    end function
#endif
  end interface
contains
  ! Start the socket library (Winsock), or ignore SIGPIPE so a write to a closed peer fails
  ! with an error instead of ending the process (POSIX).
  subroutine net_init()
#if defined(BENCH_WINDOWS)
    integer(c_int8_t), target, save :: wsadata(512)
    if (wsa_startup(int(z'0202', c_short), c_loc(wsadata)) /= 0) error stop 'WSAStartup failed'
#else
    type(c_funptr) :: old
    old = sys_signal(13_c_int, transfer(1_c_intptr_t, c_null_funptr))  ! SIGPIPE, SIG_IGN
#endif
  end subroutine

  ! sockaddr_in for 127.0.0.1:port (macOS has a length byte before the family byte).
  function loopback(port) result(a)
    integer, intent(in) :: port
    integer(c_int8_t) :: a(16)
    a = 0
#if defined(BENCH_MACOS)
    a(1) = 16
    a(2) = 2
#else
    a(1) = 2
#endif
    a(3) = int(ishft(port, -8) - merge(256, 0, ishft(port, -8) > 127), c_int8_t)
    a(4) = int(iand(port, 255) - merge(256, 0, iand(port, 255) > 127), c_int8_t)
    a(5) = 127
    a(8) = 1
  end function

  ! A listening TCP socket on 127.0.0.1:port.
  integer(sk) function net_listen(port) result(s)
    integer, intent(in) :: port
#if !defined(BENCH_WINDOWS)
    integer(c_int) :: rc
#endif
    call net_init()
    s = sys_socket(2_c_int, 1_c_int, 6_c_int)   ! AF_INET, SOCK_STREAM, IPPROTO_TCP
    if (s == bad_sock) error stop 'socket failed'
#if defined(BENCH_MACOS)
    rc = sys_setsockopt(s, int(z'ffff', c_int), 4_c_int, 1_c_int, 4_c_int32_t)  ! SO_REUSEADDR
#elif !defined(BENCH_WINDOWS)
    rc = sys_setsockopt(s, 1_c_int, 2_c_int, 1_c_int, 4_c_int32_t)
#endif
    if (sys_bind(s, loopback(port), 16) /= 0) error stop 'bind failed'
    if (sys_listen(s, 512_c_int) /= 0) error stop 'listen failed'
  end function

  integer(sk) function net_accept(ls) result(s)
    integer(sk), intent(in) :: ls
    s = sys_accept(ls, c_null_ptr, c_null_ptr)
  end function

  ! A TCP connection to 127.0.0.1:port.
  integer(sk) function net_connect(port) result(s)
    integer, intent(in) :: port
    call net_init()
    s = sys_socket(2_c_int, 1_c_int, 6_c_int)
    if (s == bad_sock) error stop 'socket failed'
    if (sys_connect(s, loopback(port), 16) /= 0) error stop 'connect failed'
  end function

  ! Receive up to len(buf) bytes; <= 0 when the peer closed (or on an error).
  integer function net_recv(s, buf) result(n)
    integer(sk), intent(in) :: s
    character(len=*), intent(inout) :: buf
#if defined(BENCH_WINDOWS)
    n = sys_recv(s, buf, int(len(buf), c_int), 0_c_int)
#else
    n = int(sys_recv(s, buf, int(len(buf), c_size_t), 0_c_int))
#endif
  end function

  ! Send everything; returns .false. when the peer has gone away.
  logical function net_send(s, data) result(ok)
    integer(sk), intent(in) :: s
    character(len=*), intent(in) :: data
    integer :: off, n
    off = 0
    ok = .true.
    do while (off < len(data))
#if defined(BENCH_WINDOWS)
      n = sys_send(s, data(off + 1:), int(len(data) - off, c_int), 0_c_int)
#else
      n = int(sys_send(s, data(off + 1:), int(len(data) - off, c_size_t), 0_c_int))
#endif
      if (n <= 0) then
        ok = .false.
        return
      end if
      off = off + n
    end do
  end function

  subroutine net_close(s)
    integer(sk), intent(in) :: s
    integer(c_int) :: rc
    rc = sys_close(s)
  end subroutine

  ! Wait (no timeout) until some of the sockets are readable; their revents are set.
  subroutine net_poll(fds, n)
    type(pollfd), intent(inout) :: fds(:)
    integer, intent(in) :: n
    integer(c_int) :: rc
#if defined(BENCH_WINDOWS)
    rc = sys_poll(fds, int(n, c_long), -1_c_int)
#elif defined(BENCH_MACOS)
    rc = sys_poll(fds, int(n, c_int32_t), -1_c_int)
#else
    rc = sys_poll(fds, int(n, c_long), -1_c_int)
#endif
  end subroutine
end module netio
! ---- HTTP/1.1 by hand: read one request, write one response (Connection: close) ----
module httpio
  use netio
  use strutil
  implicit none
  character(len=2), parameter :: crlf = achar(13) // achar(10)
contains
  ! Read one request: the head up to the blank line, then Content-Length bytes of body.
  ! ok is .false. when the peer closed the connection early.
  subroutine http_read(s, ok, method, target, body)
    integer(sk), intent(in) :: s
    logical, intent(out) :: ok
    character(len=:), allocatable, intent(out) :: method, target, body
    type(sbuf) :: data
    character(len=65536) :: chunk
    character(len=:), allocatable :: line
    integer :: n, head_end, clen, pos, eol, colon, sp1, sp2, i
    ok = .false.
    head_end = 0
    do
      n = net_recv(s, chunk)
      if (n <= 0) return
      call sb_add(data, chunk(1:n))
      head_end = index(data%d(1:data%n), crlf // crlf)
      if (head_end > 0) exit
    end do
    ! headers: the Content-Length value (case-insensitive name)
    clen = 0
    eol = index(data%d(1:head_end + 1), crlf)
    pos = eol + 2
    do while (pos < head_end + 2)
      i = index(data%d(pos:head_end + 1), crlf)
      if (i == 0) exit
      line = data%d(pos:pos + i - 2)
      colon = index(line, ':')
      if (colon > 0) then
        if (lower(line(1:colon - 1)) == 'content-length') then
          clen = int(digits_value(trim(adjustl(line(colon + 1:)))))
        end if
      end if
      pos = pos + i + 1
    end do
    do while (data%n - (head_end + 3) < clen)
      n = net_recv(s, chunk)
      if (n <= 0) return
      call sb_add(data, chunk(1:n))
    end do
    line = data%d(1:eol - 1)
    sp1 = index(line, ' ')
    if (sp1 == 0) return
    sp2 = index(line(sp1 + 1:), ' ')
    if (sp2 == 0) sp2 = len(line) - sp1 + 1
    method = line(1:sp1 - 1)
    target = line(sp1 + 1:sp1 + sp2 - 1)
    body = data%d(head_end + 4:head_end + 3 + clen)
    ok = .true.
  end subroutine

  function reason(status) result(r)
    integer, intent(in) :: status
    character(len=:), allocatable :: r
    select case (status)
    case (200); r = 'OK'
    case (201); r = 'Created'
    case (303); r = 'See Other'
    case (400); r = 'Bad Request'
    case (409); r = 'Conflict'
    case (422); r = 'Unprocessable Content'
    case default; r = 'Not Found'
    end select
  end function

  ! One response with Content-Length and Connection: close; an empty content type or location
  ! is left out.
  subroutine http_respond(s, status, content_type, body, location)
    integer(sk), intent(in) :: s
    integer, intent(in) :: status
    character(len=*), intent(in) :: content_type, body
    character(len=*), intent(in), optional :: location
    type(sbuf) :: b
    logical :: sent
    call sb_add(b, 'HTTP/1.1 ' // itoa(status) // ' ' // reason(status) // crlf)
    if (len(content_type) > 0) call sb_add(b, 'Content-Type: ' // content_type // crlf)
    if (present(location)) call sb_add(b, 'Location: ' // location // crlf)
    call sb_add(b, 'Content-Length: ' // itoa(len(body)) // crlf // 'Connection: close' // crlf // crlf)
    call sb_add(b, body)
    sent = net_send(s, b%d(1:b%n))
  end subroutine
end module httpio
module orders
  use iso_fortran_env, only: int64
  use strutil
  use json
  use netio
  use httpio
  implicit none
  character(len=9), parameter :: statuses(4) = [character(len=9) :: 'new', 'paid', 'shipped', 'cancelled']
  integer(int64), allocatable :: cust_ids(:)       ! sorted
  integer, allocatable :: cust_head(:)             ! newest order per customer (0 = none)
  ! orders, indexed by id
  integer :: norders = 0
  integer(int64), allocatable :: o_cust(:), o_total(:)
  integer, allocatable :: o_status(:), o_first(:), o_nlines(:), o_prev(:)
  ! lines of all orders
  integer :: nlines = 0
  character(len=8), allocatable :: l_sku(:)
  integer(int64), allocatable :: l_qty(:)
  integer :: journal
contains
  subroutine read_file(path, bytes, exists)
    character(len=*), intent(in) :: path
    character(len=:), allocatable, intent(out) :: bytes
    logical, intent(out) :: exists
    integer :: u, n
    inquire (file=path, exist=exists)
    bytes = ''
    if (.not. exists) return
    open (newunit=u, file=path, access='stream', form='unformatted', status='old', action='read')
    inquire (unit=u, size=n)
    deallocate(bytes)
    allocate(character(len=n) :: bytes)
    if (n > 0) read (u) bytes
    close (u)
  end subroutine

  subroutine load_customers(path)
    character(len=*), intent(in) :: path
    character(len=:), allocatable :: bytes
    integer :: root, arr, c, i, n
    logical :: exists
    call read_file(path, bytes, exists)
    root = json_parse(bytes)
    if (root == 0) error stop 'invalid customers JSON'
    arr = json_get(root, 'customers')
    n = json_count(arr)
    allocate(cust_ids(n), cust_head(n))
    cust_head = 0
    c = nodes(arr)%first
    do i = 1, n
      cust_ids(i) = nodes(json_get(c, 'id'))%ival
      c = nodes(c)%next
    end do
    call sort64(cust_ids)
  end subroutine

  subroutine sort64(a)                                ! insertion sort; the file is in id order
    integer(int64), intent(inout) :: a(:)
    integer :: i, j
    integer(int64) :: v
    do i = 2, size(a)
      v = a(i)
      j = i - 1
      do while (j >= 1)
        if (a(j) <= v) exit
        a(j + 1) = a(j)
        j = j - 1
      end do
      a(j + 1) = v
    end do
  end subroutine

  integer function customer_index(id) result(k)      ! 0 when unknown
    integer(int64), intent(in) :: id
    integer :: lo, hi, mid
    lo = 1
    hi = size(cust_ids)
    k = 0
    do while (lo <= hi)
      mid = (lo + hi) / 2
      if (cust_ids(mid) == id) then
        k = mid
        return
      else if (cust_ids(mid) < id) then
        lo = mid + 1
      else
        hi = mid - 1
      end if
    end do
  end function

  integer function status_code(s)
    character(len=*), intent(in) :: s
    integer :: i
    status_code = 0
    do i = 1, 4
      if (s == trim(statuses(i)) .and. len(s) == len_trim(statuses(i))) status_code = i
    end do
  end function

  subroutine grow()
    integer :: cap
    if (.not. allocated(o_cust)) then
      allocate(o_cust(1024), o_total(1024), o_status(1024), o_first(1024), o_nlines(1024), o_prev(1024))
      allocate(l_sku(4096), l_qty(4096))
    end if
    if (norders + 1 > size(o_cust)) then
      cap = 2 * size(o_cust)
      call g64(o_cust, cap); call g64(o_total, cap)
      call gi(o_status, cap); call gi(o_first, cap); call gi(o_nlines, cap); call gi(o_prev, cap)
    end if
  contains
    subroutine g64(a, n)
      integer(int64), allocatable, intent(inout) :: a(:)
      integer, intent(in) :: n
      integer(int64), allocatable :: b(:)
      allocate(b(n))
      b(1:size(a)) = a
      call move_alloc(b, a)
    end subroutine
    subroutine gi(a, n)
      integer, allocatable, intent(inout) :: a(:)
      integer, intent(in) :: n
      integer, allocatable :: b(:)
      allocate(b(n))
      b(1:size(a)) = a
      call move_alloc(b, a)
    end subroutine
  end subroutine

  subroutine add_line(sku, qty)
    character(len=*), intent(in) :: sku
    integer(int64), intent(in) :: qty
    character(len=8), allocatable :: s2(:)
    integer(int64), allocatable :: q2(:)
    if (nlines + 1 > size(l_sku)) then
      allocate(s2(2 * size(l_sku)), q2(2 * size(l_sku)))
      s2(1:nlines) = l_sku(1:nlines)
      q2(1:nlines) = l_qty(1:nlines)
      call move_alloc(s2, l_sku)
      call move_alloc(q2, l_qty)
    end if
    nlines = nlines + 1
    l_sku(nlines) = sku
    l_qty(nlines) = qty
  end subroutine

  ! Create the next order from the lines of a parsed "lines" array (already checked).
  integer function create(cust, lines_node, status) result(id)
    integer(int64), intent(in) :: cust
    integer, intent(in) :: lines_node, status
    integer :: l, k
    call grow()
    norders = norders + 1
    id = norders
    o_cust(id) = cust
    o_status(id) = status
    o_first(id) = nlines + 1
    o_nlines(id) = 0
    o_total(id) = 0
    l = nodes(lines_node)%first
    do while (l /= 0)
      call add_line(nodes(json_get(l, 'sku'))%sval, nodes(json_get(l, 'qty'))%ival)
      o_nlines(id) = o_nlines(id) + 1
      o_total(id) = o_total(id) + l_qty(nlines)
      l = nodes(l)%next
    end do
    k = customer_index(cust)
    o_prev(id) = cust_head(k)
    cust_head(k) = id
  end function

  function order_json(id) result(s)
    integer, intent(in) :: id
    character(len=:), allocatable :: s
    type(sbuf) :: b
    integer :: i
    call sb_add(b, '{"id":' // itoa(id) // ',"customer_id":' // itoa(o_cust(id)) // ',"status":"' &
                // trim(statuses(o_status(id))) // '","lines":[')
    do i = o_first(id), o_first(id) + o_nlines(id) - 1
      if (i > o_first(id)) call sb_add(b, ',')
      call sb_add(b, '{"sku":"' // l_sku(i) // '","qty":' // itoa(l_qty(i)) // '}')
    end do
    call sb_add(b, '],"total_qty":' // itoa(o_total(id)) // '}')
    s = sb_str(b)
  end function

  subroutine write_journal(line)
    character(len=*), intent(in) :: line
    write (journal) line // achar(10)
    flush (journal)                                   ! reaches the OS; no fsync
  end subroutine

  subroutine replay(path)
    character(len=*), intent(in) :: path
    character(len=:), allocatable :: bytes
    integer :: start, nl, root, o, id
    logical :: exists
    call read_file(path, bytes, exists)
    start = 1
    do
      nl = index(bytes(start:), achar(10))
      if (nl == 0) exit                               ! a last line without \n is ignored
      root = json_parse(bytes(start:start + nl - 2))
      if (root == 0) error stop 'corrupt journal line'
      if (nodes(json_get(root, 'op'))%sval == 'create') then
        o = json_get(root, 'order')
        id = create(nodes(json_get(o, 'customer_id'))%ival, json_get(o, 'lines'), &
                    status_code(nodes(json_get(o, 'status'))%sval))
      else
        id = int(nodes(json_get(root, 'id'))%ival)
        o_status(id) = status_code(nodes(json_get(root, 'status'))%sval)
      end if
      start = start + nl
    end do
  end subroutine

  logical function is_sku(s)
    character(len=*), intent(in) :: s
    integer :: i
    is_sku = len(s) == 8
    if (.not. is_sku) return
    do i = 1, 3
      if (s(i:i) < 'A' .or. s(i:i) > 'Z') is_sku = .false.
    end do
    if (s(4:4) /= '-') is_sku = .false.
    do i = 5, 8
      if (s(i:i) < '0' .or. s(i:i) > '9') is_sku = .false.
    end do
  end function

  ! Check a POST /orders body: status 0 and the parsed root when it is acceptable, else the
  ! status and the error code.
  subroutine check_order(body, status, code, root)
    character(len=*), intent(in) :: body
    integer, intent(out) :: status, root
    character(len=:), allocatable, intent(out) :: code
    integer :: cid, lines, l, n, sku, qty
    status = 400
    code = 'bad_request'
    root = 0
    if (.not. utf8_valid(body)) return
    root = json_parse(body)
    if (root == 0) return
    if (nodes(root)%kind /= j_obj) return
    cid = json_get(root, 'customer_id')
    lines = json_get(root, 'lines')
    if (cid == 0 .or. lines == 0) return
    if (nodes(cid)%kind /= j_int .or. nodes(lines)%kind /= j_arr) return
    l = nodes(lines)%first
    do while (l /= 0)
      if (nodes(l)%kind /= j_obj) return
      sku = json_get(l, 'sku')
      qty = json_get(l, 'qty')
      if (sku == 0 .or. qty == 0) return
      if (nodes(sku)%kind /= j_str .or. nodes(qty)%kind /= j_int) return
      l = nodes(l)%next
    end do
    status = 422
    if (customer_index(nodes(cid)%ival) == 0) then
      code = 'unknown_customer'
      return
    end if
    n = json_count(lines)
    if (n < 1 .or. n > 50) then
      code = 'invalid_lines'
      return
    end if
    l = nodes(lines)%first
    do while (l /= 0)
      if (.not. is_sku(nodes(json_get(l, 'sku'))%sval)) then
        code = 'invalid_sku'
        return
      end if
      if (nodes(json_get(l, 'qty'))%ival < 1 .or. nodes(json_get(l, 'qty'))%ival > 999) then
        code = 'invalid_qty'
        return
      end if
      l = nodes(l)%next
    end do
    status = 0
    code = ''
  end subroutine

  ! The last value of a key in an a=b&c=d query string ("" for a key without '='), or def.
  function query_value(query, key, def) result(v)
    character(len=*), intent(in) :: query, key, def
    character(len=:), allocatable :: v, pair
    integer :: start, amp, eq
    v = def
    start = 1
    do while (start <= len(query) + 1)
      amp = index(query(start:), '&')
      if (amp == 0) amp = len(query) - start + 2
      pair = query(start:start + amp - 2)
      eq = index(pair, '=')
      if (eq == 0) eq = len(pair) + 1
      if (pair(1:eq - 1) == key .and. eq - 1 == len(key)) v = pair(min(eq + 1, len(pair) + 1):)
      start = start + amp
    end do
  end function

  ! Serve one request. Returns .true. when the server is to shut down.
  logical function handle(c) result(stop_now)
    integer(sk), intent(in) :: c
    character(len=:), allocatable :: method, target, body, path, query, rest, seg, code, limit
    type(sbuf) :: b
    integer :: q, slash, id, k, i, n, root, st, status
    integer(int64) :: v
    logical :: ok
    stop_now = .false.
    call http_read(c, ok, method, target, body)
    if (.not. ok) return
    q = index(target, '?')
    if (q > 0) then
      path = target(1:q - 1)
      query = target(q + 1:)
    else
      path = target
      query = ''
    end if
    if (method == 'GET' .and. path == '/shutdown') then
      call http_respond(c, 200, 'text/plain', 'bye')
      stop_now = .true.
    else if (method == 'GET' .and. starts(path, '/orders/')) then
      rest = path(9:)
      id = order_id(rest)
      if (id > 0) then
        call json_reply(200, order_json(id))
      else
        call err(404, 'not_found')
      end if
    else if (method == 'GET' .and. starts(path, '/customers/')) then
      rest = path(12:)
      slash = index(rest, '/')
      seg = ''
      if (slash > 0) seg = rest(slash:)
      if (slash == 0 .or. seg /= '/orders' .or. len(seg) /= 7) then
        call err(404, 'not_found')
        return
      end if
      k = 0
      if (all_digits(rest(1:slash - 1))) k = customer_index(digits_value(rest(1:slash - 1)))
      limit = query_value(query, 'limit', '10')
      if (k == 0) then
        call err(404, 'not_found')
      else if (.not. all_digits(limit)) then
        call err(400, 'bad_request')
      else if (digits_value(limit) < 1 .or. digits_value(limit) > 100) then
        call err(400, 'bad_request')
      else
        call sb_add(b, '{"customer_id":' // itoa(cust_ids(k)) // ',"orders":[')
        n = 0
        i = cust_head(k)
        do while (i /= 0 .and. n < digits_value(limit))
          if (n > 0) call sb_add(b, ',')
          call sb_add(b, order_json(i))
          n = n + 1
          i = o_prev(i)
        end do
        call sb_add(b, ']}')
        call json_reply(200, sb_str(b))
      end if
    else if (method == 'POST' .and. target == '/orders' .and. len(target) == 7) then
      call check_order(body, status, code, root)
      if (status /= 0) then
        call err(status, code)
      else
        id = create(nodes(json_get(root, 'customer_id'))%ival, json_get(root, 'lines'), 1)
        call write_journal('{"op":"create","order":' // order_json(id) // '}')
        call http_respond(c, 201, 'application/json', order_json(id), '/orders/' // itoa(id))
      end if
    else if (method == 'PATCH' .and. q == 0 .and. starts(path, '/orders/')) then
      id = order_id(path(9:))
      if (id == 0) then
        call err(404, 'not_found')
        return
      end if
      st = 0
      if (utf8_valid(body)) then
        root = json_parse(body)
        if (root /= 0) then
          if (nodes(root)%kind == j_obj) then
            k = json_get(root, 'status')
            if (k /= 0) then
              if (nodes(k)%kind == j_str) st = status_code(nodes(k)%sval)
            end if
          end if
        end if
      end if
      if (st == 0) then
        call err(400, 'bad_request')
      else if ((o_status(id) == 1 .and. (st == 2 .or. st == 4)) .or. (o_status(id) == 2 .and. st == 3)) then
        o_status(id) = st
        call write_journal('{"op":"status","id":' // itoa(id) // ',"status":"' // trim(statuses(st)) // '"}')
        call json_reply(200, order_json(id))
      else
        call err(409, 'invalid_transition')
      end if
    else
      call err(404, 'not_found')                       ! any other method or path (body read)
    end if
  contains
    logical function starts(s, prefix)
      character(len=*), intent(in) :: s, prefix
      starts = .false.
      if (len(s) >= len(prefix)) starts = s(1:len(prefix)) == prefix
    end function
    integer function order_id(t)                       ! 0 unless all digits naming an order
      character(len=*), intent(in) :: t
      order_id = 0
      if (.not. all_digits(t)) return
      v = digits_value(t)
      if (v >= 1 .and. v <= norders) order_id = int(v)
    end function
    subroutine json_reply(status, text)
      integer, intent(in) :: status
      character(len=*), intent(in) :: text
      call http_respond(c, status, 'application/json', text)
    end subroutine
    subroutine err(status, code)
      integer, intent(in) :: status
      character(len=*), intent(in) :: code
      call json_reply(status, '{"error":"' // code // '"}')
    end subroutine
  end function
end module orders

program orders_api
  use orders
  implicit none
  integer(sk) :: server, c
  character(len=4096) :: arg, journal_path
  integer :: port

  call get_command_argument(1, arg)
  read (arg, *) port
  call get_command_argument(2, arg)
  call load_customers(trim(arg))
  call get_command_argument(3, journal_path)
  call replay(trim(journal_path))
  open (newunit=journal, file=trim(journal_path), access='stream', form='unformatted', position='append', &
        action='write')
  server = net_listen(port)
  do
    c = net_accept(server)
    if (c == bad_sock) cycle
    if (handle(c)) then
      call net_close(c)
      close (journal)
      stop
    end if
    call net_close(c)
  end do
end program orders_api
