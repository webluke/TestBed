! Task: ui-list - fill the platform's standard list control with every line of a file, select
! and show the middle item, wait for the paint, read the control back and exit.
!
! Approach (tier 3: the OS GUI API through Fortran's C interoperability, ISO_C_BINDING /
! bind(C), as in ui-window.f90):
!   * Windows: a top-level window (window procedure = DefWindowProcW) containing the standard
!     LISTBOX. Items are added the usual Win32 bulk way: WM_SETREDRAW off, LB_INITSTORAGE to
!     preallocate, LB_ADDSTRING per line, WM_SETREDRAW on. LB_SETCURSEL selects item N/2 and
!     scrolls it into view; ShowWindow + UpdateWindow + pumping the paints; LB_GETCOUNT /
!     LB_GETCURSEL / LB_GETTEXT read it back.
!   * macOS: AppKit through the Objective-C runtime. An NSTableView in an NSScrollView whose rows
!     come from Cocoa bindings (the column's value bound to an NSArrayController over an NSArray
!     of NSStrings), AppKit's standard no-code data source, so no Objective-C class or callback is
!     needed. selectRowIndexes: + scrollRowToVisible:, display, then numberOfRows / selectedRow /
!     preparedCellAtColumn:row: read it back.
! Not supported on Linux: Xlib (the tier-3 option there) has no list control, and a hand-drawn
! list would be the custom widget the task rules out. The file is read with one stream read and
! split at LF. With BENCH_HOLD_MS set (screenshots only) the window stays up after the output with
! the event loop running.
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
program ui_list
  use iso_c_binding
  use strutil
#if defined(BENCH_WINDOWS)
  use win32
#elif defined(BENCH_MACOS)
  use objc
#endif
  implicit none
  character(len=:), allocatable :: data
  integer, allocatable :: starts(:), ends(:)
  integer :: n
  character(len=4096) :: arg

  call get_command_argument(1, arg)
  call read_lines(trim(arg))
  call show()

contains
  ! The file's lines (a CR before LF is dropped) as [starts, ends] ranges of data.
  subroutine read_lines(path)
    character(len=*), intent(in) :: path
    integer :: u, size_, i, start
    open (newunit=u, file=path, access='stream', form='unformatted', status='old', action='read')
    inquire (unit=u, size=size_)
    allocate(character(len=size_) :: data)
    read (u) data
    close (u)
    allocate(starts(size_ / 8 + 16), ends(size_ / 8 + 16))
    n = 0
    start = 1
    do i = 1, size_
      if (data(i:i) == achar(10)) then
        call add(start, i - 1)
        start = i + 1
      end if
    end do
    if (start <= size_) call add(start, size_)
  end subroutine

  subroutine add(a, b)
    integer, intent(in) :: a, b
    integer, allocatable :: t(:)
    integer :: e
    e = b
    if (e >= a) then
      if (data(e:e) == achar(13)) e = e - 1
    end if
    if (n == size(starts)) then
      allocate(t(2 * n)); t(1:n) = starts(1:n); call move_alloc(t, starts)
      allocate(t(2 * n)); t(1:n) = ends(1:n); call move_alloc(t, ends)
    end if
    n = n + 1
    starts(n) = a
    ends(n) = e
  end subroutine

  subroutine report(count, first, last, selected)
    integer, intent(in) :: count
    character(len=*), intent(in) :: first, last, selected
    write (*, '(a)') 'items=' // itoa(count)
    write (*, '(a)') 'first=' // first
    write (*, '(a)') 'last=' // last
    write (*, '(a)') 'selected=' // selected
    flush (6)
  end subroutine

#if defined(BENCH_WINDOWS)
  subroutine show()
    type(c_ptr) :: win, box
    integer(c_intptr_t) :: r
    integer :: i, count
    integer(c_int) :: rc
    win = main_window('BenchList', 'Bench List', 480, 640, 6)          ! COLOR_WINDOW + 1
    box = child(win, 'LISTBOX', '', ior(ior(ws_vscroll, ws_border), int(z'0101', c_int32_t)), 0, 0, 480, 640)
    ! LBS_NOTIFY | LBS_NOINTEGRALHEIGHT; bulk insert with redraw off and the storage preallocated
    r = msg(box, int(z'000B'), 0_c_intptr_t, 0_c_intptr_t)                  ! WM_SETREDRAW off
    r = msg(box, int(z'01A8'), int(n, c_intptr_t), int(2 * len(data), c_intptr_t))   ! LB_INITSTORAGE
    do i = 1, n
      r = msg_text(box, int(z'0180'), 0_c_intptr_t, data(starts(i):ends(i)))   ! LB_ADDSTRING
    end do
    r = msg(box, int(z'000B'), 1_c_intptr_t, 0_c_intptr_t)                  ! WM_SETREDRAW on
    r = msg(box, int(z'0186'), int(n / 2, c_intptr_t), 0_c_intptr_t)        ! LB_SETCURSEL (scrolls too)
    call show_and_paint(win)
    count = int(msg(box, int(z'018B'), 0_c_intptr_t, 0_c_intptr_t))        ! LB_GETCOUNT
    r = msg(box, int(z'0188'), 0_c_intptr_t, 0_c_intptr_t)                  ! LB_GETCURSEL
    call report(count, list_item(box, 0), list_item(box, count - 1), list_item(box, int(r)))
    if (hold_ms() >= 0) call hold_window(win, hold_ms())               ! screenshots only
    rc = destroy_window(win)
    call pump()
  end subroutine
#elif defined(BENCH_MACOS)
  subroutine show()
    type(c_ptr) :: win, array, controller, table, column, scroll, r
    integer(c_long) :: count, selected, mid
    integer :: i
    call objc_init()
    win = new_window('Bench List', 480d0, 640d0)
    ! the rows: an NSArrayController over an NSArray of NSStrings, bound to the table column
    array = send_l(cls('NSMutableArray'), 'arrayWithCapacity:', int(n, c_long))
    do i = 1, n
      r = send_p(array, 'addObject:', ns_string(data(starts(i):ends(i))))
    end do
    controller = send_p(alloc('NSArrayController'), 'initWithContent:', array)
    table = send_rect(alloc('NSTableView'), 'initWithFrame:', 0d0, 0d0, 480d0, 640d0)
    column = send_p(alloc('NSTableColumn'), 'initWithIdentifier:', ns_string('item'))
    r = send_d(column, 'setWidth:', 460d0)
    r = send_p(table, 'addTableColumn:', column)
    r = send_pppp(column, 'bind:toObject:withKeyPath:options:', ns_string('value'), controller, &
                  ns_string('arrangedObjects.self'), c_null_ptr)
    scroll = send_rect(alloc('NSScrollView'), 'initWithFrame:', 0d0, 0d0, 480d0, 640d0)
    r = send_l(scroll, 'setHasVerticalScroller:', 1_c_long)
    r = send_p(scroll, 'setDocumentView:', table)
    r = send_p(win, 'setContentView:', scroll)
    mid = n / 2
    r = send_pl(table, 'selectRowIndexes:byExtendingSelection:', send_l(cls('NSIndexSet'), 'indexSetWithIndex:', mid), &
                0_c_long)
    r = send_l(table, 'scrollRowToVisible:', mid)
    r = send_p(win, 'makeKeyAndOrderFront:', c_null_ptr)
    r = send(win, 'display')
    count = send_n(table, 'numberOfRows')
    selected = send_n(table, 'selectedRow')
    call report(int(count), row(table, 0_c_long), row(table, count - 1), row(table, selected))
    if (hold_ms() >= 0) call hold_events(hold_ms())                    ! screenshots only
    r = send(win, 'close')
  end subroutine

  ! The text of a table row, as the table shows it.
  function row(table, i) result(s)
    type(c_ptr), intent(in) :: table
    integer(c_long), intent(in) :: i
    character(len=:), allocatable :: s
    s = from_ns(send(send_ll(table, 'preparedCellAtColumn:row:', 0_c_long, i), 'stringValue'))
  end function
#else
  subroutine show()
    error stop 'ui-list: no standard list control on this OS (Xlib has no widgets)'
  end subroutine
#endif
end program ui_list
