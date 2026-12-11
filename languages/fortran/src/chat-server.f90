! Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
!
! Approach: the operating system's sockets through Fortran's C interoperability (ISO_C_BINDING,
! bind(C)): Winsock on Windows, BSD sockets on Linux and macOS (see http.f90). One thread and
! one poll() loop (WSAPoll on Windows) over the listening socket and every client: a readable
! listener accepts one connection, a readable client is read into its pending buffer, which is
! split into lines at LF (a trailing CR is dropped) and each line handled. Lines stay bytes: a
! MSG's text is copied byte for byte into "<room> <name>: <text>\n", so any UTF-8 passes through.
!
! Sends are blocking and made in place: with one thread every receiver sees one room's messages
! in processing order and each sender's messages in the order it sent them, and a client that
! joined gets exactly the messages handled after its OK. A full socket buffer blocks the server
! until that client reads (the spec allows blocking the sender instead of dropping). A failed send
! (the client has gone away; SIGPIPE is ignored on POSIX) is ignored, and the client is dropped
! at its next read. SHUTDOWN answers BYE, closes every connection and ends the process.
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
program chat_server
  use iso_c_binding
  use strutil
  use netio
  implicit none
  integer, parameter :: max_line = 4096
  type client
    integer(sk) :: sock = 0
    logical :: open = .false., joined = .false.
    type(sbuf) :: pending
    character(len=:), allocatable :: room, name
  end type
  type(client), allocatable :: cl(:), bigger(:)
  type(pollfd), allocatable :: fds(:)
  integer, allocatable :: who(:)
  integer(sk) :: server, s
  character(len=65536) :: chunk
  character(len=32) :: arg
  integer :: port, n, i, k, got, slot, outcome

  call get_command_argument(1, arg)
  read (arg, *) port
  server = net_listen(port)
  allocate(cl(64), fds(65), who(65))
  do
    ! one pollfd per socket: the listener first, then every open client
    n = 1
    fds(1)%fd = server
    fds(1)%events = poll_in
    fds(1)%revents = 0
    do i = 1, size(cl)
      if (.not. cl(i)%open) cycle
      n = n + 1
      fds(n)%fd = cl(i)%sock
      fds(n)%events = poll_in
      fds(n)%revents = 0
      who(n) = i
    end do
    call net_poll(fds, n)
    do k = 1, n
      if (fds(k)%revents == 0) cycle
      if (k == 1) then
        s = net_accept(server)
        if (s == bad_sock) cycle
        slot = 0
        do i = 1, size(cl)
          if (.not. cl(i)%open) then
            slot = i
            exit
          end if
        end do
        if (slot == 0) then                            ! grow the client table (poll arrays below)
          slot = size(cl) + 1
          allocate(bigger(2 * size(cl)))
          bigger(1:size(cl)) = cl
          call move_alloc(bigger, cl)
        end if
        cl(slot)%sock = s
        cl(slot)%open = .true.
        cl(slot)%joined = .false.
        cl(slot)%pending%n = 0
        cycle
      end if
      i = who(k)
      if (.not. cl(i)%open) cycle
      got = net_recv(cl(i)%sock, chunk)
      if (got <= 0) then
        call drop(i)                                   ! disconnected without QUIT
        cycle
      end if
      call sb_add(cl(i)%pending, chunk(1:got))
      outcome = process(i)
      if (outcome == 2) then                           ! SHUTDOWN
        do i = 1, size(cl)
          if (cl(i)%open) call net_close(cl(i)%sock)
        end do
        call net_close(server)
        stop
      else if (outcome == 1) then
        call drop(i)
      end if
    end do
    if (size(fds) < size(cl) + 1) then
      deallocate(fds, who)
      allocate(fds(size(cl) + 1), who(size(cl) + 1))
    end if
  end do

contains
  subroutine drop(i)
    integer, intent(in) :: i
    call net_close(cl(i)%sock)
    cl(i)%open = .false.
    cl(i)%joined = .false.
    cl(i)%pending%n = 0
  end subroutine

  subroutine send(i, bytes)
    integer, intent(in) :: i
    character(len=*), intent(in) :: bytes
    logical :: ok
    ok = net_send(cl(i)%sock, bytes)                  ! errors (gone away) are ignored
  end subroutine

  ! Handle every complete line of client i's buffer: 0 keep reading, 1 close, 2 shut down.
  integer function process(i) result(outcome)
    integer, intent(in) :: i
    integer :: start, nl, e, n
    outcome = 0
    start = 1
    do
      nl = index(cl(i)%pending%d(start:cl(i)%pending%n), achar(10))
      if (nl == 0) exit
      e = start + nl - 2                               ! last byte before LF
      if (e >= start) then
        if (cl(i)%pending%d(e:e) == achar(13)) e = e - 1
      end if
      outcome = command(i, cl(i)%pending%d(start:e))
      start = start + nl
      if (outcome /= 0) return
    end do
    ! keep the unfinished line
    n = cl(i)%pending%n - start + 1
    if (n > max_line + 2) then
      outcome = 1                                      ! not the protocol: drop the connection
      return
    end if
    if (start > 1) cl(i)%pending%d(1:n) = cl(i)%pending%d(start:cl(i)%pending%n)
    cl(i)%pending%n = n
  end function

  logical function is_name(s)
    character(len=*), intent(in) :: s
    integer :: j
    is_name = len(s) >= 1 .and. len(s) <= 32
    do j = 1, len(s)
      select case (s(j:j))
      case ('A':'Z', 'a':'z', '0':'9', '_', '-')
      case default
        is_name = .false.
      end select
    end do
  end function

  integer function command(i, line) result(outcome)
    integer, intent(in) :: i
    character(len=*), intent(in) :: line
    character(len=:), allocatable :: msg, rest
    integer :: j, sp
    outcome = 0
    if (len(line) >= 4 .and. cl(i)%joined) then
      if (line(1:4) == 'MSG ') then
        msg = cl(i)%room // ' ' // cl(i)%name // ': ' // line(5:) // achar(10)
        do j = 1, size(cl)
          if (cl(j)%open .and. cl(j)%joined) then
            if (cl(j)%room == cl(i)%room .and. len(cl(j)%room) == len(cl(i)%room)) call send(j, msg)
          end if
        end do
        return
      end if
    end if
    if (len(line) >= 5 .and. .not. cl(i)%joined) then
      if (line(1:5) == 'JOIN ') then
        rest = line(6:)
        sp = index(rest, ' ')
        if (sp > 0) then
          if (is_name(rest(1:sp - 1)) .and. is_name(rest(sp + 1:))) then
            cl(i)%room = rest(1:sp - 1)
            cl(i)%name = rest(sp + 1:)
            cl(i)%joined = .true.
            call send(i, 'OK' // achar(10))
            return
          end if
        end if
        call send(i, 'ERR' // achar(10))
        return
      end if
    end if
    if (line == 'QUIT' .and. len(line) == 4) then
      call send(i, 'BYE' // achar(10))
      outcome = 1
    else if (line == 'SHUTDOWN' .and. len(line) == 8) then
      call send(i, 'BYE' // achar(10))
      outcome = 2
    else
      call send(i, 'ERR' // achar(10))
    end if
  end function
end program chat_server
