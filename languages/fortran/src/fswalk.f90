! Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
!
! Standard Fortran cannot list a directory (INQUIRE only answers for a name already known), so the
! walk calls the operating system's directory API through Fortran's C interoperability
! (ISO_C_BINDING, bind(C)), as the spec allows (the same rule as sockets in http):
!   * Windows: FindFirstFileW / FindNextFileW. The wide-character (W) API is needed for non-ASCII
!     names; each entry already carries its attributes and size. Names are converted between
!     UTF-16 and UTF-8 by hand.
!   * POSIX (Linux, macOS): opendir / readdir (d_type tells folders from files; the struct dirent
!     layout differs between glibc and macOS, chosen by the preprocessor), and a file's size from
!     the standard INQUIRE(SIZE=) on its UTF-8 path.
! The walk is recursive and keeps the "/"-separated path relative to the root. Extensions are
! collected in a small growable table with linear search (a tree has only a handful) and sorted by
! bytes (descending) then name at the end; ASCII letters are lower-cased.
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
end module strutil
! ---- directories and files through the OS API (bind(C)): Win32 "W" functions on Windows (gfortran's
! OPEN would pass a UTF-8 name through the ANSI code page), POSIX opendir/readdir + mkdir elsewhere
! (names are UTF-8 bytes there, so standard stream I/O and INQUIRE work on them) ----
module fsos
  use iso_c_binding
  use iso_fortran_env, only: int64, int16
  use strutil
  implicit none
  type entry
    character(len=:), allocatable :: name               ! UTF-8
    logical :: is_dir = .false.
    integer(int64) :: size = 0
  end type
#if defined(BENCH_WINDOWS)
  type, bind(C) :: find_data                            ! WIN32_FIND_DATAW
    integer(c_int32_t) :: attrs, times(6), size_high, size_low, reserved(2)
    integer(c_int16_t) :: name(260), alt_name(14)
  end type
  integer(c_intptr_t), parameter :: invalid_handle = -1
  interface
    integer(c_intptr_t) function find_first(path, data) bind(C, name='FindFirstFileW')
      import
      integer(c_int16_t), intent(in) :: path(*)
      type(find_data) :: data
    end function
    integer(c_int) function find_next(h, data) bind(C, name='FindNextFileW')
      import
      integer(c_intptr_t), value :: h
      type(find_data) :: data
    end function
    integer(c_int) function find_close(h) bind(C, name='FindClose')
      import
      integer(c_intptr_t), value :: h
    end function
    integer(c_intptr_t) function create_file(path, access, share, sec, disposition, flags, template) &
        bind(C, name='CreateFileW')
      import
      integer(c_int16_t), intent(in) :: path(*)
      integer(c_int32_t), value :: access, share, disposition, flags
      type(c_ptr), value :: sec
      integer(c_intptr_t), value :: template
    end function
    integer(c_int) function read_file(h, buf, n, got, overlapped) bind(C, name='ReadFile')
      import
      integer(c_intptr_t), value :: h
      character(kind=c_char) :: buf(*)
      integer(c_int32_t), value :: n
      integer(c_int32_t) :: got
      type(c_ptr), value :: overlapped
    end function
    integer(c_int) function write_file(h, buf, n, done, overlapped) bind(C, name='WriteFile')
      import
      integer(c_intptr_t), value :: h
      character(kind=c_char), intent(in) :: buf(*)
      integer(c_int32_t), value :: n
      integer(c_int32_t) :: done
      type(c_ptr), value :: overlapped
    end function
    integer(c_int) function get_file_size(h, size) bind(C, name='GetFileSizeEx')
      import
      integer(c_intptr_t), value :: h
      integer(c_int64_t) :: size
    end function
    integer(c_int) function close_handle(h) bind(C, name='CloseHandle')
      import
      integer(c_intptr_t), value :: h
    end function
    integer(c_int) function create_directory(path, sec) bind(C, name='CreateDirectoryW')
      import
      integer(c_int16_t), intent(in) :: path(*)
      type(c_ptr), value :: sec
    end function
  end interface
#else
  interface
    type(c_ptr) function opendir(path) bind(C, name='opendir')
      import
      character(kind=c_char), intent(in) :: path(*)
    end function
    type(c_ptr) function readdir(dir) bind(C, name='readdir')
      import
      type(c_ptr), value :: dir
    end function
    integer(c_int) function closedir(dir) bind(C, name='closedir')
      import
      type(c_ptr), value :: dir
    end function
    integer(c_int) function sys_mkdir(path, mode) bind(C, name='mkdir')
      import
      character(kind=c_char), intent(in) :: path(*)
      integer(c_int32_t), value :: mode
    end function
  end interface
#if defined(BENCH_MACOS)
  integer, parameter :: d_type_at = 21, d_name_at = 22    ! struct dirent (1-based byte offsets)
#else
  integer, parameter :: d_type_at = 19, d_name_at = 20
#endif
#endif
contains
  ! The entries of a directory except "." and "..": name, folder or not, and a file's size.
  subroutine list_dir(path, ents, n)
    character(len=*), intent(in) :: path
    type(entry), allocatable, intent(out) :: ents(:)
    integer, intent(out) :: n
#if defined(BENCH_WINDOWS)
    type(find_data) :: fd
    integer(c_intptr_t) :: h
    integer :: k
    character(len=:), allocatable :: name
    allocate(ents(16))
    n = 0
    h = find_first(utf8_to_utf16(path // '\*'), fd)
    if (h == invalid_handle) error stop 'cannot list a folder'
    do
      k = 0
      do while (k < 260)
        if (fd%name(k + 1) == 0) exit
        k = k + 1
      end do
      name = utf16_to_utf8(fd%name, k)
      if (name /= '.' .and. name /= '..') then
        call push(name, iand(fd%attrs, 16) /= 0, &
                  ishft(iand(int(fd%size_high, int64), 4294967295_int64), 32) + iand(int(fd%size_low, int64), 4294967295_int64))
      end if
      if (find_next(h, fd) == 0) exit
    end do
    k = find_close(h)
#else
    type(c_ptr) :: dir, ent
    character(kind=c_char), pointer :: raw(:)
    character(len=:), allocatable :: name
    integer :: k, rc
    integer(int64) :: fsize
    logical :: is_dir
    allocate(ents(16))
    n = 0
    dir = opendir(path // c_null_char)
    if (.not. c_associated(dir)) error stop 'cannot list a folder'
    do
      ent = readdir(dir)
      if (.not. c_associated(ent)) exit
      call c_f_pointer(ent, raw, [d_name_at + 1024])
      k = 0
      do while (raw(d_name_at + k) /= c_null_char)
        k = k + 1
      end do
      allocate(character(len=k) :: name)
      do rc = 1, k
        name(rc:rc) = raw(d_name_at + rc - 1)
      end do
      if (name /= '.' .and. name /= '..') then
        is_dir = iachar(raw(d_type_at)) == 4                       ! DT_DIR
        if (iachar(raw(d_type_at)) == 0) is_dir = is_folder(path // '/' // name)  ! DT_UNKNOWN
        fsize = 0
        if (.not. is_dir) inquire (file=path // '/' // name, size=fsize)
        call push(name, is_dir, fsize)
      end if
      deallocate(name)
    end do
    rc = closedir(dir)
#endif
  contains
    subroutine push(name, is_dir, fsize)
      character(len=*), intent(in) :: name
      logical, intent(in) :: is_dir
      integer(int64), intent(in) :: fsize
      type(entry), allocatable :: bigger(:)
      if (n == size(ents)) then
        allocate(bigger(2 * n))
        bigger(1:n) = ents(1:n)
        call move_alloc(bigger, ents)
      end if
      n = n + 1
      ents(n)%name = name
      ents(n)%is_dir = is_dir
      ents(n)%size = fsize
    end subroutine
  end subroutine

#if !defined(BENCH_WINDOWS)
  logical function is_folder(path)
    character(len=*), intent(in) :: path
    type(c_ptr) :: dir
    integer :: rc
    dir = opendir(path // c_null_char)
    is_folder = c_associated(dir)
    if (is_folder) rc = closedir(dir)
  end function
#endif

  ! The whole content of a file.
  subroutine read_whole(path, bytes)
    character(len=*), intent(in) :: path
    character(len=:), allocatable, intent(out) :: bytes
#if defined(BENCH_WINDOWS)
    integer(c_intptr_t) :: h
    integer(c_int64_t) :: fsize
    integer(c_int32_t) :: got
    integer :: done, rc
    h = create_file(utf8_to_utf16(path), ishft(1_c_int32_t, 31), 1_c_int32_t, c_null_ptr, 3_c_int32_t, &
                    128_c_int32_t, 0_c_intptr_t)                     ! GENERIC_READ, OPEN_EXISTING
    if (h == invalid_handle) error stop 'cannot open a file'
    rc = get_file_size(h, fsize)
    allocate(character(len=fsize) :: bytes)
    done = 0
    do while (done < fsize)
      if (read_file(h, bytes(done + 1:), int(fsize - done, c_int32_t), got, c_null_ptr) == 0 .or. got == 0) &
        error stop 'cannot read a file'
      done = done + got
    end do
    rc = close_handle(h)
#else
    integer :: u, n
    open (newunit=u, file=path, access='stream', form='unformatted', status='old', action='read')
    inquire (unit=u, size=n)
    allocate(character(len=n) :: bytes)
    if (n > 0) read (u) bytes
    close (u)
#endif
  end subroutine

  ! Create or replace a file with this content.
  subroutine write_whole(path, bytes)
    character(len=*), intent(in) :: path, bytes
#if defined(BENCH_WINDOWS)
    integer(c_intptr_t) :: h
    integer(c_int32_t) :: put
    integer :: rc
    h = create_file(utf8_to_utf16(path), ishft(1_c_int32_t, 30), 0_c_int32_t, c_null_ptr, 2_c_int32_t, &
                    128_c_int32_t, 0_c_intptr_t)                     ! GENERIC_WRITE, CREATE_ALWAYS
    if (h == invalid_handle) error stop 'cannot create a file'
    if (len(bytes) > 0) then
      if (write_file(h, bytes, int(len(bytes), c_int32_t), put, c_null_ptr) == 0) error stop 'cannot write a file'
    end if
    rc = close_handle(h)
#else
    integer :: u
    open (newunit=u, file=path, access='stream', form='unformatted', status='replace', action='write')
    if (len(bytes) > 0) write (u) bytes
    close (u)
#endif
  end subroutine

  ! Create a folder (an existing one is fine).
  subroutine make_dir(path)
    character(len=*), intent(in) :: path
    integer :: rc
#if defined(BENCH_WINDOWS)
    rc = create_directory(utf8_to_utf16(path), c_null_ptr)
#else
    rc = sys_mkdir(path // c_null_char, int(o'755', c_int32_t))
#endif
  end subroutine
end module fsos
module walker
  use iso_fortran_env, only: int64
  use strutil
  use fsos
  implicit none
  integer(int64) :: dirs = 0, files = 0, bytes = 0, empty_dirs = 0, non_ascii = 0, largest_size = -1
  integer :: max_depth = 0, nexts = 0
  character(len=:), allocatable :: largest
  type ext_count
    character(len=:), allocatable :: name
    integer(int64) :: files = 0, bytes = 0
  end type
  type(ext_count), allocatable :: exts(:)
contains
  logical function has_non_ascii(s)
    character(len=*), intent(in) :: s
    integer :: i
    has_non_ascii = .false.
    do i = 1, len(s)
      if (iachar(s(i:i)) > 127) has_non_ascii = .true.
    end do
  end function

  subroutine add_ext(name, fsize)
    character(len=*), intent(in) :: name
    integer(int64), intent(in) :: fsize
    character(len=:), allocatable :: e
    type(ext_count), allocatable :: bigger(:)
    integer :: dot, i
    dot = index(name, '.', back=.true.)
    if (dot <= 1 .or. dot == len(name)) then
      e = '(none)'
    else
      e = lower(name(dot + 1:))
    end if
    do i = 1, nexts
      if (exts(i)%name == e .and. len(exts(i)%name) == len(e)) then
        exts(i)%files = exts(i)%files + 1
        exts(i)%bytes = exts(i)%bytes + fsize
        return
      end if
    end do
    if (.not. allocated(exts)) allocate(exts(32))
    if (nexts == size(exts)) then
      allocate(bigger(2 * nexts))
      bigger(1:nexts) = exts(1:nexts)
      call move_alloc(bigger, exts)
    end if
    nexts = nexts + 1
    exts(nexts)%name = e
    exts(nexts)%files = 1
    exts(nexts)%bytes = fsize
  end subroutine

  recursive subroutine walk(dir, rel, depth)
    character(len=*), intent(in) :: dir, rel
    integer, intent(in) :: depth
    type(entry), allocatable :: ents(:)
    integer :: n, i
    character(len=:), allocatable :: path
    call list_dir(dir, ents, n)
    do i = 1, n
      max_depth = max(max_depth, depth)
      if (has_non_ascii(ents(i)%name)) non_ascii = non_ascii + 1
      if (len(rel) > 0) then
        path = rel // '/' // ents(i)%name
      else
        path = ents(i)%name
      end if
      if (ents(i)%is_dir) then
        dirs = dirs + 1
        call walk(dir // '/' // ents(i)%name, path, depth + 1)
      else
        files = files + 1
        bytes = bytes + ents(i)%size
        if (ents(i)%size > largest_size) then
          largest_size = ents(i)%size
          largest = path
        end if
        call add_ext(ents(i)%name, ents(i)%size)
      end if
    end do
    if (n == 0 .and. depth > 1) empty_dirs = empty_dirs + 1
  end subroutine

  ! Byte-wise comparison: is a before b?
  logical function before(a, b)
    character(len=*), intent(in) :: a, b
    integer :: i
    do i = 1, min(len(a), len(b))
      if (a(i:i) /= b(i:i)) then
        before = iachar(a(i:i)) < iachar(b(i:i))
        return
      end if
    end do
    before = len(a) < len(b)
  end function
end module walker

program fswalk
  use walker
  implicit none
  character(len=4096) :: arg
  type(ext_count) :: tmp
  integer :: i, j

  call get_command_argument(1, arg)
  call walk(trim(arg), '', 1)
  ! extensions by total bytes descending, ties by name ascending (insertion sort; few of them)
  do i = 2, nexts
    tmp = exts(i)
    j = i - 1
    do while (j >= 1)
      if (exts(j)%bytes > tmp%bytes .or. (exts(j)%bytes == tmp%bytes .and. before(exts(j)%name, tmp%name))) exit
      exts(j + 1) = exts(j)
      j = j - 1
    end do
    exts(j + 1) = tmp
  end do
  print '(a)', 'dirs=' // itoa(dirs)
  print '(a)', 'files=' // itoa(files)
  print '(a)', 'bytes=' // itoa(bytes)
  print '(a)', 'empty_dirs=' // itoa(empty_dirs)
  print '(a)', 'non_ascii=' // itoa(non_ascii)
  print '(a)', 'max_depth=' // itoa(max_depth)
  print '(a)', 'largest=' // largest // ' ' // itoa(largest_size)
  do i = 1, min(10, nexts)
    print '(a)', 'ext=' // exts(i)%name // ' ' // itoa(exts(i)%files) // ' ' // itoa(exts(i)%bytes)
  end do
end program fswalk
