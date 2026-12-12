! Task: biz-desktop - customer records desktop client: load customers from the records server,
! show them in a list and an edit form, validate and save two edits, read the widgets back.
!
! Third-party variant gui-gtk4: GTK 4 through gtk-fortran 4.9.1 (ISO_C_BINDING interface modules),
! the same window as the C GTK 4 row, on Windows, macOS and Linux. The flow (the main program), the
! JSON parser, the validation and the PUT body are the stdlib row's code; the widget operations
! (make_ui, select_item, set_field, read_form, relabel, ...) are GTK: a GtkWindow with a
! GtkListView over a GtkStringList ("<id> <name>" items; an item is renamed with
! gtk_string_list_splice), a GtkSingleSelection, and a GtkGrid form with a GtkLabel for the id,
! GtkEntry fields for name, email, phone and credit limit, a GtkCheckButton, a GtkTextView for the
! notes (GtkTextBuffer keeps "\n", no conversion) and a Save button. The save step is what the
! button would run, called directly. Painted = first after-paint of the window's GdkFrameClock.
!
! HTTP: neither Fortran nor GTK/GLib has an HTTP client (libsoup is a separate library), so, as
! the spec allows, both customers go over hand-written HTTP/1.1 ("Connection: close",
! Content-Length bodies) on a GIO TCP connection (GSocketClient, proxies off), one per request, as
! in the C GTK 4 row. JSON is parsed by a hand-written parser and written by hand; text stays
! UTF-8 bytes. With BENCH_HOLD_MS set (screenshots only) the window stays up after the output with
! the main loop running.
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
module paint_state
  use iso_c_binding
  implicit none
  logical :: painted = .false., hold_over = .false.
  interface
    integer(c_size_t) function c_strlen(s) bind(c, name='strlen')
      import :: c_size_t, c_ptr
      type(c_ptr), value :: s
    end function
  end interface
contains
  subroutine on_after_paint(clock, data) bind(c)
    type(c_ptr), value :: clock, data
    painted = .true.
  end subroutine

  subroutine on_realize(win, data) bind(c)
    use gtk, only: gtk_widget_get_frame_clock, g_signal_connect
    type(c_ptr), value :: win, data
    call g_signal_connect(gtk_widget_get_frame_clock(win), "after-paint"//c_null_char, c_funloc(on_after_paint))
  end subroutine

  subroutine setup_row(factory, item, data) bind(c)
    use gtk, only: gtk_label_new, gtk_label_set_xalign, gtk_list_item_set_child
    type(c_ptr), value :: factory, item, data
    type(c_ptr) :: label
    label = gtk_label_new(c_null_char)
    call gtk_label_set_xalign(label, 0.0_c_float)
    call gtk_list_item_set_child(item, label)
  end subroutine

  subroutine bind_row(factory, item, data) bind(c)
    use gtk, only: gtk_list_item_get_item, gtk_list_item_get_child, gtk_label_set_text, gtk_string_object_get_string
    type(c_ptr), value :: factory, item, data
    character(kind=c_char), pointer :: s(:)
    type(c_ptr) :: p
    p = gtk_string_object_get_string(gtk_list_item_get_item(item))
    call c_f_pointer(p, s, [c_strlen(p) + 1])
    call gtk_label_set_text(gtk_list_item_get_child(item), s)
  end subroutine

  integer(c_int) function end_hold(data) bind(c)
    type(c_ptr), value :: data
    hold_over = .true.
    end_hold = 0                                   ! G_SOURCE_REMOVE
  end function
end module paint_state

module bizdesk
  use iso_c_binding
  use iso_fortran_env, only: int64
  use strutil
  use json
  use paint_state
  use gtk_sup, only: c_f_string_copy_alloc, gtktextiter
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
  type(c_ptr) :: win, list, strings, selection, id_label, fields(4), notes_view, active_box
contains
  ! ---- raw HTTP/1.1 over a GIO TCP connection ----

  ! One hand-written exchange on a new connection (GSocketClient, proxies off): the status and
  ! the body. Reads until the server closes the connection.
  subroutine raw_request(port, method, path, body, status, resp)
    use g, only: g_socket_client_new, g_socket_client_set_enable_proxy, g_socket_client_connect_to_host, &
                 g_io_stream_get_output_stream, g_io_stream_get_input_stream, g_output_stream_write_all, &
                 g_input_stream_read, g_io_stream_close, g_object_unref
    integer, intent(in) :: port
    character(len=*), intent(in) :: method, path, body
    integer, intent(out) :: status
    character(len=:), allocatable, intent(out) :: resp
    character(len=2), parameter :: crlf = achar(13) // achar(10)
    type(sbuf) :: req, data
    character(kind=c_char), allocatable, target :: out(:)
    character(kind=c_char), target :: chunk(65536)
    character(len=:), allocatable :: head, s
    type(c_ptr) :: client, conn
    integer(c_size_t) :: got
    integer :: n, head_end, cl, sp, clen, i
    integer(c_int) :: ok
    client = g_socket_client_new()
    call g_socket_client_set_enable_proxy(client, 0_c_int)
    conn = g_socket_client_connect_to_host(client, "127.0.0.1"//c_null_char, int(port - merge(65536, 0, port > 32767), c_int16_t), &
                                           c_null_ptr, c_null_ptr)
    if (.not. c_associated(conn)) error stop 'cannot connect to the records server'
    call sb_add(req, method // ' ' // path // ' HTTP/1.1' // crlf // 'Host: 127.0.0.1:' // itoa(port) // crlf)
    if (method == 'PUT') call sb_add(req, 'Content-Type: application/json' // crlf // 'Content-Length: ' // itoa(len(body)) // crlf)
    call sb_add(req, 'Connection: close' // crlf // crlf // body)
    s = sb_str(req)
    allocate(out(len(s)))
    do i = 1, len(s)
      out(i) = s(i:i)
    end do
    ok = g_output_stream_write_all(g_io_stream_get_output_stream(conn), c_loc(out), int(len(s), c_size_t), c_null_ptr, &
                                   c_null_ptr, c_null_ptr)
    if (ok == 0) error stop 'send failed'
    do                                                ! until the server closes the connection
      got = g_input_stream_read(g_io_stream_get_input_stream(conn), c_loc(chunk), int(size(chunk), c_size_t), c_null_ptr, &
                                c_null_ptr)
      if (got <= 0) exit
      n = int(got)
      block
        character(len=n) :: piece
        do i = 1, n
          piece(i:i) = chunk(i)
        end do
        call sb_add(data, piece)
      end block
    end do
    ok = g_io_stream_close(conn, c_null_ptr, c_null_ptr)
    call g_object_unref(conn)
    call g_object_unref(client)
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

  ! ---- GTK 4 ----

  subroutine pump()
    use g, only: g_main_context_pending, g_main_context_iteration
    integer(c_int) :: more
    do while (g_main_context_pending(c_null_ptr) /= 0)
      more = g_main_context_iteration(c_null_ptr, 0_c_int)
    end do
  end subroutine

  ! A caption label in column 0 and the widget in column 1 of the form grid.
  subroutine add_row(grid, row, caption, w)
    use gtk, only: gtk_label_new, gtk_label_set_xalign, gtk_grid_attach, gtk_widget_set_hexpand, TRUE
    type(c_ptr), intent(in) :: grid, w
    integer, intent(in) :: row
    character(len=*), intent(in) :: caption
    type(c_ptr) :: l
    l = gtk_label_new(caption // c_null_char)
    call gtk_label_set_xalign(l, 0.0_c_float)
    call gtk_grid_attach(grid, l, 0_c_int, int(row, c_int), 1_c_int, 1_c_int)
    call gtk_widget_set_hexpand(w, TRUE)
    call gtk_grid_attach(grid, w, 1_c_int, int(row, c_int), 1_c_int, 1_c_int)
  end subroutine

  ! Creates the window with the list and the form, shows it and waits for the first paint.
  subroutine make_ui(items, n)
    use gtk, only: gtk_init, gtk_string_list_new, gtk_single_selection_new, gtk_signal_list_item_factory_new, &
                   gtk_list_view_new, gtk_scrolled_window_new, gtk_scrolled_window_set_child, gtk_widget_set_size_request, &
                   gtk_grid_new, gtk_grid_set_row_spacing, gtk_grid_set_column_spacing, gtk_widget_set_margin_start, &
                   gtk_widget_set_margin_end, gtk_widget_set_margin_top, gtk_widget_set_margin_bottom, gtk_label_new, &
                   gtk_label_set_xalign, gtk_entry_new, gtk_check_button_new_with_label, gtk_text_view_new, &
                   gtk_widget_set_vexpand, gtk_button_new_with_label, gtk_widget_set_halign, gtk_grid_attach, gtk_box_new, &
                   gtk_box_append, gtk_widget_set_hexpand, gtk_window_new, gtk_window_set_title, gtk_window_set_default_size, &
                   gtk_window_set_child, gtk_window_present, g_signal_connect, GTK_ALIGN_END, GTK_ORIENTATION_HORIZONTAL, TRUE
    use g, only: g_main_context_iteration
    type(text), intent(in) :: items(:)
    integer, intent(in) :: n
    character(kind=c_char), allocatable, target, save :: buf(:)
    type(c_ptr), allocatable :: ptrs(:)
    type(c_ptr) :: factory, list_scroll, grid, notes_scroll, save_button, box
    integer :: i, j, pos, total
    integer(c_int) :: more
    total = 0
    do i = 1, n
      total = total + len(items(i)%s) + 1
    end do
    allocate(buf(max(total, 1)), ptrs(n + 1))
    pos = 1
    do i = 1, n                                       ! NUL-terminated copies for gtk_string_list_new
      ptrs(i) = c_loc(buf(pos))
      do j = 1, len(items(i)%s)
        buf(pos) = items(i)%s(j:j)
        pos = pos + 1
      end do
      buf(pos) = c_null_char
      pos = pos + 1
    end do
    ptrs(n + 1) = c_null_ptr

    call gtk_init()
    strings = gtk_string_list_new(ptrs)
    selection = gtk_single_selection_new(strings)
    factory = gtk_signal_list_item_factory_new()
    call g_signal_connect(factory, "setup"//c_null_char, c_funloc(setup_row))
    call g_signal_connect(factory, "bind"//c_null_char, c_funloc(bind_row))
    list = gtk_list_view_new(selection, factory)
    list_scroll = gtk_scrolled_window_new()
    call gtk_scrolled_window_set_child(list_scroll, list)
    call gtk_widget_set_size_request(list_scroll, 320_c_int, -1_c_int)

    grid = gtk_grid_new()
    call gtk_grid_set_row_spacing(grid, 6_c_int)
    call gtk_grid_set_column_spacing(grid, 8_c_int)
    call gtk_widget_set_margin_start(grid, 8_c_int)
    call gtk_widget_set_margin_end(grid, 8_c_int)
    call gtk_widget_set_margin_top(grid, 8_c_int)
    call gtk_widget_set_margin_bottom(grid, 8_c_int)
    id_label = gtk_label_new(c_null_char)
    call gtk_label_set_xalign(id_label, 0.0_c_float)
    call add_row(grid, 0, 'Id', id_label)
    fields(k_name) = gtk_entry_new()
    call add_row(grid, 1, 'Name', fields(k_name))
    fields(k_email) = gtk_entry_new()
    call add_row(grid, 2, 'Email', fields(k_email))
    fields(k_phone) = gtk_entry_new()
    call add_row(grid, 3, 'Phone', fields(k_phone))
    fields(k_credit) = gtk_entry_new()
    call add_row(grid, 4, 'Credit limit', fields(k_credit))
    active_box = gtk_check_button_new_with_label("Active"//c_null_char)
    call add_row(grid, 5, '', active_box)
    notes_view = gtk_text_view_new()
    notes_scroll = gtk_scrolled_window_new()
    call gtk_scrolled_window_set_child(notes_scroll, notes_view)
    call gtk_widget_set_vexpand(notes_scroll, TRUE)
    call add_row(grid, 6, 'Notes', notes_scroll)
    save_button = gtk_button_new_with_label("Save"//c_null_char)
    call gtk_widget_set_halign(save_button, GTK_ALIGN_END)
    call gtk_grid_attach(grid, save_button, 1_c_int, 7_c_int, 1_c_int, 1_c_int)

    box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0_c_int)
    call gtk_box_append(box, list_scroll)
    call gtk_widget_set_hexpand(grid, TRUE)
    call gtk_box_append(box, grid)
    win = gtk_window_new()
    call gtk_window_set_title(win, "Customers"//c_null_char)
    call gtk_window_set_default_size(win, 800_c_int, 600_c_int)
    call gtk_window_set_child(win, box)
    call g_signal_connect(win, "realize"//c_null_char, c_funloc(on_realize))
    call gtk_window_present(win)
    do while (.not. painted)
      more = g_main_context_iteration(c_null_ptr, 1_c_int)
    end do
  end subroutine

  ! Selects item id-1 and scrolls it into view.
  subroutine select_item(id)
    use gtk, only: gtk_list_view_scroll_to, GTK_LIST_SCROLL_SELECT
    integer, intent(in) :: id
    call gtk_list_view_scroll_to(list, int(id - 1, c_int), GTK_LIST_SCROLL_SELECT, c_null_ptr)
  end subroutine

  subroutine set_field(k, s)
    use gtk, only: gtk_editable_set_text, gtk_text_view_get_buffer, gtk_text_buffer_set_text
    integer, intent(in) :: k
    character(len=*), intent(in) :: s
    if (k == k_notes) then
      call gtk_text_buffer_set_text(gtk_text_view_get_buffer(notes_view), s // c_null_char, -1_c_int)
    else
      call gtk_editable_set_text(fields(k), s // c_null_char)
    end if
  end subroutine

  subroutine set_active(b)
    use gtk, only: gtk_check_button_set_active
    logical, intent(in) :: b
    call gtk_check_button_set_active(active_box, merge(1_c_int, 0_c_int, b))
  end subroutine

  ! Reads the six values back from the widgets.
  function read_form() result(f)
    use gtk, only: gtk_editable_get_text, gtk_text_view_get_buffer, gtk_text_buffer_get_bounds, gtk_text_buffer_get_text, &
                   gtk_check_button_get_active, FALSE
    use g, only: g_free
    type(form_values) :: f
    type(gtktextiter), target :: first, last
    type(c_ptr) :: tb, notes
    integer :: k
    do k = 1, 4
      call c_f_string_copy_alloc(gtk_editable_get_text(fields(k)), f%v(k)%s)
    end do
    tb = gtk_text_view_get_buffer(notes_view)
    call gtk_text_buffer_get_bounds(tb, c_loc(first), c_loc(last))
    notes = gtk_text_buffer_get_text(tb, c_loc(first), c_loc(last), FALSE)
    call c_f_string_copy_alloc(notes, f%v(k_notes)%s)
    call g_free(notes)
    f%active = gtk_check_button_get_active(active_box) /= 0
  end function

  ! Replaces item id-1 of the list's model with "<id> <name>" and keeps it selected.
  subroutine relabel(id, name)
    use gtk, only: gtk_string_list_splice, gtk_single_selection_set_selected
    integer, intent(in) :: id
    character(len=*), intent(in) :: name
    character(kind=c_char), allocatable, target :: item(:)
    character(len=:), allocatable :: s
    integer :: i
    s = itoa(id) // ' ' // name
    allocate(item(len(s) + 1))
    do i = 1, len(s)
      item(i) = s(i:i)
    end do
    item(len(s) + 1) = c_null_char
    call gtk_string_list_splice(strings, int(id - 1, c_int), 1_c_int, [c_loc(item), c_null_ptr])
    call gtk_single_selection_set_selected(selection, int(id - 1, c_int))
  end subroutine

  subroutine set_id_label(s)
    use gtk, only: gtk_label_set_text
    character(len=*), intent(in) :: s
    call gtk_label_set_text(id_label, s // c_null_char)
  end subroutine

  function id_label_text() result(s)
    use gtk, only: gtk_label_get_text
    character(len=:), allocatable :: s
    call c_f_string_copy_alloc(gtk_label_get_text(id_label), s)
  end function

  function window_title() result(s)
    use gtk, only: gtk_window_get_title
    character(len=:), allocatable :: s
    call c_f_string_copy_alloc(gtk_window_get_title(win), s)
  end function

  integer function item_count()
    use gtk, only: gtk_list_view_get_model
    use g, only: g_list_model_get_n_items
    item_count = int(g_list_model_get_n_items(gtk_list_view_get_model(list)))
  end function

  ! The text of list item i (0-based), from the list view's model.
  function item_text_at(i) result(s)
    use gtk, only: gtk_list_view_get_model, gtk_string_object_get_string
    use g, only: g_list_model_get_item, g_object_unref
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    type(c_ptr) :: o
    o = g_list_model_get_item(gtk_list_view_get_model(list), int(i, c_int))
    call c_f_string_copy_alloc(gtk_string_object_get_string(o), s)
    call g_object_unref(o)
  end function

  subroutine settle()
    call pump()
  end subroutine

  ! Screenshots only: keep the window up for ms milliseconds with the main loop running.
  subroutine hold_ui(ms)
    use g, only: g_timeout_add, g_main_context_iteration
    integer, intent(in) :: ms
    integer(c_int) :: id, more
    if (ms <= 0) return
    id = g_timeout_add(int(ms, c_int), c_funloc(end_hold), c_null_ptr)
    do while (.not. hold_over)
      more = g_main_context_iteration(c_null_ptr, 1_c_int)
    end do
  end subroutine

  subroutine close_ui()
    use gtk, only: gtk_window_destroy
    call gtk_window_destroy(win)
    call pump()
  end subroutine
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
