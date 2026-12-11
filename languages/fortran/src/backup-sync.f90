! Task: backup-sync - hash two folder trees with SHA-256, print the COPY / DELETE / SAME plan in
! byte order of the paths, and copy the COPY files into the output folder.
!
! Standard Fortran can neither list a directory nor create one, so this calls the operating
! system's API through Fortran's C interoperability (ISO_C_BINDING, bind(C)), as fswalk.f90 does:
!   * Windows: FindFirstFileW / FindNextFileW, CreateFileW + ReadFile / WriteFile and
!     CreateDirectoryW (gfortran's OPEN would pass a UTF-8 name through the ANSI code page, so
!     non-ASCII names need the "W" functions; names are converted between UTF-16 and UTF-8).
!   * POSIX: opendir / readdir and mkdir; files are read and written with standard stream I/O on
!     their UTF-8 paths.
! SHA-256 is written by hand (FIPS 180-4; Fortran has no hashing): 32-bit words are kept in int64
! and masked, so no signed overflow happens. Each tree's files are listed recursively with their
! "/"-separated relative paths, hashed (one whole-file read each; the largest is under 1 MB),
! sorted by bytes with a merge sort, then merged into the plan. The output is built in one buffer
! and written with a single stream write to stdout.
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
module sha256
  use iso_fortran_env, only: int64
  implicit none
  integer(int64), parameter :: m32 = 4294967295_int64
  integer(int64), parameter :: k(64) = [ &
      1116352408_int64, 1899447441_int64, 3049323471_int64, 3921009573_int64, 961987163_int64, 1508970993_int64,&
      2453635748_int64, 2870763221_int64, 3624381080_int64, 310598401_int64, 607225278_int64, 1426881987_int64,&
      1925078388_int64, 2162078206_int64, 2614888103_int64, 3248222580_int64, 3835390401_int64, 4022224774_int64,&
      264347078_int64, 604807628_int64, 770255983_int64, 1249150122_int64, 1555081692_int64, 1996064986_int64,&
      2554220882_int64, 2821834349_int64, 2952996808_int64, 3210313671_int64, 3336571891_int64, 3584528711_int64,&
      113926993_int64, 338241895_int64, 666307205_int64, 773529912_int64, 1294757372_int64, 1396182291_int64,&
      1695183700_int64, 1986661051_int64, 2177026350_int64, 2456956037_int64, 2730485921_int64, 2820302411_int64,&
      3259730800_int64, 3345764771_int64, 3516065817_int64, 3600352804_int64, 4094571909_int64, 275423344_int64,&
      430227734_int64, 506948616_int64, 659060556_int64, 883997877_int64, 958139571_int64, 1322822218_int64,&
      1537002063_int64, 1747873779_int64, 1955562222_int64, 2024104815_int64, 2227730452_int64, 2361852424_int64,&
      2428436474_int64, 2756734187_int64, 3204031479_int64, 3329325298_int64]
contains
  pure integer(int64) function rotr(x, n)
    integer(int64), intent(in) :: x
    integer, intent(in) :: n
    rotr = iand(ior(ishft(x, -n), ishft(x, 32 - n)), m32)
  end function

  subroutine compress(h, blk)
    integer(int64), intent(inout) :: h(8)
    character(len=64), intent(in) :: blk
    integer(int64) :: w(64), a, b, c, d, e, f, g, hh, s0, s1, t1, t2
    integer :: i, j
    do i = 1, 16
      j = 4 * i - 3
      w(i) = ior(ior(ishft(int(iachar(blk(j:j)), int64), 24), ishft(int(iachar(blk(j + 1:j + 1)), int64), 16)), &
                 ior(ishft(int(iachar(blk(j + 2:j + 2)), int64), 8), int(iachar(blk(j + 3:j + 3)), int64)))
    end do
    do i = 17, 64
      s0 = ieor(ieor(rotr(w(i - 15), 7), rotr(w(i - 15), 18)), ishft(w(i - 15), -3))
      s1 = ieor(ieor(rotr(w(i - 2), 17), rotr(w(i - 2), 19)), ishft(w(i - 2), -10))
      w(i) = iand(w(i - 16) + s0 + w(i - 7) + s1, m32)
    end do
    a = h(1); b = h(2); c = h(3); d = h(4); e = h(5); f = h(6); g = h(7); hh = h(8)
    do i = 1, 64
      s1 = ieor(ieor(rotr(e, 6), rotr(e, 11)), rotr(e, 25))
      t1 = hh + s1 + ieor(iand(e, f), iand(ieor(e, m32), g)) + k(i) + w(i)
      s0 = ieor(ieor(rotr(a, 2), rotr(a, 13)), rotr(a, 22))
      t2 = s0 + ieor(ieor(iand(a, b), iand(a, c)), iand(b, c))
      hh = g; g = f; f = e
      e = iand(d + t1, m32)
      d = c; c = b; b = a
      a = iand(t1 + t2, m32)
    end do
    h(1) = iand(h(1) + a, m32); h(2) = iand(h(2) + b, m32); h(3) = iand(h(3) + c, m32); h(4) = iand(h(4) + d, m32)
    h(5) = iand(h(5) + e, m32); h(6) = iand(h(6) + f, m32); h(7) = iand(h(7) + g, m32); h(8) = iand(h(8) + hh, m32)
  end subroutine

  ! SHA-256 of the bytes, as 64 lower-case hex digits.
  function sha256_hex(data) result(hex)
    character(len=*), intent(in) :: data
    character(len=64) :: hex
    character(len=128) :: tail
    character(len=16), parameter :: digits = '0123456789abcdef'
    integer(int64) :: h(8), bits
    integer :: full, rest, i, nt, v
    h = [1779033703_int64, 3144134277_int64, 1013904242_int64, 2773480762_int64, &
         1359893119_int64, 2600822924_int64, 528734635_int64, 1541459225_int64]
    full = len(data) / 64
    do i = 0, full - 1
      call compress(h, data(64 * i + 1:64 * i + 64))
    end do
    rest = len(data) - 64 * full
    tail = repeat(achar(0), 128)
    tail(1:rest) = data(64 * full + 1:)
    tail(rest + 1:rest + 1) = char(128)
    nt = merge(64, 128, rest < 56)
    bits = 8_int64 * len(data)
    do i = 0, 7
      tail(nt - i:nt - i) = achar(int(iand(ishft(bits, -8 * i), 255_int64)))
    end do
    call compress(h, tail(1:64))
    if (nt == 128) call compress(h, tail(65:128))
    do i = 1, 8
      do v = 0, 7
        hex(8 * i - v:8 * i - v) = digits(int(iand(ishft(h(i), -4 * v), 15_int64)) + 1:int(iand(ishft(h(i), -4 * v), 15_int64)) + 1)
      end do
    end do
  end function
end module sha256

module trees
  use iso_fortran_env, only: int64
  use strutil
  use fsos
  use sha256
  implicit none
  type file_rec
    character(len=:), allocatable :: path                  ! relative, "/"-separated, UTF-8
    character(len=64) :: hash
    integer(int64) :: size = 0
  end type
contains
  ! Every regular file under root, hashed.
  subroutine collect(root, recs, n)
    character(len=*), intent(in) :: root
    type(file_rec), allocatable, intent(out) :: recs(:)
    integer, intent(out) :: n
    allocate(recs(256))
    n = 0
    call walk(root, '')
  contains
    recursive subroutine walk(dir, rel)
      character(len=*), intent(in) :: dir, rel
      type(entry), allocatable :: ents(:)
      type(file_rec), allocatable :: bigger(:)
      character(len=:), allocatable :: path, bytes
      integer :: m, i
      call list_dir(dir, ents, m)
      do i = 1, m
        if (len(rel) > 0) then
          path = rel // '/' // ents(i)%name
        else
          path = ents(i)%name
        end if
        if (ents(i)%is_dir) then
          call walk(dir // '/' // ents(i)%name, path)
        else
          if (n == size(recs)) then
            allocate(bigger(2 * n))
            bigger(1:n) = recs(1:n)
            call move_alloc(bigger, recs)
          end if
          n = n + 1
          recs(n)%path = path
          call read_whole(dir // '/' // ents(i)%name, bytes)
          recs(n)%hash = sha256_hex(bytes)
          recs(n)%size = len(bytes)
        end if
      end do
    end subroutine
  end subroutine

  ! Byte-wise ordinal comparison: is a before b?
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

  ! The order of recs(1:n) by path (a stable merge sort of indices).
  function sorted(recs, n) result(idx)
    type(file_rec), intent(in) :: recs(:)
    integer, intent(in) :: n
    integer, allocatable :: idx(:), tmp(:)
    integer :: width, lo, mid, hi, i, j, o
    allocate(idx(n), tmp(n))
    idx = [(i, i = 1, n)]
    width = 1
    do while (width < n)
      lo = 1
      do while (lo <= n)
        mid = min(lo + width, n + 1)
        hi = min(lo + 2 * width, n + 1)
        i = lo
        j = mid
        do o = lo, hi - 1
          if (i < mid .and. (j >= hi .or. .not. before(recs(idx(min(j, n)))%path, recs(idx(min(i, n)))%path))) then
            tmp(o) = idx(i)
            i = i + 1
          else
            tmp(o) = idx(j)
            j = j + 1
          end if
        end do
        lo = hi
      end do
      idx = tmp
      width = 2 * width
    end do
  end function

  ! Create the folders of a relative file path under out.
  subroutine make_parents(out, path)
    character(len=*), intent(in) :: out, path
    integer :: i
    do i = 1, len(path)
      if (path(i:i) == '/') call make_dir(out // '/' // path(1:i - 1))
    end do
  end subroutine
end module trees

program backup_sync
  use iso_fortran_env, only: int64
  use strutil
  use fsos
  use trees
  implicit none
  character(len=4096) :: arg
  character(len=:), allocatable :: src, dst, out, bytes
  type(file_rec), allocatable :: s(:), d(:)
  integer, allocatable :: si(:), di(:)
  integer :: ns, nd, i, j, ncopy, ndelete, nsame
  integer(int64) :: copied
  type(sbuf) :: plan, head
  character, parameter :: tab = achar(9), nl = achar(10)

  call get_command_argument(1, arg); src = trim(arg)
  call get_command_argument(2, arg); dst = trim(arg)
  call get_command_argument(3, arg); out = trim(arg)
  call collect(src, s, ns)
  call collect(dst, d, nd)
  si = sorted(s, ns)
  di = sorted(d, nd)
  call make_dir(out)
  ncopy = 0; ndelete = 0; nsame = 0; copied = 0
  i = 1
  j = 1
  do while (i <= ns .or. j <= nd)
    if (j > nd) then
      call copy(s(si(i)))
      i = i + 1
    else if (i > ns) then
      call line('DELETE', d(di(j))%path, d(di(j))%hash)
      ndelete = ndelete + 1
      j = j + 1
    else if (before(s(si(i))%path, d(di(j))%path)) then
      call copy(s(si(i)))
      i = i + 1
    else if (before(d(di(j))%path, s(si(i))%path)) then
      call line('DELETE', d(di(j))%path, d(di(j))%hash)
      ndelete = ndelete + 1
      j = j + 1
    else
      if (s(si(i))%hash == d(di(j))%hash) then
        call line('SAME', s(si(i))%path, s(si(i))%hash)
        nsame = nsame + 1
      else
        call copy(s(si(i)))
      end if
      i = i + 1
      j = j + 1
    end if
  end do
  call sb_add(head, 'src_files=' // itoa(ns) // nl // 'dst_files=' // itoa(nd) // nl // 'copy=' // itoa(ncopy) // nl &
              // 'delete=' // itoa(ndelete) // nl // 'same=' // itoa(nsame) // nl // 'copied_bytes=' // itoa(copied) // nl)
  call sb_add(head, sb_str(plan))
  write (*, '(a)', advance='no') sb_str(head)          ! one write; the text carries its own LFs

contains
  subroutine line(kind, path, hash)
    character(len=*), intent(in) :: kind, path, hash
    call sb_add(plan, kind // tab // path // tab // hash // nl)
  end subroutine

  subroutine copy(r)
    type(file_rec), intent(in) :: r
    call line('COPY', r%path, r%hash)
    ncopy = ncopy + 1
    copied = copied + r%size
    call make_parents(out, r%path)
    call read_whole(src // '/' // r%path, bytes)
    call write_whole(out // '/' // r%path, bytes)
  end subroutine
end program backup_sync
