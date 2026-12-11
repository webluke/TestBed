! Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop of a PPM, shown in a window;
! the centre pixel is read back from the toolkit's image object.
!
! Pixel maths in plain Fortran integer arrays: one 256-entry table does brightness + contrast,
! then the blur as two separable passes (horizontal sums up to 4080 kept exact in an int32
! buffer, then the vertical pass rounds once: (sum + 128) / 256), clamping at the edges, over
! the whole image; then the crop.
!
! Display (tier 3: the OS GUI API through Fortran's C interoperability, ISO_C_BINDING / bind(C),
! as in ui-window.f90):
!   * Windows: a 32-bit top-down DIB section (gdi32 CreateDIBSection) holds the crop; a STATIC
!     control with SS_BITMAP shows it (STM_SETIMAGE) in a window whose procedure is
!     DefWindowProcW. The centre pixel is read from the DIB section's bits.
!   * Linux: Xlib (-lX11). The crop is an XImage (XCreateImage in the default visual's format;
!     pixels set with XPutPixel through the visual's colour masks), drawn with XPutImage on
!     Expose; the centre pixel is read with XGetPixel.
!   * macOS: AppKit through the Objective-C runtime: an NSBitmapImageRep (24-bit RGB, AppKit owns
!     the pixel memory) in an NSImage shown by an NSImageView; the centre is read with
!     getPixel:atX:y:.
! With BENCH_HOLD_MS set (screenshots only) the window stays up after the output with the event
! loop running.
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
#else
! ---- Xlib through bind(C) (linked with -lX11). Xlib has no widgets: a label or button is a child
! window that carries its text as WM_NAME and draws it on Expose ----
module xlib
  use iso_c_binding
  use iso_fortran_env, only: int64
  use strutil
  implicit none
  integer(c_long), parameter :: exposure_mask = 32768
  integer, parameter :: expose = 12
  interface
    type(c_ptr) function x_open_display(name) bind(C, name='XOpenDisplay')
      import
      type(c_ptr), value :: name
    end function
    integer(c_int) function x_default_screen(dpy) bind(C, name='XDefaultScreen')
      import
      type(c_ptr), value :: dpy
    end function
    integer(c_long) function x_root_window(dpy, scr) bind(C, name='XRootWindow')
      import
      type(c_ptr), value :: dpy
      integer(c_int), value :: scr
    end function
    integer(c_long) function x_black_pixel(dpy, scr) bind(C, name='XBlackPixel')
      import
      type(c_ptr), value :: dpy
      integer(c_int), value :: scr
    end function
    integer(c_long) function x_white_pixel(dpy, scr) bind(C, name='XWhitePixel')
      import
      type(c_ptr), value :: dpy
      integer(c_int), value :: scr
    end function
    type(c_ptr) function x_default_gc(dpy, scr) bind(C, name='XDefaultGC')
      import
      type(c_ptr), value :: dpy
      integer(c_int), value :: scr
    end function
    type(c_ptr) function x_default_visual(dpy, scr) bind(C, name='XDefaultVisual')
      import
      type(c_ptr), value :: dpy
      integer(c_int), value :: scr
    end function
    integer(c_int) function x_default_depth(dpy, scr) bind(C, name='XDefaultDepth')
      import
      type(c_ptr), value :: dpy
      integer(c_int), value :: scr
    end function
    integer(c_long) function x_create_simple_window(dpy, parent, x, y, w, h, border, border_px, bg) &
        bind(C, name='XCreateSimpleWindow')
      import
      type(c_ptr), value :: dpy
      integer(c_long), value :: parent, border_px, bg
      integer(c_int), value :: x, y, w, h, border
    end function
    integer(c_int) function x_store_name(dpy, w, name) bind(C, name='XStoreName')
      import
      type(c_ptr), value :: dpy
      integer(c_long), value :: w
      character(kind=c_char), intent(in) :: name(*)
    end function
    integer(c_int) function x_fetch_name(dpy, w, name) bind(C, name='XFetchName')
      import
      type(c_ptr), value :: dpy
      integer(c_long), value :: w
      type(c_ptr) :: name
    end function
    integer(c_int) function x_free(p) bind(C, name='XFree')
      import
      type(c_ptr), value :: p
    end function
    integer(c_int) function x_select_input(dpy, w, mask) bind(C, name='XSelectInput')
      import
      type(c_ptr), value :: dpy
      integer(c_long), value :: w, mask
    end function
    integer(c_int) function x_map_window(dpy, w) bind(C, name='XMapWindow')
      import
      type(c_ptr), value :: dpy
      integer(c_long), value :: w
    end function
    integer(c_int) function x_map_subwindows(dpy, w) bind(C, name='XMapSubwindows')
      import
      type(c_ptr), value :: dpy
      integer(c_long), value :: w
    end function
    integer(c_int) function x_destroy_window(dpy, w) bind(C, name='XDestroyWindow')
      import
      type(c_ptr), value :: dpy
      integer(c_long), value :: w
    end function
    integer(c_int) function x_next_event(dpy, ev) bind(C, name='XNextEvent')
      import
      type(c_ptr), value :: dpy
      integer(c_int8_t) :: ev(192)
    end function
    integer(c_int) function x_pending(dpy) bind(C, name='XPending')
      import
      type(c_ptr), value :: dpy
    end function
    integer(c_int) function x_sync(dpy, discard) bind(C, name='XSync')
      import
      type(c_ptr), value :: dpy
      integer(c_int), value :: discard
    end function
    integer(c_int) function x_flush(dpy) bind(C, name='XFlush')
      import
      type(c_ptr), value :: dpy
    end function
    integer(c_int) function x_connection_number(dpy) bind(C, name='XConnectionNumber')
      import
      type(c_ptr), value :: dpy
    end function
    integer(c_int) function x_close_display(dpy) bind(C, name='XCloseDisplay')
      import
      type(c_ptr), value :: dpy
    end function
    integer(c_int) function x_draw_string(dpy, d, gc, x, y, s, n) bind(C, name='XDrawString')
      import
      type(c_ptr), value :: dpy, gc
      integer(c_long), value :: d
      integer(c_int), value :: x, y, n
      character(kind=c_char), intent(in) :: s(*)
    end function
    type(c_ptr) function x_create_image(dpy, visual, depth, format, offset, data, w, h, pad, bpl) &
        bind(C, name='XCreateImage')
      import
      type(c_ptr), value :: dpy, visual, data
      integer(c_int), value :: depth, format, offset, w, h, pad, bpl
    end function
    integer(c_int) function x_put_pixel(img, x, y, px) bind(C, name='XPutPixel')
      import
      type(c_ptr), value :: img
      integer(c_int), value :: x, y
      integer(c_long), value :: px
    end function
    integer(c_long) function x_get_pixel(img, x, y) bind(C, name='XGetPixel')
      import
      type(c_ptr), value :: img
      integer(c_int), value :: x, y
    end function
    integer(c_int) function x_put_image(dpy, d, gc, img, sx, sy, dx, dy, w, h) bind(C, name='XPutImage')
      import
      type(c_ptr), value :: dpy, gc, img
      integer(c_long), value :: d
      integer(c_int), value :: sx, sy, dx, dy, w, h
    end function
    type(c_ptr) function malloc(n) bind(C, name='malloc')
      import
      integer(c_size_t), value :: n
    end function
    integer(c_int) function poll1(fds, n, timeout) bind(C, name='poll')
      import
      integer(c_int32_t) :: fds(2)
      integer(c_long), value :: n
      integer(c_int), value :: timeout
    end function
  end interface
  type(c_ptr) :: dpy, gc
  integer(c_int) :: screen
  integer(c_long) :: root, black, white
contains
  subroutine x_init()
    dpy = x_open_display(c_null_ptr)
    if (.not. c_associated(dpy)) error stop 'cannot open the X display'
    screen = x_default_screen(dpy)
    root = x_root_window(dpy, screen)
    black = x_black_pixel(dpy, screen)
    white = x_white_pixel(dpy, screen)
    gc = x_default_gc(dpy, screen)
  end subroutine

  subroutine set_name(w, s)
    integer(c_long), intent(in) :: w
    character(len=*), intent(in) :: s
    integer(c_int) :: rc
    rc = x_store_name(dpy, w, s // c_null_char)
  end subroutine

  ! The WM_NAME of a window, read back from the X server.
  function fetch_name(w) result(s)
    integer(c_long), intent(in) :: w
    character(len=:), allocatable :: s
    type(c_ptr) :: p
    character(kind=c_char), pointer :: c(:)
    integer :: n, i
    integer(c_int) :: rc
    rc = x_fetch_name(dpy, w, p)
    if (.not. c_associated(p)) then
      s = ''
      return
    end if
    call c_f_pointer(p, c, [huge(0)])
    n = 0
    do while (c(n + 1) /= c_null_char)
      n = n + 1
    end do
    allocate(character(len=n) :: s)
    do i = 1, n
      s(i:i) = c(i)
    end do
    rc = x_free(p)
  end function

  integer(c_int) function event_type(ev)
    integer(c_int8_t), intent(in) :: ev(192)
    event_type = transfer(ev(1:4), 0_c_int)
  end function

  integer(c_long) function event_window(ev)                 ! XExposeEvent.window
    integer(c_int8_t), intent(in) :: ev(192)
    event_window = transfer(ev(33:40), 0_c_long)
  end function

  ! Wait (at most ms milliseconds) until the X connection has data.
  subroutine wait_x(ms)
    integer, intent(in) :: ms
    integer(c_int32_t) :: fds(2)
    integer(c_int) :: rc
    fds(1) = x_connection_number(dpy)
    fds(2) = 1                                              ! events = POLLIN, revents = 0
    rc = poll1(fds, 1_c_long, int(max(ms, 0), c_int))
  end subroutine

  ! Milliseconds of a monotonic clock.
  integer(int64) function now_ms()
    integer(int64) :: count, rate
    call system_clock(count, rate)
    now_ms = count * 1000 / rate
  end function
end module xlib
#endif
program photo_edit
  use iso_c_binding
  use iso_fortran_env, only: int64, int32
  use strutil
#if defined(BENCH_WINDOWS)
  use win32
#elif defined(BENCH_MACOS)
  use objc
#else
  use xlib
#endif
  implicit none
  character(len=:), allocatable :: raw, crop_bytes, title
  integer, allocatable :: img(:, :, :), tmp(:, :, :)
  integer :: lut(0:255)
  integer :: width, height, x0, y0, w, h, pos, x, y, c, v, t, cr, cg, cb, u
  integer(int64) :: sums(3)
  integer, parameter :: kern(-2:2) = [1, 4, 6, 4, 1]
  character(len=4096) :: input, output, arg
#if !defined(BENCH_WINDOWS) && !defined(BENCH_MACOS)
  integer(c_long) :: xwin                             ! the X window and its image
  type(c_ptr) :: ximage
  integer(c_int8_t) :: ev(192)
#endif

  call get_command_argument(1, input)
  call get_command_argument(2, output)
  call get_command_argument(3, arg); read (arg, *) x0
  call get_command_argument(4, arg); read (arg, *) y0
  call get_command_argument(5, arg); read (arg, *) w
  call get_command_argument(6, arg); read (arg, *) h

  ! parse the P6 header: magic, width, height, maxval, then exactly one whitespace byte
  open (newunit=u, file=trim(input), access='stream', form='unformatted', status='old', action='read')
  inquire (unit=u, size=pos)
  allocate(character(len=pos) :: raw)
  read (u) raw
  close (u)
  if (raw(1:2) /= 'P6') error stop 'not a P6 file'
  pos = 3
  width = header_number()
  height = header_number()
  v = header_number()
  pos = pos + 1                                       ! the single whitespace byte

  ! brightness +20, then contrast x1.2 around 128, as one table
  do v = 0, 255
    t = 6 * min(255, v + 20) - 128
    if (t <= 0) then
      lut(v) = 0
    else
      lut(v) = min(255, t / 5)
    end if
  end do
  allocate(img(3, width, height), tmp(3, width, height))
  do y = 1, height
    do x = 1, width
      do c = 1, 3
        img(c, x, y) = lut(iachar(raw(pos:pos)))
        pos = pos + 1
      end do
    end do
  end do
  ! blur: horizontal sums (exact), then vertical with one rounding
  do y = 1, height
    do x = 1, width
      do c = 1, 3
        tmp(c, x, y) = kern(-2) * img(c, max(x - 2, 1), y) + kern(-1) * img(c, max(x - 1, 1), y) + kern(0) * img(c, x, y) &
                       + kern(1) * img(c, min(x + 1, width), y) + kern(2) * img(c, min(x + 2, width), y)
      end do
    end do
  end do
  do y = 1, height
    do x = 1, width
      do c = 1, 3
        img(c, x, y) = (kern(-2) * tmp(c, x, max(y - 2, 1)) + kern(-1) * tmp(c, x, max(y - 1, 1)) + kern(0) * tmp(c, x, y) &
                        + kern(1) * tmp(c, x, min(y + 1, height)) + kern(2) * tmp(c, x, min(y + 2, height)) + 128) / 256
      end do
    end do
  end do
  deallocate(tmp)
  ! crop, sums, output file
  allocate(character(len=3 * w * h) :: crop_bytes)
  sums = 0
  pos = 1
  do y = y0 + 1, y0 + h
    do x = x0 + 1, x0 + w
      do c = 1, 3
        crop_bytes(pos:pos) = char(img(c, x, y))
        sums(c) = sums(c) + img(c, x, y)
        pos = pos + 1
      end do
    end do
  end do
  open (newunit=u, file=trim(output), access='stream', form='unformatted', status='replace', action='write')
  write (u) 'P6' // achar(10) // itoa(w) // ' ' // itoa(h) // achar(10) // '255' // achar(10) // crop_bytes
  close (u)

  call show()

contains
  integer function header_number() result(n)
    do while (raw(pos:pos) == ' ' .or. raw(pos:pos) == achar(10) .or. raw(pos:pos) == achar(13) .or. raw(pos:pos) == achar(9))
      pos = pos + 1
    end do
    n = 0
    do while (raw(pos:pos) >= '0' .and. raw(pos:pos) <= '9')
      n = n * 10 + iachar(raw(pos:pos)) - 48
      pos = pos + 1
    end do
  end function

  subroutine report()
    write (*, '(a)') 'window=' // title
    write (*, '(a)') 'width=' // itoa(w)
    write (*, '(a)') 'height=' // itoa(h)
    write (*, '(a)') 'sum_r=' // itoa(sums(1))
    write (*, '(a)') 'sum_g=' // itoa(sums(2))
    write (*, '(a)') 'sum_b=' // itoa(sums(3))
    write (*, '(a)') 'center=' // itoa(w / 2) // ',' // itoa(h / 2) // ':' // itoa(cr) // ',' // itoa(cg) // ',' // itoa(cb)
    flush (6)
  end subroutine

  integer function byte(i)                            ! crop byte i (0-based) as 0..255
    integer, intent(in) :: i
    byte = iachar(crop_bytes(i + 1:i + 1))
  end function

#if defined(BENCH_WINDOWS)
  subroutine show()
    interface
      type(c_ptr) function create_dib_section(hdc, bmi, usage, bits, section, offset) bind(C, name='CreateDIBSection')
        import
        type(c_ptr), value :: hdc, section
        integer(c_int32_t), intent(in) :: bmi(11)
        integer(c_int32_t), value :: usage, offset
        type(c_ptr) :: bits
      end function
      integer(c_int) function delete_object(obj) bind(C, name='DeleteObject')
        import
        type(c_ptr), value :: obj
      end function
    end interface
    integer(c_int32_t) :: bmi(11)
    type(c_ptr) :: hbm, bits, win, view
    integer(c_int32_t), pointer :: px(:)
    integer(c_intptr_t) :: r
    integer(c_int) :: rc
    integer :: i
    ! BITMAPINFOHEADER: 32 bits per pixel, negative height = top-down rows
    bmi = 0
    bmi(1) = 40
    bmi(2) = w
    bmi(3) = -h
    bmi(4) = 1 + ishft(32, 16)                        ! biPlanes = 1, biBitCount = 32
    hbm = create_dib_section(c_null_ptr, bmi, 0_c_int32_t, bits, c_null_ptr, 0_c_int32_t)   ! DIB_RGB_COLORS
    if (.not. c_associated(hbm)) error stop 'CreateDIBSection failed'
    call c_f_pointer(bits, px, [w * h])
    do i = 0, w * h - 1                               ! BGRX in memory
      px(i + 1) = ior(ior(ishft(byte(3 * i), 16), ishft(byte(3 * i + 1), 8)), byte(3 * i + 2))
    end do
    win = main_window('BenchPhoto', 'Photo', w, h, 6)
    view = child(win, 'STATIC', '', int(z'000E', c_int32_t), 0, 0, w, h)          ! SS_BITMAP
    r = msg(view, int(z'0172'), 0_c_intptr_t, transfer(hbm, 0_c_intptr_t))        ! STM_SETIMAGE, IMAGE_BITMAP
    call show_and_paint(win)
    i = (h / 2) * w + w / 2 + 1                       ! the centre, from the DIB section's bits
    cr = iand(ishft(px(i), -16), 255)
    cg = iand(ishft(px(i), -8), 255)
    cb = iand(px(i), 255)
    title = window_text(win)
    call report()
    if (hold_ms() >= 0) call hold_window(win, hold_ms())   ! screenshots only
    rc = destroy_window(win)
    call pump()
    rc = delete_object(hbm)
  end subroutine
#elif defined(BENCH_MACOS)
  subroutine show()
    procedure(f_rep), pointer :: init_rep
    type(c_ptr) :: win, rep, image, view, content, r, dat
    character(kind=c_char), pointer :: pixels(:)
    integer(c_long), target :: px(4)
    integer :: i
    call objc_init()
    win = new_window('Photo', real(w, c_double), real(h, c_double))
    ! 24-bit RGB rows of exactly w*3 bytes; AppKit allocates the pixel memory
    call c_f_procpointer(msgsend, init_rep)
    rep = init_rep(alloc('NSBitmapImageRep'), sel('initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:' // &
                   'samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:'), c_null_ptr, &
                   int(w, c_long), int(h, c_long), 8_c_long, 3_c_long, 0_c_long, 0_c_long, &
                   ns_string('NSDeviceRGBColorSpace'), int(3 * w, c_long), 24_c_long)
    dat = send(rep, 'bitmapData')
    call c_f_pointer(dat, pixels, [3 * w * h])
    do i = 1, 3 * w * h
      pixels(i) = crop_bytes(i:i)
    end do
    image = send_dd(alloc('NSImage'), 'initWithSize:', real(w, c_double), real(h, c_double))
    r = send_p(image, 'addRepresentation:', rep)
    view = send_p(cls('NSImageView'), 'imageViewWithImage:', image)
    r = send_rect(view, 'setFrame:', 0d0, 0d0, real(w, c_double), real(h, c_double))
    content = send(win, 'contentView')
    r = send_p(content, 'addSubview:', view)
    r = send_p(win, 'makeKeyAndOrderFront:', c_null_ptr)
    r = send(win, 'display')                          ! draws the window now
    r = send(win, 'displayIfNeeded')
    r = send_pll(rep, 'getPixel:atX:y:', c_loc(px), int(w / 2, c_long), int(h / 2, c_long))
    cr = int(px(1))
    cg = int(px(2))
    cb = int(px(3))
    title = from_ns(send(win, 'title'))
    call report()
    if (hold_ms() >= 0) call hold_events(hold_ms())   ! screenshots only
    r = send(win, 'close')
  end subroutine
#else
  subroutine show()
    type(c_ptr) :: visual
    integer(c_long), pointer :: vis(:)
    integer(c_long) :: masks(3), pixel
    integer :: shifts(3), i, xx, yy
    integer(c_int) :: rc
    integer(int64) :: deadline
    logical :: painted
    call x_init()
    visual = x_default_visual(dpy, screen)
    call c_f_pointer(visual, vis, [6])
    masks = vis(4:6)                                  ! Visual.red_mask, green_mask, blue_mask
    shifts = trailz(masks)
    xwin = x_create_simple_window(dpy, root, 0, 0, w, h, 0, black, white)
    ! an XImage in the visual's own pixel format (XDestroyImage would free the malloc-ed data)
    ximage = x_create_image(dpy, visual, x_default_depth(dpy, screen), 2_c_int, 0_c_int, &
                            malloc(int(4 * w * h, c_size_t)), w, h, 32_c_int, 0_c_int)   ! ZPixmap
    if (.not. c_associated(ximage)) error stop 'XCreateImage failed'
    i = 0
    do yy = 0, h - 1
      do xx = 0, w - 1
        pixel = ior(ior(ishft(int(byte(i), c_long), shifts(1)), ishft(int(byte(i + 1), c_long), shifts(2))), &
                    ishft(int(byte(i + 2), c_long), shifts(3)))
        rc = x_put_pixel(ximage, xx, yy, pixel)
        i = i + 3
      end do
    end do
    call set_name(xwin, 'Photo')
    rc = x_select_input(dpy, xwin, exposure_mask)
    rc = x_map_window(dpy, xwin)
    painted = .false.
    do while (.not. painted)                          ! the first Expose of the window
      painted = handle()
    end do
    rc = x_sync(dpy, 0)
    call drain()
    pixel = x_get_pixel(ximage, w / 2, h / 2)
    cr = int(ishft(iand(pixel, masks(1)), -shifts(1)))
    cg = int(ishft(iand(pixel, masks(2)), -shifts(2)))
    cb = int(ishft(iand(pixel, masks(3)), -shifts(3)))
    title = fetch_name(xwin)
    call report()
    if (hold_ms() >= 0) then                          ! screenshots only: keep repainting
      deadline = now_ms() + hold_ms()
      do while (now_ms() < deadline)
        call drain()
        rc = x_flush(dpy)
        call wait_x(int(deadline - now_ms()))
      end do
    end if
    rc = x_destroy_window(dpy, xwin)
    rc = x_close_display(dpy)
  end subroutine

  ! Handle one event; .true. (after drawing the image) for an Expose of the window.
  logical function handle()
    integer(c_int) :: rc
    rc = x_next_event(dpy, ev)
    handle = event_type(ev) == expose .and. event_window(ev) == xwin
    if (handle) rc = x_put_image(dpy, xwin, gc, ximage, 0, 0, 0, 0, w, h)
  end function

  subroutine drain()
    logical :: p
    do while (x_pending(dpy) > 0)
      p = handle()
    end do
  end subroutine
#endif
end program photo_edit
