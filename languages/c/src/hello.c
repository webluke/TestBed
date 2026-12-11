/*
 * Task: hello - print one line. Measures process start-up cost and the minimum binary size.
 *
 * puts() appends the newline itself; the C runtime flushes stdout at exit.
 */
#include <stdio.h>

int main(void)
{
    puts("Hello, World!");
    return 0;
}
