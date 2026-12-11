! Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
! urlencoded posts, 303 after a save, 422 with errors).
!
! Approach: a hand-written HTTP/1.1 server on the operating system's sockets, called through
! Fortran's C interoperability (ISO_C_BINDING, bind(C)) as in http.f90: Winsock on Windows, BSD
! sockets on Linux and macOS. One request at a time, which the spec allows: accept, read the head
! up to the blank line and Content-Length bytes of body, route, answer with Content-Length and
! "Connection: close", close. With one request at a time nothing can be corrupted by concurrent
! requests, so the customers live in a plain array indexed by id.
!
! Text stays UTF-8 bytes in Fortran character strings. The customers file is parsed at start-up by
! a hand-written JSON parser (flat node table). Form bodies and query strings are decoded as
! browsers encode them ("+" -> space, %XX -> byte, then invalid UTF-8 bytes -> U+FFFD); the last
! value of a repeated key wins. Code points are counted by skipping UTF-8 continuation bytes.
! Pages are built in a growable buffer; every text from the data goes through html_escape.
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
module bizweb
  use iso_fortran_env, only: int64
  use strutil
  use json
  use netio
  use httpio
  implicit none
  type customer
    character(len=:), allocatable :: name, email, phone, notes
    integer(int64) :: limit = 0
    logical :: active = .false.
  end type
  type text
    character(len=:), allocatable :: s
  end type
  type(customer), allocatable :: customers(:)
  integer :: total
  integer, parameter :: page_size = 50
  character(len=*), parameter :: html_type = 'text/html; charset=utf-8'
contains
  subroutine load_customers(path)
    character(len=*), intent(in) :: path
    character(len=:), allocatable :: bytes
    integer :: u, n, root, arr, c, i
    open (newunit=u, file=path, access='stream', form='unformatted', status='old', action='read')
    inquire (unit=u, size=n)
    allocate(character(len=n) :: bytes)
    read (u) bytes
    close (u)
    root = json_parse(bytes)
    if (root == 0) error stop 'invalid customers JSON'
    arr = json_get(root, 'customers')
    total = json_count(arr)
    allocate(customers(total))
    c = nodes(arr)%first
    do i = 1, total
      customers(i)%name = nodes(json_get(c, 'name'))%sval
      customers(i)%email = nodes(json_get(c, 'email'))%sval
      customers(i)%phone = nodes(json_get(c, 'phone'))%sval
      customers(i)%notes = nodes(json_get(c, 'notes'))%sval
      customers(i)%limit = nodes(json_get(c, 'credit_limit'))%ival
      customers(i)%active = nodes(json_get(c, 'active'))%kind == j_true
      c = nodes(c)%next
    end do
  end subroutine

  function html_escape(s) result(r)
    character(len=*), intent(in) :: s
    character(len=:), allocatable :: r
    type(sbuf) :: b
    integer :: i, start
    start = 1
    do i = 1, len(s)
      select case (s(i:i))
      case ('&', '<', '>', '"', "'")
        call sb_add(b, s(start:i - 1))
        select case (s(i:i))
        case ('&'); call sb_add(b, '&amp;')
        case ('<'); call sb_add(b, '&lt;')
        case ('>'); call sb_add(b, '&gt;')
        case ('"'); call sb_add(b, '&quot;')
        case default; call sb_add(b, '&#x27;')
        end select
        start = i + 1
      end select
    end do
    call sb_add(b, s(start:))
    r = sb_str(b)
  end function

  integer function hexval(c)
    character, intent(in) :: c
    select case (c)
    case ('0':'9'); hexval = iachar(c) - 48
    case ('A':'F'); hexval = iachar(c) - 55
    case ('a':'f'); hexval = iachar(c) - 87
    case default; hexval = -1
    end select
  end function

  ! Browser form decoding: + -> space, %XX -> byte, then the bytes as UTF-8.
  function url_decode(s) result(r)
    character(len=*), intent(in) :: s
    character(len=:), allocatable :: r
    character(len=len(s)) :: t
    integer :: i, n
    i = 1
    n = 0
    do while (i <= len(s))
      n = n + 1
      if (s(i:i) == '+') then
        t(n:n) = ' '
        i = i + 1
      else if (s(i:i) == '%' .and. i + 2 <= len(s)) then
        if (hexval(s(i + 1:i + 1)) >= 0 .and. hexval(s(i + 2:i + 2)) >= 0) then
          t(n:n) = char(hexval(s(i + 1:i + 1)) * 16 + hexval(s(i + 2:i + 2)))
          i = i + 3
        else
          t(n:n) = s(i:i)
          i = i + 1
        end if
      else
        t(n:n) = s(i:i)
        i = i + 1
      end if
    end do
    r = utf8_sanitize(t(1:n))
  end function

  ! The decoded key=value pairs of s (in order; a key without '=' has the value "").
  subroutine parse_pairs(s, keys, vals, n)
    character(len=*), intent(in) :: s
    type(text), allocatable, intent(out) :: keys(:), vals(:)
    integer, intent(out) :: n
    integer :: start, amp, eq
    allocate(keys(count_amp(s) + 1), vals(count_amp(s) + 1))
    n = 0
    start = 1
    do while (start <= len(s))
      amp = index(s(start:), '&')
      if (amp == 0) amp = len(s) - start + 2
      if (amp > 1) then
        n = n + 1
        eq = index(s(start:start + amp - 2), '=')
        if (eq > 0) then
          keys(n)%s = url_decode(s(start:start + eq - 2))
          vals(n)%s = url_decode(s(start + eq:start + amp - 2))
        else
          keys(n)%s = url_decode(s(start:start + amp - 2))
          vals(n)%s = ''
        end if
      end if
      start = start + amp
    end do
  end subroutine

  integer function count_amp(s)
    character(len=*), intent(in) :: s
    integer :: i
    count_amp = 0
    do i = 1, len(s)
      if (s(i:i) == '&') count_amp = count_amp + 1
    end do
  end function

  ! The last value of a key, and whether the key is present.
  function lookup(keys, vals, n, key, found) result(v)
    type(text), intent(in) :: keys(:), vals(:)
    integer, intent(in) :: n
    character(len=*), intent(in) :: key
    logical, intent(out) :: found
    character(len=:), allocatable :: v
    integer :: i
    v = ''
    found = .false.
    do i = n, 1, -1
      if (keys(i)%s == key .and. len(keys(i)%s) == len(key)) then
        v = vals(i)%s
        found = .true.
        return
      end if
    end do
  end function

  ! The failing fields, in the order name, email, credit_limit (rules shared with biz-desktop).
  subroutine validate(name, email, credit, errs, nerr)
    character(len=*), intent(in) :: name, email, credit
    character(len=12), intent(out) :: errs(3)
    integer, intent(out) :: nerr
    integer :: at, i, nat
    logical :: ok
    nerr = 0
    if (utf8_count(name) < 1 .or. utf8_count(name) > 100) call add('name')
    nat = 0
    at = 0
    do i = 1, len(email)
      if (email(i:i) == '@') then
        nat = nat + 1
        at = i
      end if
    end do
    ok = nat == 1 .and. at > 1
    if (ok) ok = utf8_count(email(at + 1:)) > 2 .and. index(email(at + 2:len(email) - 1), '.') > 0
    if (.not. ok) call add('email')
    ok = len(credit) >= 1 .and. len(credit) <= 7 .and. all_digits(credit)
    if (ok) ok = digits_value(credit) <= 1000000
    if (.not. ok) call add('credit_limit')
  contains
    subroutine add(f)
      character(len=*), intent(in) :: f
      nerr = nerr + 1
      errs(nerr) = f
    end subroutine
  end subroutine

  function message(f) result(m)
    character(len=*), intent(in) :: f
    character(len=:), allocatable :: m
    select case (f)
    case ('name'); m = 'Name must be 1 to 100 characters.'
    case ('email'); m = 'Email must look like name@example.com.'
    case default; m = 'Credit limit must be a whole number from 0 to 1000000.'
    end select
  end function

  function list_page(page, pages) result(s)
    integer, intent(in) :: page, pages
    character(len=:), allocatable :: s
    type(sbuf) :: b
    integer :: i
    call sb_add(b, '<!DOCTYPE html>' // achar(10) // '<html><head><meta charset="utf-8"><title>Customers</title>' &
                // '</head><body>' // achar(10) // '<h1>Customers</h1>' // achar(10))
    call sb_add(b, '<table data-page="' // itoa(page) // '" data-pages="' // itoa(pages) // '" data-total="' &
                // itoa(total) // '">' // achar(10))
    call sb_add(b, '<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>' // achar(10))
    do i = page_size * (page - 1) + 1, min(page_size * page, total)
      call sb_add(b, '<tr data-id="' // itoa(i) // '"><td data-field="name">' // html_escape(customers(i)%name))
      call sb_add(b, '</td><td data-field="email">' // html_escape(customers(i)%email))
      call sb_add(b, '</td><td data-field="credit_limit">' // itoa(customers(i)%limit))
      if (customers(i)%active) then
        call sb_add(b, '</td><td data-field="active">yes')
      else
        call sb_add(b, '</td><td data-field="active">no')
      end if
      call sb_add(b, '</td><td><a href="/customers/' // itoa(i) // '/edit">Edit</a></td></tr>' // achar(10))
    end do
    call sb_add(b, '</table>' // achar(10) // '<p>')
    if (page > 1) call sb_add(b, '<a href="/?page=' // itoa(page - 1) // '">Previous</a> ')
    if (page < pages) call sb_add(b, '<a href="/?page=' // itoa(page + 1) // '">Next</a>')
    call sb_add(b, '</p>' // achar(10) // '</body></html>' // achar(10))
    s = sb_str(b)
  end function

  function edit_page(id, name, email, phone, credit, active, notes, saved, errs, nerr) result(s)
    integer, intent(in) :: id, nerr
    character(len=*), intent(in) :: name, email, phone, credit, notes
    logical, intent(in) :: active, saved
    character(len=12), intent(in) :: errs(3)
    character(len=:), allocatable :: s
    type(sbuf) :: b
    integer :: i
    character, parameter :: nl = achar(10)
    call sb_add(b, '<!DOCTYPE html>' // nl // '<html><head><meta charset="utf-8"><title>Edit customer ' // itoa(id) &
                // '</title></head><body>' // nl // '<h1>Customer ' // itoa(id) // '</h1>' // nl)
    if (saved) call sb_add(b, '<p data-saved="1">Saved</p>' // nl)
    if (nerr > 0) then
      call sb_add(b, '<ul data-errors="' // itoa(nerr) // '">' // nl)
      do i = 1, nerr
        call sb_add(b, '<li data-error="' // trim(errs(i)) // '">' // message(trim(errs(i))) // '</li>' // nl)
      end do
      call sb_add(b, '</ul>' // nl)
    end if
    call sb_add(b, '<form method="post" action="/customers/' // itoa(id) // '">' // nl)
    call input('Name', 'name', name)
    call input('Email', 'email', email)
    call input('Phone', 'phone', phone)
    call input('Credit limit', 'credit_limit', credit)
    if (active) then
      call sb_add(b, '<label><input type="checkbox" name="active" value="1" checked> Active</label><br>' // nl)
    else
      call sb_add(b, '<label><input type="checkbox" name="active" value="1"> Active</label><br>' // nl)
    end if
    call sb_add(b, '<label>Notes <textarea name="notes">' // html_escape(notes) // '</textarea></label><br>' // nl)
    call sb_add(b, '<button type="submit">Save</button>' // nl // '</form>' // nl &
                // '<p><a href="/">Back to the list</a></p>' // nl // '</body></html>' // nl)
    s = sb_str(b)
  contains
    subroutine input(label, key, v)
      character(len=*), intent(in) :: label, key, v
      call sb_add(b, '<label>' // label // ' <input type="text" name="' // key // '" value="' // html_escape(v) &
                  // '"></label><br>' // nl)
    end subroutine
  end function

  ! The customer id for a path segment of ASCII digits naming an existing customer, else 0.
  integer function customer_id(t)
    character(len=*), intent(in) :: t
    customer_id = 0
    if (all_digits(t)) then
      if (digits_value(t) >= 1 .and. digits_value(t) <= total) customer_id = int(digits_value(t))
    end if
  end function

  ! Serve one request. Returns .true. when the server is to shut down.
  logical function handle(c) result(stop_now)
    integer(sk), intent(in) :: c
    character(len=:), allocatable :: method, target, body, path, query, p, seg2, seg3
    character(len=:), allocatable :: name, email, phone, credit, notes
    type(text), allocatable :: keys(:), vals(:)
    character(len=12) :: errs(3)
    integer :: q, n, pages, id, nerr, s1, s2
    logical :: ok, found, active, has_query
    stop_now = .false.
    call http_read(c, ok, method, target, body)
    if (.not. ok) return
    q = index(target, '?')
    has_query = q > 0
    if (has_query) then
      path = target(1:q - 1)
      query = target(q + 1:)
    else
      path = target
      query = ''
    end if
    ! /customers/<id> and /customers/<id>/edit
    seg2 = ''
    seg3 = ''
    id = 0
    if (len(path) > 11) then
      if (path(1:11) == '/customers/') then
        s1 = index(path(12:), '/')
        if (s1 == 0) then
          seg2 = path(12:)
        else
          seg2 = path(12:10 + s1)
          seg3 = path(12 + s1:)
          s2 = index(seg3, '/')
          if (s2 > 0) seg2 = ''                                   ! too many segments
        end if
        id = customer_id(seg2)
      end if
    end if
    if (method == 'GET') then
      if (path == '/') then
        pages = (total + page_size - 1) / page_size
        call parse_pairs(query, keys, vals, n)
        p = lookup(keys, vals, n, 'page', found)
        if (.not. found) p = '1'
        ok = all_digits(p)
        if (ok) ok = digits_value(p) >= 1 .and. digits_value(p) <= pages
        if (ok) then
          call http_respond(c, 200, html_type, list_page(int(digits_value(p)), pages))
        else
          call not_found()
        end if
      else if (path == '/shutdown') then
        call http_respond(c, 200, 'text/plain', 'bye')
        stop_now = .true.
      else if (id > 0 .and. index(path(12:), '/') > 0 .and. seg3 == 'edit' .and. len(seg3) == 4) then
        call parse_pairs(query, keys, vals, n)
        p = lookup(keys, vals, n, 'saved', found)
        associate (k => customers(id))
          call http_respond(c, 200, html_type, edit_page(id, k%name, k%email, k%phone, itoa(k%limit), k%active, &
                                                         k%notes, p == '1' .and. len(p) == 1, errs, 0))
        end associate
      else
        call not_found()
      end if
    else if (method == 'POST' .and. .not. has_query .and. id > 0 .and. index(path(12:), '/') == 0) then
      call parse_pairs(body, keys, vals, n)
      name = lookup(keys, vals, n, 'name', found)
      email = lookup(keys, vals, n, 'email', found)
      phone = lookup(keys, vals, n, 'phone', found)
      credit = lookup(keys, vals, n, 'credit_limit', found)
      notes = lookup(keys, vals, n, 'notes', found)
      p = lookup(keys, vals, n, 'active', active)
      call validate(name, email, credit, errs, nerr)
      if (nerr > 0) then
        call http_respond(c, 422, html_type, edit_page(id, name, email, phone, credit, active, notes, .false., errs, nerr))
      else
        customers(id)%name = name
        customers(id)%email = email
        customers(id)%phone = phone
        customers(id)%notes = notes
        customers(id)%limit = digits_value(credit)
        customers(id)%active = active
        call http_respond(c, 303, '', '', '/customers/' // itoa(id) // '/edit?saved=1')
      end if
    else
      call not_found()                                            ! any other method or path
    end if
  contains
    subroutine not_found()
      call http_respond(c, 404, 'text/plain', 'Not Found')
    end subroutine
  end function
end module bizweb

program biz_web
  use bizweb
  implicit none
  integer(sk) :: server, c
  character(len=4096) :: arg
  integer :: port

  call get_command_argument(1, arg)
  read (arg, *) port
  call get_command_argument(2, arg)
  call load_customers(trim(arg))
  server = net_listen(port)
  do
    c = net_accept(server)
    if (c == bad_sock) cycle
    if (handle(c)) then
      call net_close(c)
      stop
    end if
    call net_close(c)
  end do
end program biz_web
