! Task: hello - print one line. Measures start-up cost of a native Fortran executable
! (the Fortran runtime library initialises unit 6 = standard output before the program runs).
!
! Note: list-directed output (print *, ...) would prefix the line with a blank (carriage-control
! legacy), so an explicit '(a)' format is used to print exactly the required text.
program hello
    implicit none
    print '(a)', 'Hello, World!'
end program hello
