! Task: biz-desktop - customer records desktop client: load customers from the records server,
! show them in a list and an edit form, validate and save two edits, read the widgets back.
!
! GUI (tier 3, Windows and macOS) through Fortran's C interoperability (ISO_C_BINDING /
! bind(C)), as in ui-window.f90 and ui-list.f90. The flow (the main program) is shared; each
! platform provides the same few widget operations (make_ui, select_item, set_field, read_form,
! relabel, ...).
!   * Windows: one top-level window whose window procedure is DefWindowProcW itself (the program
!     sets every widget directly, so no Fortran callback is needed) holds the standard controls: a
!     LISTBOX (one "<id> <name>" item per customer), STATIC labels, single-line EDIT controls
!     (ES_AUTOHSCROLL), an auto-check-box BUTTON, a multi-line EDIT for the notes and a Save
!     BUTTON. Widgets are set with SetWindowTextW / BM_SETCHECK / LB_SETCURSEL and read back with
!     GetWindowTextW / BM_GETCHECK / LB_GETTEXT; a list item is renamed by LB_DELETESTRING +
!     LB_INSERTSTRING at its index. The notes control uses CRLF internally, so LF is converted on
!     the way in and out.
!   * macOS: AppKit through the Objective-C runtime (dlopen + objc_msgSend through procedure
!     pointers). The list is an NSTableView whose column is bound to an NSArrayController over
!     NSStrings (Cocoa bindings, as in ui-list); a row is renamed through the controller
!     (removeObjectAtArrangedObjectIndex: + insertObject:atArrangedObjectIndex:) and read back
!     with preparedCellAtColumn:row:. Fields are NSTextFields, the check box an NSButton
!     (checkboxWithTitle:), the notes an NSTextView (setString: / string) in a scroll view.
!
! HTTP: Fortran has no HTTP client, so as the spec allows BOTH customers go over the raw path:
! hand-written HTTP/1.1 requests ("Connection: close", Content-Length bodies) on TCP sockets of
! the OS (Winsock / BSD sockets through bind(C), as in http.f90), one connection per request. JSON
! is parsed by a hand-written parser and written by hand; text stays UTF-8 bytes. Not supported on
! Linux: Xlib (the tier-3 option there) has no list, edit or check-box controls. With
! BENCH_HOLD_MS set (screenshots only) the window stays up after the output with the event loop
! running.
! ---- strings: a growable byte buffer, integer text, ASCII case, UTF-8 ----
module strutil
  use iso_fortran_env, only: int64, int16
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
  ! UTF-8 -> zero-terminated UTF-16 (for the Win32 "W" functions); surrogate pairs above U+FFFF.
  function utf8_to_utf16(s) result(w)
    character(len=*), intent(in) :: s
    integer(int16), allocatable :: w(:)
    integer :: i, k, n, cp, j
    allocate(w(len(s) + 1))
    n = 0
    i = 1
    do while (i <= len(s))
      k = max(1, utf8_seq(s, i))
      cp = iachar(s(i:i))
      if (k > 1) then
        cp = iand(cp, ishft(255, -(k + 1)))
        do j = i + 1, i + k - 1
          cp = ior(ishft(cp, 6), iand(iachar(s(j:j)), 63))
        end do
      end if
      if (cp >= 65536) then
        n = n + 1
        w(n) = u16(55296 + ishft(cp - 65536, -10))
        n = n + 1
        w(n) = u16(56320 + iand(cp - 65536, 1023))
      else
        n = n + 1
        w(n) = u16(cp)
      end if
      i = i + k
    end do
    w(n + 1) = 0
    w = w(1:n + 1)
  end function

  integer(int16) function u16(v)
    integer, intent(in) :: v
    u16 = int(v - merge(65536, 0, v > 32767), int16)
  end function

  ! UTF-16 code units (n of them) -> UTF-8.
  function utf16_to_utf8(w, n) result(s)
    integer(int16), intent(in) :: w(*)
    integer, intent(in) :: n
    character(len=:), allocatable :: s
    type(sbuf) :: b
    integer :: i, cp, lo
    i = 1
    do while (i <= n)
      cp = iand(int(w(i)), 65535)
      i = i + 1
      if (cp >= 55296 .and. cp <= 56319 .and. i <= n) then
        lo = iand(int(w(i)), 65535)
        if (lo >= 56320 .and. lo <= 57343) then
          cp = 65536 + ishft(cp - 55296, 10) + (lo - 56320)
          i = i + 1
        end if
      end if
      call sb_add(b, utf8_encode(cp))
    end do
    s = sb_str(b)
  end function
  ! BENCH_HOLD_MS (screenshots only) in milliseconds, or -1 when it is unset or empty.
  integer function hold_ms()
    character(len=32) :: v
    integer :: n, st
    hold_ms = -1
    call get_environment_variable('BENCH_HOLD_MS', v, n, st)
    if (st /= 0 .or. n == 0) return
    read (v(1:n), *, iostat=st) hold_ms
    if (st /= 0) hold_ms = -1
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
#if defined(BENCH_WINDOWS)
! ---- Win32 (user32/gdi32) through bind(C): a top-level window whose window procedure is
! DefWindowProcW itself (the program sets every widget directly, so no Fortran callback is
! needed), standard child controls, text in and out as UTF-16 ----
module win32
  use iso_c_binding
  use iso_fortran_env, only: int16, int64
  use strutil
  implicit none
  integer(c_int32_t), parameter :: ws_overlappedwindow = int(z'00CF0000', c_int32_t), ws_child = int(z'40000000', c_int32_t)
  integer(c_int32_t), parameter :: ws_visible = int(z'10000000', c_int32_t), ws_border = int(z'00800000', c_int32_t)
  integer(c_int32_t), parameter :: ws_vscroll = int(z'00200000', c_int32_t), ws_tabstop = int(z'00010000', c_int32_t)
  integer(c_int32_t), parameter :: cw_usedefault = -huge(0_c_int32_t) - 1
  type, bind(C) :: wndclassex
    integer(c_int32_t) :: size, style
    type(c_funptr) :: wndproc
    integer(c_int32_t) :: cls_extra, wnd_extra
    type(c_ptr) :: instance, icon, cursor, background, menu_name, class_name, icon_small
  end type
  interface
    integer(c_intptr_t) function def_window_proc(hwnd, msg, wp, lp) bind(C, name='DefWindowProcW')
      import
      type(c_ptr), value :: hwnd
      integer(c_int32_t), value :: msg
      integer(c_intptr_t), value :: wp, lp
    end function
    type(c_ptr) function get_module_handle(name) bind(C, name='GetModuleHandleW')
      import
      type(c_ptr), value :: name
    end function
    type(c_ptr) function load_cursor(inst, id) bind(C, name='LoadCursorW')
      import
      type(c_ptr), value :: inst
      integer(c_intptr_t), value :: id
    end function
    integer(c_int16_t) function register_class_ex(wc) bind(C, name='RegisterClassExW')
      import
      type(wndclassex), intent(in) :: wc
    end function
    integer(c_int) function adjust_window_rect_ex(rect, style, menu, exstyle) bind(C, name='AdjustWindowRectEx')
      import
      integer(c_int32_t) :: rect(4)
      integer(c_int32_t), value :: style, exstyle
      integer(c_int), value :: menu
    end function
    type(c_ptr) function create_window_ex(exstyle, cls, title, style, x, y, w, h, parent, menu, inst, param) &
        bind(C, name='CreateWindowExW')
      import
      integer(c_int32_t), value :: exstyle, style
      integer(c_int16_t), intent(in) :: cls(*), title(*)
      integer(c_int), value :: x, y, w, h
      type(c_ptr), value :: parent, menu, inst, param
    end function
    integer(c_int) function show_window(hwnd, cmd) bind(C, name='ShowWindow')
      import
      type(c_ptr), value :: hwnd
      integer(c_int), value :: cmd
    end function
    integer(c_int) function update_window(hwnd) bind(C, name='UpdateWindow')
      import
      type(c_ptr), value :: hwnd
    end function
    integer(c_int) function destroy_window(hwnd) bind(C, name='DestroyWindow')
      import
      type(c_ptr), value :: hwnd
    end function
    integer(c_intptr_t) function send_message(hwnd, msg, wp, lp) bind(C, name='SendMessageW')
      import
      type(c_ptr), value :: hwnd
      integer(c_int32_t), value :: msg
      integer(c_intptr_t), value :: wp, lp
    end function
    integer(c_int) function peek_message(msg, hwnd, lo, hi, remove) bind(C, name='PeekMessageW')
      import
      integer(c_int8_t) :: msg(48)
      type(c_ptr), value :: hwnd
      integer(c_int32_t), value :: lo, hi, remove
    end function
    integer(c_int) function get_message(msg, hwnd, lo, hi) bind(C, name='GetMessageW')
      import
      integer(c_int8_t) :: msg(48)
      type(c_ptr), value :: hwnd
      integer(c_int32_t), value :: lo, hi
    end function
    integer(c_int) function translate_message(msg) bind(C, name='TranslateMessage')
      import
      integer(c_int8_t) :: msg(48)
    end function
    integer(c_intptr_t) function dispatch_message(msg) bind(C, name='DispatchMessageW')
      import
      integer(c_int8_t) :: msg(48)
    end function
    type(c_ptr) function get_stock_object(id) bind(C, name='GetStockObject')
      import
      integer(c_int), value :: id
    end function
    integer(c_intptr_t) function set_timer(hwnd, id, ms, proc) bind(C, name='SetTimer')
      import
      type(c_ptr), value :: hwnd, proc
      integer(c_intptr_t), value :: id
      integer(c_int32_t), value :: ms
    end function
    integer(c_int) function kill_timer(hwnd, id) bind(C, name='KillTimer')
      import
      type(c_ptr), value :: hwnd
      integer(c_intptr_t), value :: id
    end function
    integer(c_int) function set_window_text(hwnd, text) bind(C, name='SetWindowTextW')
      import
      type(c_ptr), value :: hwnd
      integer(c_int16_t), intent(in) :: text(*)
    end function
    integer(c_int) function get_window_text_length(hwnd) bind(C, name='GetWindowTextLengthW')
      import
      type(c_ptr), value :: hwnd
    end function
    integer(c_int) function get_window_text(hwnd, buf, n) bind(C, name='GetWindowTextW')
      import
      type(c_ptr), value :: hwnd
      integer(c_int16_t) :: buf(*)
      integer(c_int), value :: n
    end function
  end interface
  type(c_ptr) :: hinst, gui_font
contains
  ! Register a window class (DefWindowProcW, the given background brush) and create a top-level
  ! window with a client area of w x h.
  type(c_ptr) function main_window(class_name, title, w, h, brush) result(hwnd)
    character(len=*), intent(in) :: class_name, title
    integer, intent(in) :: w, h, brush
    type(wndclassex), save :: wc
    integer(c_int16_t), allocatable, target, save :: cls(:)
    integer(c_int32_t) :: rect(4)
    integer(c_int) :: rc
    hinst = get_module_handle(c_null_ptr)
    gui_font = get_stock_object(17_c_int)                     ! DEFAULT_GUI_FONT
    cls = utf8_to_utf16(class_name)
    wc%size = 80
    wc%style = 0
    wc%wndproc = c_funloc(def_window_proc)
    wc%cls_extra = 0
    wc%wnd_extra = 0
    wc%instance = hinst
    wc%icon = c_null_ptr
    wc%cursor = load_cursor(c_null_ptr, 32512_c_intptr_t)      ! IDC_ARROW
    wc%background = transfer(int(brush, c_intptr_t), c_null_ptr)
    wc%menu_name = c_null_ptr
    wc%class_name = c_loc(cls)
    wc%icon_small = c_null_ptr
    if (register_class_ex(wc) == 0) error stop 'RegisterClassExW failed'
    rect = [0, 0, w, h]
    rc = adjust_window_rect_ex(rect, ws_overlappedwindow, 0_c_int, 0_c_int32_t)
    hwnd = create_window_ex(0_c_int32_t, cls, utf8_to_utf16(title), ws_overlappedwindow, cw_usedefault, cw_usedefault, &
                            rect(3) - rect(1), rect(4) - rect(2), c_null_ptr, c_null_ptr, hinst, c_null_ptr)
    if (.not. c_associated(hwnd)) error stop 'CreateWindowExW failed'
  end function

  ! A child control of a standard class, with the default GUI font.
  type(c_ptr) function child(parent, kind, text, style, x, y, w, h) result(hwnd)
    type(c_ptr), intent(in) :: parent
    character(len=*), intent(in) :: kind, text
    integer(c_int32_t), intent(in) :: style
    integer, intent(in) :: x, y, w, h
    integer(c_intptr_t) :: r
    hwnd = create_window_ex(0_c_int32_t, utf8_to_utf16(kind), utf8_to_utf16(text), ior(ior(ws_child, ws_visible), style), &
                            x, y, w, h, parent, c_null_ptr, hinst, c_null_ptr)
    if (.not. c_associated(hwnd)) error stop 'CreateWindowExW failed for a control'
    r = send_message(hwnd, int(z'0030', c_int32_t), transfer(gui_font, 0_c_intptr_t), 0_c_intptr_t)   ! WM_SETFONT
  end function

  ! ShowWindow + UpdateWindow (returns after WM_PAINT) + the queued paints of the controls.
  subroutine show_and_paint(hwnd)
    type(c_ptr), intent(in) :: hwnd
    integer(c_int) :: rc
    rc = show_window(hwnd, 1_c_int)                           ! SW_SHOWNORMAL
    rc = update_window(hwnd)
    call pump()
  end subroutine

  subroutine pump()
    integer(c_int8_t) :: m(48)
    integer(c_intptr_t) :: r
    integer(c_int) :: rc
    do while (peek_message(m, c_null_ptr, 0_c_int32_t, 0_c_int32_t, 1_c_int32_t) /= 0)   ! PM_REMOVE
      rc = translate_message(m)
      r = dispatch_message(m)
    end do
  end subroutine

  ! Screenshots only: keep the window up for ms milliseconds with the message loop running
  ! (a Win32 timer, id 0xB0D, ends it).
  subroutine hold_window(hwnd, ms)
    type(c_ptr), intent(in) :: hwnd
    integer, intent(in) :: ms
    integer(c_int8_t) :: m(48)
    integer(c_intptr_t) :: r
    integer(c_int) :: rc
    r = set_timer(hwnd, int(z'B0D', c_intptr_t), int(ms, c_int32_t), c_null_ptr)
    do while (get_message(m, c_null_ptr, 0_c_int32_t, 0_c_int32_t) > 0)
      if (transfer(m(9:12), 0_c_int32_t) == int(z'0113', c_int32_t) .and. &           ! WM_TIMER
          transfer(m(1:8), 0_c_intptr_t) == transfer(hwnd, 0_c_intptr_t) .and. &
          transfer(m(17:24), 0_c_intptr_t) == int(z'B0D', c_intptr_t)) exit
      rc = translate_message(m)
      r = dispatch_message(m)
    end do
    rc = kill_timer(hwnd, int(z'B0D', c_intptr_t))
  end subroutine

  function window_text(hwnd) result(s)
    type(c_ptr), intent(in) :: hwnd
    character(len=:), allocatable :: s
    integer(c_int16_t), allocatable :: buf(:)
    integer(c_int) :: n, got
    n = get_window_text_length(hwnd)
    allocate(buf(n + 1))
    got = get_window_text(hwnd, buf, n + 1)
    s = utf16_to_utf8(buf, int(got))
  end function

  subroutine set_text(hwnd, s)
    type(c_ptr), intent(in) :: hwnd
    character(len=*), intent(in) :: s
    integer(c_int) :: rc
    rc = set_window_text(hwnd, utf8_to_utf16(s))
  end subroutine

  integer(c_intptr_t) function msg(hwnd, m, wp, lp)
    type(c_ptr), intent(in) :: hwnd
    integer, intent(in) :: m
    integer(c_intptr_t), intent(in) :: wp, lp
    msg = send_message(hwnd, int(m, c_int32_t), wp, lp)
  end function

  ! A message whose lparam is a zero-terminated UTF-16 string (LB_ADDSTRING, ...).
  integer(c_intptr_t) function msg_text(hwnd, m, wp, s)
    type(c_ptr), intent(in) :: hwnd
    integer, intent(in) :: m
    integer(c_intptr_t), intent(in) :: wp
    character(len=*), intent(in) :: s
    integer(c_int16_t), allocatable, target :: w(:)
    w = utf8_to_utf16(s)
    msg_text = send_message(hwnd, int(m, c_int32_t), wp, transfer(c_loc(w), 0_c_intptr_t))
  end function

  ! The text of a LISTBOX item.
  function list_item(box, i) result(s)
    type(c_ptr), intent(in) :: box
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    integer(c_int16_t), allocatable, target :: buf(:)
    integer(c_intptr_t) :: n
    n = msg(box, int(z'018A'), int(i, c_intptr_t), 0_c_intptr_t)            ! LB_GETTEXTLEN
    allocate(buf(n + 1))
    n = msg(box, int(z'0189'), int(i, c_intptr_t), transfer(c_loc(buf), 0_c_intptr_t))   ! LB_GETTEXT
    s = utf16_to_utf8(buf, int(n))
  end function
end module win32
#elif defined(BENCH_MACOS)
! ---- AppKit through the Objective-C runtime: libobjc and AppKit are opened at run time with
! dlopen (so the build needs no -framework flags), and objc_msgSend is called through procedure
! pointers with each method's exact prototype (c_f_procpointer); an NSRect argument is passed as
! its four doubles (an all-double struct travels in the same registers as four doubles) ----
module objc
  use iso_c_binding
  use strutil
  implicit none
  interface
    type(c_ptr) function dlopen(path, mode) bind(C, name='dlopen')
      import
      character(kind=c_char), intent(in) :: path(*)
      integer(c_int), value :: mode
    end function
    type(c_funptr) function dlsym(lib, name) bind(C, name='dlsym')
      import
      type(c_ptr), value :: lib
      character(kind=c_char), intent(in) :: name(*)
    end function
  end interface
  abstract interface
    type(c_ptr) function f_name(name) bind(C)
      import
      character(kind=c_char), intent(in) :: name(*)
    end function
    type(c_ptr) function f_0(o, s) bind(C)
      import
      type(c_ptr), value :: o, s
    end function
    integer(c_long) function f_n(o, s) bind(C)
      import
      type(c_ptr), value :: o, s
    end function
    type(c_ptr) function f_p(o, s, a) bind(C)
      import
      type(c_ptr), value :: o, s, a
    end function
    type(c_ptr) function f_ppp(o, s, a, b, c) bind(C)
      import
      type(c_ptr), value :: o, s, a, b, c
    end function
    type(c_ptr) function f_pppp(o, s, a, b, c, d) bind(C)
      import
      type(c_ptr), value :: o, s, a, b, c, d
    end function
    type(c_ptr) function f_l(o, s, a) bind(C)
      import
      type(c_ptr), value :: o, s
      integer(c_long), value :: a
    end function
    type(c_ptr) function f_ll(o, s, a, b) bind(C)
      import
      type(c_ptr), value :: o, s
      integer(c_long), value :: a, b
    end function
    type(c_ptr) function f_pl(o, s, a, b) bind(C)
      import
      type(c_ptr), value :: o, s, a
      integer(c_long), value :: b
    end function
    type(c_ptr) function f_pll(o, s, a, b, c) bind(C)
      import
      type(c_ptr), value :: o, s, a
      integer(c_long), value :: b, c
    end function
    type(c_ptr) function f_d(o, s, a) bind(C)
      import
      type(c_ptr), value :: o, s
      real(c_double), value :: a
    end function
    type(c_ptr) function f_dd(o, s, a, b) bind(C)
      import
      type(c_ptr), value :: o, s
      real(c_double), value :: a, b
    end function
    type(c_ptr) function f_rect(o, s, x, y, w, h) bind(C)
      import
      type(c_ptr), value :: o, s
      real(c_double), value :: x, y, w, h
    end function
    type(c_ptr) function f_window(o, s, x, y, w, h, style, backing, defer) bind(C)
      import
      type(c_ptr), value :: o, s
      real(c_double), value :: x, y, w, h
      integer(c_long), value :: style, backing, defer
    end function
    type(c_ptr) function f_next(o, s, mask, date, mode, dequeue) bind(C)
      import
      type(c_ptr), value :: o, s, date, mode
      integer(c_long), value :: mask, dequeue
    end function
    type(c_ptr) function f_rep(o, s, planes, w, h, bps, spp, alpha, planar, space, row, bpp) bind(C)
      import
      type(c_ptr), value :: o, s, planes, space
      integer(c_long), value :: w, h, bps, spp, alpha, planar, row, bpp
    end function
  end interface
  type(c_funptr), save :: msgsend, getclass, registersel
  type(c_ptr), save :: app = c_null_ptr
contains
  ! Load the runtime and AppKit; start NSApplication as a regular (foreground) app.
  subroutine objc_init()
    type(c_ptr) :: lib, kit, r
    lib = dlopen('/usr/lib/libobjc.A.dylib' // c_null_char, 2_c_int)                   ! RTLD_NOW
    kit = dlopen('/System/Library/Frameworks/AppKit.framework/AppKit' // c_null_char, 2_c_int)
    if (.not. c_associated(lib) .or. .not. c_associated(kit)) error stop 'cannot load libobjc/AppKit'
    msgsend = dlsym(lib, 'objc_msgSend' // c_null_char)
    getclass = dlsym(lib, 'objc_getClass' // c_null_char)
    registersel = dlsym(lib, 'sel_registerName' // c_null_char)
    app = send(cls('NSApplication'), 'sharedApplication')
    r = send_l(app, 'setActivationPolicy:', 0_c_long)    ! NSApplicationActivationPolicyRegular
    r = send(app, 'finishLaunching')
  end subroutine

  type(c_ptr) function cls(name)
    character(len=*), intent(in) :: name
    procedure(f_name), pointer :: f
    call c_f_procpointer(getclass, f)
    cls = f(name // c_null_char)
  end function

  type(c_ptr) function sel(name)
    character(len=*), intent(in) :: name
    procedure(f_name), pointer :: f
    call c_f_procpointer(registersel, f)
    sel = f(name // c_null_char)
  end function

  type(c_ptr) function send(o, name)
    type(c_ptr), intent(in) :: o
    character(len=*), intent(in) :: name
    procedure(f_0), pointer :: f
    call c_f_procpointer(msgsend, f)
    send = f(o, sel(name))
  end function

  integer(c_long) function send_n(o, name)                 ! an NSInteger / BOOL result
    type(c_ptr), intent(in) :: o
    character(len=*), intent(in) :: name
    procedure(f_n), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_n = f(o, sel(name))
  end function

  type(c_ptr) function send_p(o, name, a)
    type(c_ptr), intent(in) :: o, a
    character(len=*), intent(in) :: name
    procedure(f_p), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_p = f(o, sel(name), a)
  end function

  type(c_ptr) function send_ppp(o, name, a, b, c)
    type(c_ptr), intent(in) :: o, a, b, c
    character(len=*), intent(in) :: name
    procedure(f_ppp), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_ppp = f(o, sel(name), a, b, c)
  end function

  type(c_ptr) function send_pppp(o, name, a, b, c, d)
    type(c_ptr), intent(in) :: o, a, b, c, d
    character(len=*), intent(in) :: name
    procedure(f_pppp), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_pppp = f(o, sel(name), a, b, c, d)
  end function

  type(c_ptr) function send_l(o, name, a)
    type(c_ptr), intent(in) :: o
    character(len=*), intent(in) :: name
    integer(c_long), intent(in) :: a
    procedure(f_l), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_l = f(o, sel(name), a)
  end function

  type(c_ptr) function send_ll(o, name, a, b)
    type(c_ptr), intent(in) :: o
    character(len=*), intent(in) :: name
    integer(c_long), intent(in) :: a, b
    procedure(f_ll), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_ll = f(o, sel(name), a, b)
  end function

  type(c_ptr) function send_pl(o, name, a, b)
    type(c_ptr), intent(in) :: o, a
    character(len=*), intent(in) :: name
    integer(c_long), intent(in) :: b
    procedure(f_pl), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_pl = f(o, sel(name), a, b)
  end function

  type(c_ptr) function send_pll(o, name, a, b, c)
    type(c_ptr), intent(in) :: o, a
    character(len=*), intent(in) :: name
    integer(c_long), intent(in) :: b, c
    procedure(f_pll), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_pll = f(o, sel(name), a, b, c)
  end function

  type(c_ptr) function send_d(o, name, a)
    type(c_ptr), intent(in) :: o
    character(len=*), intent(in) :: name
    real(c_double), intent(in) :: a
    procedure(f_d), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_d = f(o, sel(name), a)
  end function

  type(c_ptr) function send_dd(o, name, a, b)
    type(c_ptr), intent(in) :: o
    character(len=*), intent(in) :: name
    real(c_double), intent(in) :: a, b
    procedure(f_dd), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_dd = f(o, sel(name), a, b)
  end function

  type(c_ptr) function send_rect(o, name, x, y, w, h)
    type(c_ptr), intent(in) :: o
    character(len=*), intent(in) :: name
    real(c_double), intent(in) :: x, y, w, h
    procedure(f_rect), pointer :: f
    call c_f_procpointer(msgsend, f)
    send_rect = f(o, sel(name), x, y, w, h)
  end function

  type(c_ptr) function alloc(name)
    character(len=*), intent(in) :: name
    alloc = send(cls(name), 'alloc')
  end function

  ! A titled, closable, resizable NSWindow with a content area of w x h.
  type(c_ptr) function new_window(title, w, h) result(win)
    character(len=*), intent(in) :: title
    real(c_double), intent(in) :: w, h
    procedure(f_window), pointer :: f
    type(c_ptr) :: r
    call c_f_procpointer(msgsend, f)
    win = f(alloc('NSWindow'), sel('initWithContentRect:styleMask:backing:defer:'), 0d0, 0d0, w, h, &
            15_c_long, 2_c_long, 0_c_long)
    r = send_p(win, 'setTitle:', ns_string(title))
  end function

  ! An NSString from UTF-8 bytes.
  type(c_ptr) function ns_string(s)
    character(len=*), intent(in) :: s
    character(kind=c_char), allocatable, target :: z(:)
    integer :: i
    allocate(z(len(s) + 1))
    do i = 1, len(s)
      z(i) = s(i:i)
    end do
    z(len(s) + 1) = c_null_char
    ns_string = send_p(cls('NSString'), 'stringWithUTF8String:', c_loc(z))
  end function

  ! The UTF-8 bytes of an NSString.
  function from_ns(o) result(s)
    type(c_ptr), intent(in) :: o
    character(len=:), allocatable :: s
    character(kind=c_char), pointer :: p(:)
    integer :: n, i
    call c_f_pointer(send(o, 'UTF8String'), p, [huge(0)])
    n = 0
    do while (p(n + 1) /= c_null_char)
      n = n + 1
    end do
    allocate(character(len=n) :: s)
    do i = 1, n
      s(i:i) = p(i)
    end do
  end function

  ! Screenshots only: run the AppKit event loop for ms milliseconds.
  subroutine hold_events(ms)
    integer, intent(in) :: ms
    type(c_ptr) :: until, mode, event, r
    procedure(f_next), pointer :: f
    call c_f_procpointer(msgsend, f)
    until = send_d(cls('NSDate'), 'dateWithTimeIntervalSinceNow:', real(ms, c_double) / 1000)
    mode = ns_string('kCFRunLoopDefaultMode')
    do
      event = f(app, sel('nextEventMatchingMask:untilDate:inMode:dequeue:'), -1_c_long, until, mode, 1_c_long)
      if (.not. c_associated(event)) exit                    ! nil: the date has passed
      r = send_p(app, 'sendEvent:', event)
    end do
  end subroutine
end module objc
#endif
module bizdesk
  use iso_c_binding
  use iso_fortran_env, only: int64
  use strutil
  use json
  use netio
#if defined(BENCH_WINDOWS)
  use win32
#elif defined(BENCH_MACOS)
  use objc
#endif
  implicit none
  integer, parameter :: k_name = 1, k_email = 2, k_phone = 3, k_credit = 4, k_notes = 5
  character(len=*), parameter :: keys(5) = [character(len=12) :: 'name', 'email', 'phone', 'credit_limit', 'notes']
  type text
    character(len=:), allocatable :: s
  end type
  type form_values                                    ! the six editable values
    type(text) :: v(5)
    logical :: active = .false.
  end type
  type edits                                          ! the fields an edit sets (only those present)
    type(text) :: v(5)
    logical :: has(5) = .false., has_active = .false., active = .false.
  end type
#if defined(BENCH_WINDOWS)
  type(c_ptr) :: win, list, id_label, fields(5), active_box
#elif defined(BENCH_MACOS)
  type(c_ptr) :: win, table, controller, id_label, fields(4), notes_view, active_box
#endif
contains
  ! ---- raw HTTP/1.1 over a TCP socket ----

  ! One hand-written exchange on a new connection: the status and the body.
  subroutine raw_request(port, method, path, body, status, resp)
    integer, intent(in) :: port
    character(len=*), intent(in) :: method, path, body
    integer, intent(out) :: status
    character(len=:), allocatable, intent(out) :: resp
    character(len=2), parameter :: crlf = achar(13) // achar(10)
    integer(sk) :: s
    type(sbuf) :: req, data
    character(len=65536) :: chunk
    character(len=:), allocatable :: head
    integer :: n, head_end, cl, sp, clen
    logical :: ok
    s = net_connect(port)
    call sb_add(req, method // ' ' // path // ' HTTP/1.1' // crlf // 'Host: 127.0.0.1:' // itoa(port) // crlf)
    if (method == 'PUT') call sb_add(req, 'Content-Type: application/json' // crlf // 'Content-Length: ' // itoa(len(body)) // crlf)
    call sb_add(req, 'Connection: close' // crlf // crlf // body)
    ok = net_send(s, sb_str(req))
    do                                                ! until the server closes the connection
      n = net_recv(s, chunk)
      if (n <= 0) exit
      call sb_add(data, chunk(1:n))
    end do
    call net_close(s)
    head_end = index(data%d(1:data%n), crlf // crlf)
    if (head_end == 0) error stop 'no HTTP response head'
    head = lower(data%d(1:head_end - 1))
    sp = index(head, ' ')
    status = int(digits_value(head(sp + 1:sp + 3)))
    cl = index(head, 'content-length:')
    clen = data%n - head_end - 3
    if (cl > 0) then
      n = index(head(cl:), crlf)
      if (n == 0) n = len(head) - cl + 2
      clen = int(digits_value(trim(adjustl(head(cl + 15:cl + n - 2)))))
    end if
    resp = data%d(head_end + 4:head_end + 3 + clen)
  end subroutine

  ! ---- values, validation (shared with biz-web) ----

  ! The failing fields, comma-separated, in the order name, email, credit_limit.
  function validate(f) result(errs)
    type(form_values), intent(in) :: f
    character(len=:), allocatable :: errs
    character(len=:), allocatable :: email, credit
    integer :: atpos, i, nat
    logical :: ok
    errs = ''
    if (utf8_count(f%v(k_name)%s) < 1 .or. utf8_count(f%v(k_name)%s) > 100) call add('name')
    email = f%v(k_email)%s
    nat = 0
    atpos = 0
    do i = 1, len(email)
      if (email(i:i) == '@') then
        nat = nat + 1
        atpos = i
      end if
    end do
    ok = nat == 1 .and. atpos > 1
    if (ok) ok = utf8_count(email(atpos + 1:)) > 2 .and. index(email(atpos + 2:len(email) - 1), '.') > 0
    if (.not. ok) call add('email')
    credit = f%v(k_credit)%s
    ok = len(credit) >= 1 .and. len(credit) <= 7 .and. all_digits(credit)
    if (ok) ok = digits_value(credit) <= 1000000
    if (.not. ok) call add('credit_limit')
  contains
    subroutine add(name)
      character(len=*), intent(in) :: name
      if (len(errs) > 0) errs = errs // ','
      errs = errs // name
    end subroutine
  end function

  function body_for(id, f) result(s)
    integer, intent(in) :: id
    type(form_values), intent(in) :: f
    character(len=:), allocatable :: s
    s = '{"id":' // itoa(id) // ',"name":' // json_quote(f%v(k_name)%s) // ',"email":' // json_quote(f%v(k_email)%s) &
        // ',"phone":' // json_quote(f%v(k_phone)%s) // ',"credit_limit":' // itoa(digits_value(f%v(k_credit)%s)) &
        // ',"active":' // trim(merge('true ', 'false', f%active)) // ',"notes":' // json_quote(f%v(k_notes)%s) // '}'
  end function

  ! The six values of a parsed customer record (node c), as an edit that sets them all.
  function record_edits(c) result(e)
    integer, intent(in) :: c
    type(edits) :: e
    integer :: k
    do k = 1, 5
      if (k == k_credit) then
        e%v(k)%s = itoa(nodes(json_get(c, 'credit_limit'))%ival)
      else
        e%v(k)%s = nodes(json_get(c, trim(keys(k))))%sval
      end if
    end do
    e%has = .true.
    e%has_active = .true.
    e%active = nodes(json_get(c, 'active'))%kind == j_true
  end function

  ! The fields an edits-file object (node o) sets.
  function edits_of(o) result(e)
    integer, intent(in) :: o
    type(edits) :: e
    integer :: k, n
    do k = 1, 5
      n = json_get(o, trim(keys(k)))
      if (n /= 0) then
        e%has(k) = .true.
        e%v(k)%s = nodes(n)%sval
      end if
    end do
    n = json_get(o, 'active')
    if (n /= 0) then
      e%has_active = .true.
      e%active = nodes(n)%kind == j_true
    end if
  end function

  subroutine set_fields(e)
    type(edits), intent(in) :: e
    integer :: k
    do k = 1, 5
      if (e%has(k)) call set_field(k, e%v(k)%s)
    end do
    if (e%has_active) call set_active(e%active)
  end subroutine

  ! \ -> \\, LF -> \n, TAB -> \t.
  function escape_output(s) result(r)
    character(len=*), intent(in) :: s
    character(len=:), allocatable :: r
    type(sbuf) :: b
    integer :: i
    do i = 1, len(s)
      select case (s(i:i))
      case ('\'); call sb_add(b, '\\')
      case (achar(10)); call sb_add(b, '\n')
      case (achar(9)); call sb_add(b, '\t')
      case default; call sb_add(b, s(i:i))
      end select
    end do
    r = sb_str(b)
  end function

#if defined(BENCH_WINDOWS)
  ! ---- Win32 ----

  function crlf_to_lf(s) result(r)
    character(len=*), intent(in) :: s
    character(len=:), allocatable :: r
    type(sbuf) :: b
    integer :: i
    do i = 1, len(s)
      if (s(i:i) == achar(13) .and. i < len(s)) then
        if (s(i + 1:i + 1) == achar(10)) cycle
      end if
      call sb_add(b, s(i:i))
    end do
    r = sb_str(b)
  end function

  function lf_to_crlf(s) result(r)
    character(len=*), intent(in) :: s
    character(len=:), allocatable :: r
    type(sbuf) :: b
    integer :: i
    do i = 1, len(s)
      if (s(i:i) == achar(10)) call sb_add(b, achar(13))
      call sb_add(b, s(i:i))
    end do
    r = sb_str(b)
  end function

  subroutine make_ui(items, n)
    type(text), intent(in) :: items(:)
    integer, intent(in) :: n
    integer(c_int32_t), parameter :: es_multiline = 4, es_autovscroll = 64, es_autohscroll = 128, es_wantreturn = 4096
    integer(c_int32_t) :: edit_style
    integer(c_intptr_t) :: r
    type(c_ptr) :: h
    integer :: i
    character(len=12), parameter :: labels(6) = [character(len=12) :: 'Id', 'Name', 'Email', 'Phone', 'Credit limit', 'Notes']
    integer, parameter :: label_y(6) = [12, 44, 76, 108, 140, 204]
    win = main_window('BenchCustomers', 'Customers', 800, 600, 16)    ! COLOR_BTNFACE + 1
    list = child(win, 'LISTBOX', '', ior(ior(ws_vscroll, ws_border), int(z'0101', c_int32_t)), 8, 8, 300, 584)
    do i = 1, 6
      h = child(win, 'STATIC', trim(labels(i)), 0_c_int32_t, 320, label_y(i), 100, 22)
    end do
    ! fill with redraw off and the storage preallocated (as ui-list does)
    r = msg(list, int(z'000B'), 0_c_intptr_t, 0_c_intptr_t)
    r = msg(list, int(z'01A8'), int(n, c_intptr_t), int(64 * n, c_intptr_t))
    do i = 1, n
      r = msg_text(list, int(z'0180'), 0_c_intptr_t, items(i)%s)
    end do
    r = msg(list, int(z'000B'), 1_c_intptr_t, 0_c_intptr_t)
    edit_style = ior(ior(ws_border, ws_tabstop), es_autohscroll)
    id_label = child(win, 'STATIC', '', 0_c_int32_t, 430, 12, 350, 22)
    fields(k_name) = child(win, 'EDIT', '', edit_style, 430, 40, 350, 24)
    fields(k_email) = child(win, 'EDIT', '', edit_style, 430, 72, 350, 24)
    fields(k_phone) = child(win, 'EDIT', '', edit_style, 430, 104, 350, 24)
    fields(k_credit) = child(win, 'EDIT', '', edit_style, 430, 136, 350, 24)
    active_box = child(win, 'BUTTON', 'Active', ior(3_c_int32_t, ws_tabstop), 430, 168, 200, 24)   ! BS_AUTOCHECKBOX
    fields(k_notes) = child(win, 'EDIT', '', ior(ior(ior(edit_style, es_multiline), ior(es_autovscroll, es_wantreturn)), &
                            ws_vscroll), 430, 200, 350, 200)
    h = child(win, 'BUTTON', 'Save', ws_tabstop, 680, 412, 100, 28)
    call show_and_paint(win)
  end subroutine

  subroutine select_item(id)
    integer, intent(in) :: id
    integer(c_intptr_t) :: r
    r = msg(list, int(z'0186'), int(id - 1, c_intptr_t), 0_c_intptr_t)   ! LB_SETCURSEL, scrolls too
  end subroutine

  subroutine set_field(k, s)
    integer, intent(in) :: k
    character(len=*), intent(in) :: s
    if (k == k_notes) then
      call set_text(fields(k), lf_to_crlf(s))
    else
      call set_text(fields(k), s)
    end if
  end subroutine

  subroutine set_active(b)
    logical, intent(in) :: b
    integer(c_intptr_t) :: r
    r = msg(active_box, int(z'00F1'), merge(1_c_intptr_t, 0_c_intptr_t, b), 0_c_intptr_t)   ! BM_SETCHECK
  end subroutine

  function read_form() result(f)
    type(form_values) :: f
    integer :: k
    do k = 1, 4
      f%v(k)%s = window_text(fields(k))
    end do
    f%v(k_notes)%s = crlf_to_lf(window_text(fields(k_notes)))
    f%active = msg(active_box, int(z'00F0'), 0_c_intptr_t, 0_c_intptr_t) == 1   ! BM_GETCHECK
  end function

  subroutine relabel(id, name)
    integer, intent(in) :: id
    character(len=*), intent(in) :: name
    integer(c_intptr_t) :: r
    r = msg(list, int(z'0182'), int(id - 1, c_intptr_t), 0_c_intptr_t)                      ! LB_DELETESTRING
    r = msg_text(list, int(z'0181'), int(id - 1, c_intptr_t), itoa(id) // ' ' // name)       ! LB_INSERTSTRING
    call select_item(id)
  end subroutine

  subroutine set_id_label(s)
    character(len=*), intent(in) :: s
    call set_text(id_label, s)
  end subroutine

  function id_label_text() result(s)
    character(len=:), allocatable :: s
    s = window_text(id_label)
  end function

  function window_title() result(s)
    character(len=:), allocatable :: s
    s = window_text(win)
  end function

  integer function item_count()
    item_count = int(msg(list, int(z'018B'), 0_c_intptr_t, 0_c_intptr_t))
  end function

  function item_text_at(i) result(s)
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    s = list_item(list, i)
  end function

  subroutine settle()
    call pump()
  end subroutine

  subroutine hold_ui(ms)
    integer, intent(in) :: ms
    call hold_window(win, ms)
  end subroutine

  subroutine close_ui()
    integer(c_int) :: rc
    rc = destroy_window(win)
    call pump()
  end subroutine
#elif defined(BENCH_MACOS)
  ! ---- AppKit ----

  ! Place a view at x, top (measured from the top of the 800x600 content view) in the window.
  type(c_ptr) function add(view, x, top, w, h)
    type(c_ptr), intent(in) :: view
    real(c_double), intent(in) :: x, top, w, h
    type(c_ptr) :: r
    r = send_rect(view, 'setFrame:', x, 600 - top - h, w, h)
    r = send_p(send(win, 'contentView'), 'addSubview:', view)
    add = view
  end function

  type(c_ptr) function label(s)
    character(len=*), intent(in) :: s
    label = send_p(cls('NSTextField'), 'labelWithString:', ns_string(s))
  end function

  subroutine make_ui(items, n)
    type(text), intent(in) :: items(:)
    integer, intent(in) :: n
    type(c_ptr) :: array, column, scroll, notes_scroll, r
    integer :: i
    character(len=12), parameter :: labels(6) = [character(len=12) :: 'Id', 'Name', 'Email', 'Phone', 'Credit limit', 'Notes']
    real(c_double), parameter :: label_y(6) = [12d0, 44d0, 76d0, 108d0, 140d0, 204d0]
    call objc_init()
    win = new_window('Customers', 800d0, 600d0)
    ! the list: an NSTableView whose column is bound to an NSArrayController (as in ui-list)
    array = send_l(cls('NSMutableArray'), 'arrayWithCapacity:', int(n, c_long))
    do i = 1, n
      r = send_p(array, 'addObject:', ns_string(items(i)%s))
    end do
    controller = send_p(alloc('NSArrayController'), 'initWithContent:', array)
    table = send_rect(alloc('NSTableView'), 'initWithFrame:', 0d0, 0d0, 300d0, 584d0)
    column = send_p(alloc('NSTableColumn'), 'initWithIdentifier:', ns_string('item'))
    r = send_d(column, 'setWidth:', 280d0)
    r = send_p(table, 'addTableColumn:', column)
    r = send_p(table, 'setHeaderView:', c_null_ptr)
    r = send_pppp(column, 'bind:toObject:withKeyPath:options:', ns_string('value'), controller, &
                  ns_string('arrangedObjects.self'), c_null_ptr)
    scroll = send_rect(alloc('NSScrollView'), 'initWithFrame:', 0d0, 0d0, 300d0, 584d0)
    r = send_l(scroll, 'setHasVerticalScroller:', 1_c_long)
    r = send_p(scroll, 'setDocumentView:', table)
    r = add(scroll, 8d0, 8d0, 300d0, 584d0)
    do i = 1, 6
      r = add(label(trim(labels(i))), 320d0, label_y(i), 100d0, 22d0)
    end do
    ! the notes: a multi-line NSTextView in a scroll view
    notes_view = send_rect(alloc('NSTextView'), 'initWithFrame:', 0d0, 0d0, 350d0, 200d0)
    notes_scroll = send_rect(alloc('NSScrollView'), 'initWithFrame:', 0d0, 0d0, 350d0, 200d0)
    r = send_l(notes_scroll, 'setHasVerticalScroller:', 1_c_long)
    r = send_p(notes_scroll, 'setDocumentView:', notes_view)
    r = add(notes_scroll, 430d0, 200d0, 350d0, 200d0)
    r = add(send_ppp(cls('NSButton'), 'buttonWithTitle:target:action:', ns_string('Save'), c_null_ptr, c_null_ptr), &
            680d0, 412d0, 100d0, 28d0)
    id_label = add(label(''), 430d0, 12d0, 350d0, 22d0)
    do i = 1, 4
      fields(i) = add(send_p(cls('NSTextField'), 'textFieldWithString:', ns_string('')), 430d0, 40d0 + 32 * (i - 1), &
                      350d0, 24d0)
    end do
    active_box = add(send_ppp(cls('NSButton'), 'checkboxWithTitle:target:action:', ns_string('Active'), c_null_ptr, &
                              c_null_ptr), 430d0, 168d0, 200d0, 24d0)
    r = send_p(win, 'makeKeyAndOrderFront:', c_null_ptr)
    r = send(win, 'display')                          ! draws the window now
  end subroutine

  subroutine select_item(id)
    integer, intent(in) :: id
    type(c_ptr) :: r
    r = send_pl(table, 'selectRowIndexes:byExtendingSelection:', &
                send_l(cls('NSIndexSet'), 'indexSetWithIndex:', int(id - 1, c_long)), 0_c_long)
    r = send_l(table, 'scrollRowToVisible:', int(id - 1, c_long))
  end subroutine

  subroutine set_field(k, s)
    integer, intent(in) :: k
    character(len=*), intent(in) :: s
    type(c_ptr) :: r
    if (k == k_notes) then
      r = send_p(notes_view, 'setString:', ns_string(s))
    else
      r = send_p(fields(k), 'setStringValue:', ns_string(s))
    end if
  end subroutine

  subroutine set_active(b)
    logical, intent(in) :: b
    type(c_ptr) :: r
    r = send_l(active_box, 'setState:', merge(1_c_long, 0_c_long, b))
  end subroutine

  function read_form() result(f)
    type(form_values) :: f
    integer :: k
    do k = 1, 4
      f%v(k)%s = from_ns(send(fields(k), 'stringValue'))
    end do
    f%v(k_notes)%s = from_ns(send(notes_view, 'string'))
    f%active = send_n(active_box, 'state') == 1
  end function

  ! Replace the list row of id through the array controller (remove + insert at its index).
  subroutine relabel(id, name)
    integer, intent(in) :: id
    character(len=*), intent(in) :: name
    type(c_ptr) :: r
    r = send_l(controller, 'removeObjectAtArrangedObjectIndex:', int(id - 1, c_long))
    r = send_pl(controller, 'insertObject:atArrangedObjectIndex:', ns_string(itoa(id) // ' ' // name), int(id - 1, c_long))
    call select_item(id)
  end subroutine

  subroutine set_id_label(s)
    character(len=*), intent(in) :: s
    type(c_ptr) :: r
    r = send_p(id_label, 'setStringValue:', ns_string(s))
  end subroutine

  function id_label_text() result(s)
    character(len=:), allocatable :: s
    s = from_ns(send(id_label, 'stringValue'))
  end function

  function window_title() result(s)
    character(len=:), allocatable :: s
    s = from_ns(send(win, 'title'))
  end function

  integer function item_count()
    item_count = int(send_n(table, 'numberOfRows'))
  end function

  function item_text_at(i) result(s)
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    s = from_ns(send(send_ll(table, 'preparedCellAtColumn:row:', 0_c_long, int(i, c_long)), 'stringValue'))
  end function

  subroutine settle()
    type(c_ptr) :: r
    r = send(win, 'displayIfNeeded')
  end subroutine

  subroutine hold_ui(ms)
    integer, intent(in) :: ms
    call hold_events(ms)
  end subroutine

  subroutine close_ui()
    type(c_ptr) :: r
    r = send(win, 'close')
  end subroutine
#endif
end module bizdesk

program biz_desktop
  use bizdesk
  implicit none
  character(len=4096) :: arg
  character(len=:), allocatable :: bytes, body, a_errors
  type(text), allocatable :: items(:)
  type(edits) :: a_invalid, a_valid, b_valid, a_record
  type(form_values) :: f
  integer :: port, u, n, root, a_id, b_id, a_status, b_status, status, c, i, arr

#if !defined(BENCH_WINDOWS) && !defined(BENCH_MACOS)
  error stop 'biz-desktop: no list, edit or check-box controls on this OS (Xlib has no widgets)'
#endif
  call get_command_argument(1, arg)
  read (arg, *) port
  call get_command_argument(2, arg)
  ! the edits file (copied out of the JSON node table before the next parse)
  open (newunit=u, file=trim(arg), access='stream', form='unformatted', status='old', action='read')
  inquire (unit=u, size=n)
  allocate(character(len=n) :: bytes)
  read (u) bytes
  close (u)
  root = json_parse(bytes)
  if (root == 0) error stop 'invalid edits JSON'
  a_id = int(nodes(json_get(json_get(root, 'a'), 'id'))%ival)
  b_id = int(nodes(json_get(json_get(root, 'b'), 'id'))%ival)
  a_invalid = edits_of(json_get(json_get(root, 'a'), 'invalid'))
  a_valid = edits_of(json_get(json_get(root, 'a'), 'valid'))
  b_valid = edits_of(json_get(json_get(root, 'b'), 'valid'))
  ! load the customers
  call raw_request(port, 'GET', '/customers', '', status, body)
  if (status /= 200) error stop 'GET /customers failed'
  root = json_parse(body)
  if (root == 0) error stop 'invalid customers JSON'
  arr = json_get(root, 'customers')
  n = json_count(arr)
  allocate(items(n))
  c = nodes(arr)%first
  do i = 1, n
    items(i)%s = itoa(nodes(json_get(c, 'id'))%ival) // ' ' // nodes(json_get(c, 'name'))%sval
    if (i == a_id) a_record = record_edits(c)
    c = nodes(c)%next
  end do
  call make_ui(items, n)
  ! customer A
  call select_item(a_id)
  call set_id_label(itoa(a_id))
  call set_fields(a_record)
  call set_fields(a_invalid)
  a_errors = validate(read_form())
  call set_fields(a_valid)
  a_status = save(a_id)
  ! customer B: loaded again from the server
  call select_item(b_id)
  call raw_request(port, 'GET', '/customers/' // itoa(b_id), '', status, body)
  if (status /= 200) error stop 'GET /customers/<B> failed'
  root = json_parse(body)
  if (root == 0) error stop 'invalid record JSON'
  call set_id_label(itoa(nodes(json_get(root, 'id'))%ival))
  call set_fields(record_edits(root))
  call set_fields(b_valid)
  b_status = save(b_id)
  call settle()
  ! read everything back from the widgets
  f = read_form()
  call out('window=' // window_title())
  call out('customers=' // itoa(item_count()))
  call out('a.id=' // itoa(a_id))
  call out('a.errors=' // a_errors)
  call out('a.status=' // itoa(a_status))
  call out('b.id=' // itoa(b_id))
  call out('b.status=' // itoa(b_status))
  call out('list.a=' // item_text_at(a_id - 1))
  call out('list.b=' // item_text_at(b_id - 1))
  call out('form.id=' // id_label_text())
  call out('form.name=' // f%v(k_name)%s)
  call out('form.email=' // f%v(k_email)%s)
  call out('form.phone=' // f%v(k_phone)%s)
  call out('form.credit_limit=' // f%v(k_credit)%s)
  call out('form.active=' // trim(merge('true ', 'false', f%active)))
  call out('form.notes=' // f%v(k_notes)%s)
  flush (6)
  if (hold_ms() >= 0) call hold_ui(hold_ms())          ! screenshots only
  call close_ui()

contains
  subroutine out(line)
    character(len=*), intent(in) :: line
    write (*, '(a)') escape_output(line)
  end subroutine

  ! Read the form back, validate (a valid edit), PUT it over a raw socket, rename the list item.
  integer function save(id) result(status)
    integer, intent(in) :: id
    type(form_values) :: v
    character(len=:), allocatable :: resp
    v = read_form()
    if (len(validate(v)) > 0) error stop 'a valid edit failed validation'
    call raw_request(port, 'PUT', '/customers/' // itoa(id), body_for(id, v), status, resp)
    call relabel(id, v%v(k_name)%s)
  end function
end program biz_desktop
