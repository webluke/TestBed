! Task: ui-list - a window titled "Bench List" with the toolkit's standard list control holding
! all N lines of the input file; select item N/2, scroll it into view, wait for the first paint,
! read the count, the first, last and selected texts back from the control.
!
! Third-party variant gui-gtk4: GTK 4 through gtk-fortran 4.9.1, the same program as the C GTK 4
! row. GTK 4's list control for long lists is GtkListView: a model (a GtkStringList, filled in one
! call from the lines) shown through a GtkSignalListItemFactory that creates a GtkLabel per visible
! row and binds the row's string to it, so only the visible rows have widgets (the toolkit's own
! recycling). Selection is a GtkSingleSelection; gtk_list_view_scroll_to selects, focuses and
! scrolls to N/2. The file is read with one unformatted stream read and split in place into
! NUL-terminated lines (the lines are ASCII). Painted = first after-paint of the window's
! GdkFrameClock. The answers are read back from the list view's model.
module list_state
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

  ! For screenshots only: with BENCH_HOLD_MS set, keep the window up that long with the main loop
  ! running (a GLib timeout, so it keeps repainting).
  subroutine hold_for_screenshot()
    use g, only: g_timeout_add, g_main_context_iteration
    character(len=32) :: s
    integer :: ms, n, ios
    integer(c_int) :: id, more
    call get_environment_variable('BENCH_HOLD_MS', s, n)
    ms = 0
    if (n > 0) read (s(1:n), *, iostat=ios) ms
    if (ms <= 0) return
    id = g_timeout_add(int(ms, c_int), c_funloc(end_hold), c_null_ptr)
    do while (.not. hold_over)
      more = g_main_context_iteration(c_null_ptr, 1_c_int)
    end do
  end subroutine

  ! The text of item i of a GtkStringList model, as a Fortran string.
  function item_text(model, i) result(text)
    use g, only: g_list_model_get_item, g_object_unref
    use gtk, only: gtk_string_object_get_string
    use gtk_sup, only: c_f_string_copy_alloc
    type(c_ptr), intent(in) :: model
    integer(c_int), intent(in) :: i
    character(len=:), allocatable :: text
    type(c_ptr) :: s
    s = g_list_model_get_item(model, i)
    call c_f_string_copy_alloc(gtk_string_object_get_string(s), text)
    call g_object_unref(s)                         ! the list keeps its own reference
  end function
end module list_state

program ui_list
  use iso_c_binding
  use gtk, only: gtk_init, gtk_string_list_new, gtk_single_selection_new, gtk_signal_list_item_factory_new, &
                 gtk_list_view_new, gtk_scrolled_window_new, gtk_scrolled_window_set_child, gtk_window_new, &
                 gtk_window_set_title, gtk_window_set_default_size, gtk_window_set_child, gtk_window_present, &
                 gtk_list_view_scroll_to, gtk_list_view_get_model, gtk_single_selection_get_selected_item, &
                 gtk_string_object_get_string, gtk_window_destroy, g_signal_connect, &
                 GTK_LIST_SCROLL_SELECT, GTK_LIST_SCROLL_FOCUS
  use g, only: g_main_context_iteration, g_main_context_pending, g_list_model_get_n_items
  use gtk_sup, only: c_f_string_copy_alloc
  use list_state
  implicit none
  character(len=4096) :: path
  character(kind=c_char), allocatable, target :: text(:)
  type(c_ptr), allocatable :: lines(:)
  character(len=:), allocatable :: raw, first, last, selected
  type(c_ptr) :: strings, selection, factory, view, scroller, win, model, sel
  integer :: u, size, i, n, k, start
  integer(c_int) :: count, mid, more

  if (command_argument_count() < 1) then
    write (0, '(a)') 'usage: ui-list list.txt'
    stop 2
  end if
  call get_command_argument(1, path)
  ! Read the whole file and split it into NUL-terminated lines in place.
  open (newunit=u, file=trim(path), access='stream', form='unformatted', status='old', action='read')
  inquire (unit=u, size=size)
  allocate(character(len=size) :: raw)
  if (size > 0) read (u) raw
  close (u)
  allocate(text(size + 1))
  n = 0
  do i = 1, size
    text(i) = raw(i:i)
    if (raw(i:i) == achar(10)) n = n + 1
  end do
  text(size + 1) = c_null_char
  if (size > 0) then
    if (raw(size:size) /= achar(10)) n = n + 1
  end if
  deallocate(raw)
  allocate(lines(n + 1))
  k = 0
  start = 1
  do i = 1, size
    if (text(i) == achar(10)) then
      text(i) = c_null_char
      if (i > start) then
        if (text(i - 1) == achar(13)) text(i - 1) = c_null_char
      end if
      k = k + 1
      lines(k) = c_loc(text(start))
      start = i + 1
    end if
  end do
  if (k < n) then
    k = k + 1
    lines(k) = c_loc(text(start))
  end if
  lines(n + 1) = c_null_ptr

  call gtk_init()
  strings = gtk_string_list_new(lines)
  selection = gtk_single_selection_new(strings)
  factory = gtk_signal_list_item_factory_new()
  call g_signal_connect(factory, "setup"//c_null_char, c_funloc(setup_row))
  call g_signal_connect(factory, "bind"//c_null_char, c_funloc(bind_row))
  view = gtk_list_view_new(selection, factory)
  scroller = gtk_scrolled_window_new()
  call gtk_scrolled_window_set_child(scroller, view)

  win = gtk_window_new()
  call gtk_window_set_title(win, "Bench List"//c_null_char)
  call gtk_window_set_default_size(win, 480_c_int, 640_c_int)
  call gtk_window_set_child(win, scroller)
  call g_signal_connect(win, "realize"//c_null_char, c_funloc(on_realize))

  mid = int(n / 2, c_int)
  call gtk_window_present(win)
  ! After present: the window's initial focus lands on row 0 and would move the selection there.
  ! Selecting with GTK_LIST_SCROLL_FOCUS makes N/2 the focused row as well.
  call gtk_list_view_scroll_to(view, mid, ior(GTK_LIST_SCROLL_SELECT, GTK_LIST_SCROLL_FOCUS), c_null_ptr)
  do while (.not. painted)
    more = g_main_context_iteration(c_null_ptr, 1_c_int)
  end do

  model = gtk_list_view_get_model(view)
  count = g_list_model_get_n_items(model)
  first = ''
  last = ''
  selected = ''
  if (count > 0) then
    first = item_text(model, 0_c_int)
    last = item_text(model, count - 1_c_int)
  end if
  sel = gtk_single_selection_get_selected_item(model)
  if (c_associated(sel)) call c_f_string_copy_alloc(gtk_string_object_get_string(sel), selected)
  write (*, '(a,i0)') 'items=', count
  write (*, '(a)') 'first=' // first
  write (*, '(a)') 'last=' // last
  write (*, '(a)') 'selected=' // selected
  flush (6)

  call hold_for_screenshot()
  call gtk_window_destroy(win)
  do while (g_main_context_pending(c_null_ptr) /= 0)
    more = g_main_context_iteration(c_null_ptr, 0_c_int)
  end do
end program ui_list
