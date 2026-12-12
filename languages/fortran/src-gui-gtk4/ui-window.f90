! Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
! paint, read the texts back from the widgets, and exit.
!
! Third-party variant gui-gtk4: GTK 4 through gtk-fortran 4.9.1, the Fortran binding (ISO_C_BINDING
! interface modules generated from the GTK headers), the same program as the C GTK 4 row. No
! GtkApplication: gtk_init() and a hand-run GLib main context, so the program decides when to stop.
! A GtkWindow holds a vertical GtkBox with a GtkLabel and a GtkButton. "Painted" is the toolkit's
! own signal: the first "after-paint" of the window's GdkFrameClock (connected when the window is
! realized). The texts come back from gtk_window_get_title, gtk_label_get_text and
! gtk_button_get_label.
module paint_state
  use iso_c_binding
  implicit none
  logical :: painted = .false., hold_over = .false.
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
end module paint_state

program ui_window
  use iso_c_binding
  use gtk, only: gtk_init, gtk_window_new, gtk_window_set_title, gtk_window_set_default_size, gtk_box_new, &
                 gtk_widget_set_valign, gtk_widget_set_halign, gtk_label_new, gtk_button_new_with_label, gtk_box_append, &
                 gtk_window_set_child, gtk_window_present, gtk_window_get_title, gtk_label_get_text, gtk_button_get_label, &
                 gtk_window_destroy, g_signal_connect, GTK_ORIENTATION_VERTICAL, GTK_ALIGN_CENTER
  use g, only: g_main_context_iteration, g_main_context_pending
  use gtk_sup, only: c_f_string_copy_alloc
  use paint_state
  implicit none
  type(c_ptr) :: win, box, label, button
  character(len=:), allocatable :: title, label_text, button_text
  integer(c_int) :: more

  call gtk_init()
  win = gtk_window_new()
  call gtk_window_set_title(win, "Bench"//c_null_char)
  call gtk_window_set_default_size(win, 480_c_int, 320_c_int)
  box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12_c_int)
  call gtk_widget_set_valign(box, GTK_ALIGN_CENTER)
  label = gtk_label_new("Hello, World!"//c_null_char)
  button = gtk_button_new_with_label("Quit"//c_null_char)
  call gtk_widget_set_halign(button, GTK_ALIGN_CENTER)
  call gtk_box_append(box, label)
  call gtk_box_append(box, button)
  call gtk_window_set_child(win, box)

  call g_signal_connect(win, "realize"//c_null_char, c_funloc(on_realize))
  call gtk_window_present(win)
  do while (.not. painted)
    more = g_main_context_iteration(c_null_ptr, 1_c_int)
  end do

  call c_f_string_copy_alloc(gtk_window_get_title(win), title)
  call c_f_string_copy_alloc(gtk_label_get_text(label), label_text)
  call c_f_string_copy_alloc(gtk_button_get_label(button), button_text)
  write (*, '(a)') 'window=' // title
  write (*, '(a)') 'label=' // label_text
  write (*, '(a)') 'button=' // button_text
  flush (6)

  call hold_for_screenshot()
  call gtk_window_destroy(win)
  do while (g_main_context_pending(c_null_ptr) /= 0)
    more = g_main_context_iteration(c_null_ptr, 0_c_int)
  end do
end program ui_window
