! Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop of a PPM, shown in a window;
! the centre pixel is read back from the toolkit's image object.
!
! Pixel maths in plain Fortran integer arrays, the same code as the stdlib row: one 256-entry table
! does brightness + contrast, then the blur as two separable passes (horizontal sums up to 4080
! kept exact, then the vertical pass rounds once: (sum + 128) / 256), clamping at the edges, over
! the whole image; then the crop.
!
! Display (third-party variant gui-gtk4): GTK 4 through gtk-fortran 4.9.1, as the C GTK 4 row. The
! crop becomes a GdkMemoryTexture (GDK_MEMORY_R8G8B8) shown 1:1 by a GtkPicture that may not
! shrink, in a GtkWindow titled "Photo". Painted = first after-paint of the window's GdkFrameClock.
! The centre pixel is read back from the texture the picture shows (gtk_picture_get_paintable +
! GdkTextureDownloader in R8G8B8), not from the screen. With BENCH_HOLD_MS set (screenshots only)
! the window stays up after the output with the main loop running.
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

  function itoa(v) result(s)
    use iso_fortran_env, only: int64
    class(*), intent(in) :: v
    character(len=:), allocatable :: s
    character(len=24) :: buf
    select type (v)
    type is (integer)
      write (buf, '(i0)') v
    type is (integer(int64))
      write (buf, '(i0)') v
    end select
    s = trim(buf)
  end function
end module paint_state

program photo_edit
  use iso_c_binding
  use iso_fortran_env, only: int64, int32
  use paint_state
  implicit none
  character(len=:), allocatable :: raw, crop_bytes, title
  integer, allocatable :: img(:, :, :), tmp(:, :, :)
  integer :: lut(0:255)
  integer :: width, height, x0, y0, w, h, pos, x, y, c, v, t, cr, cg, cb, u
  integer(int64) :: sums(3)
  integer, parameter :: kern(-2:2) = [1, 4, 6, 4, 1]
  character(len=4096) :: input, output, arg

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

  subroutine show()
    use gtk, only: gtk_init, gtk_picture_new_for_paintable, gtk_picture_set_can_shrink, gtk_window_new, &
                   gtk_window_set_title, gtk_window_set_child, gtk_window_present, gtk_window_get_title, &
                   gtk_picture_get_paintable, gtk_window_destroy, g_signal_connect, GDK_MEMORY_R8G8B8, FALSE
    use gdk, only: gdk_memory_texture_new, gdk_texture_downloader_new, gdk_texture_downloader_set_format, &
                   gdk_texture_downloader_download_bytes, gdk_texture_downloader_free, gdk_texture_get_width, &
                   gdk_texture_get_height
    use g, only: g_bytes_new, g_bytes_unref, g_bytes_get_data, g_object_unref, g_main_context_iteration, &
                 g_main_context_pending
    use gtk_sup, only: c_f_string_copy_alloc
    character(kind=c_char), allocatable, target :: pix(:)
    integer(c_size_t), target :: stride
    integer(c_int8_t), pointer :: p(:)
    type(c_ptr) :: bytes, texture, picture, window, shown, dl, pixels
    integer(c_int) :: more
    integer :: tw, th, at

    allocate(pix(3 * w * h))
    do pos = 1, 3 * w * h
      pix(pos) = crop_bytes(pos:pos)
    end do
    call gtk_init()
    bytes = g_bytes_new(c_loc(pix), int(3 * w * h, c_size_t))
    texture = gdk_memory_texture_new(int(w, c_int), int(h, c_int), GDK_MEMORY_R8G8B8, bytes, int(3 * w, c_size_t))
    call g_bytes_unref(bytes)
    picture = gtk_picture_new_for_paintable(texture)
    call g_object_unref(texture)
    call gtk_picture_set_can_shrink(picture, FALSE)

    window = gtk_window_new()
    call gtk_window_set_title(window, "Photo"//c_null_char)
    call gtk_window_set_child(window, picture)
    call g_signal_connect(window, "realize"//c_null_char, c_funloc(on_realize))
    call gtk_window_present(window)
    do while (.not. painted)
      more = g_main_context_iteration(c_null_ptr, 1_c_int)
    end do

    call c_f_string_copy_alloc(gtk_window_get_title(window), title)
    shown = gtk_picture_get_paintable(picture)
    dl = gdk_texture_downloader_new(shown)
    call gdk_texture_downloader_set_format(dl, GDK_MEMORY_R8G8B8)
    pixels = gdk_texture_downloader_download_bytes(dl, c_loc(stride))
    tw = gdk_texture_get_width(shown)
    th = gdk_texture_get_height(shown)
    call c_f_pointer(g_bytes_get_data(pixels, c_null_ptr), p, [int(stride) * th])
    at = (th / 2) * int(stride) + (tw / 2) * 3 + 1
    cr = iand(int(p(at)), 255)
    cg = iand(int(p(at + 1)), 255)
    cb = iand(int(p(at + 2)), 255)
    call g_bytes_unref(pixels)
    call gdk_texture_downloader_free(dl)
    call report()

    call hold_for_screenshot()
    call gtk_window_destroy(window)
    do while (g_main_context_pending(c_null_ptr) /= 0)
      more = g_main_context_iteration(c_null_ptr, 0_c_int)
    end do
  end subroutine
end program photo_edit
