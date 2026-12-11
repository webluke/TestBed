/*
 * spawn.c - tiny process launcher the harness uses on Linux to measure a program.
 *
 * Why it exists: glibc's posix_spawn() (and .NET's Process.Start) create the child with
 * CLONE_VM|CLONE_VFORK, so until execve() the child shares the harness's address space. At
 * execve() Linux folds the old address space's RSS high-water mark into the child's
 * ru_maxrss, so every child reported the harness's own peak memory (~150 MB). A plain fork()
 * from the harness has the same problem (the copy starts with the harness's high-water mark).
 * The cure, as with GNU time or hyperfine, is to fork the program from a *small* process:
 * this one. Its own footprint (well under 1 MB) is the floor of what can be reported.
 *
 * Usage: spawn <stdin> <stdout> <stderr> <cwd> <result-file> <program> [args...]
 *
 * The program inherits our environment and process group (the harness makes us a group
 * leader so it can kill the whole tree). When it exits, one line is written to result-file:
 *     ok <exit-status> <wall-ns> <user-us> <sys-us> <maxrss-kb> <rchar> <wchar>
 * or  execfail <errno>
 * exit-status is the raw wait status (decoded by the harness). rchar/wchar are -1 if
 * /proc/<pid>/io was not readable.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static long long now_ns(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long)ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

static void redirect(const char *path, int fd, int flags)
{
    int f = open(path, flags, 0644);
    if (f < 0) _exit(126);
    if (f != fd) { dup2(f, fd); close(f); }
}

static void read_io(pid_t pid, long long *rchar, long long *wchar)
{
    char path[64], line[128];
    snprintf(path, sizeof path, "/proc/%d/io", (int)pid);
    FILE *f = fopen(path, "r");
    if (!f) return;
    while (fgets(line, sizeof line, f)) {
        if (strncmp(line, "rchar:", 6) == 0) *rchar = atoll(line + 6);
        else if (strncmp(line, "wchar:", 6) == 0) *wchar = atoll(line + 6);
    }
    fclose(f);
}

int main(int argc, char **argv)
{
    if (argc < 7) {
        fprintf(stderr, "usage: spawn <stdin> <stdout> <stderr> <cwd> <result-file> <program> [args...]\n");
        return 2;
    }
    const char *in = argv[1], *out = argv[2], *err = argv[3], *cwd = argv[4], *result = argv[5];

    /* A close-on-exec pipe tells us whether execvp() succeeded. */
    int pfd[2];
    if (pipe2(pfd, O_CLOEXEC) != 0) return 3;

    long long t0 = now_ns();
    pid_t pid = fork();
    if (pid < 0) return 4;
    if (pid == 0) {
        close(pfd[0]);
        redirect(in, 0, O_RDONLY);
        redirect(out, 1, O_WRONLY | O_CREAT | O_TRUNC);
        redirect(err, 2, O_WRONLY | O_CREAT | O_TRUNC);
        if (chdir(cwd) != 0) { int e = errno; (void)!write(pfd[1], &e, sizeof e); _exit(127); }
        execvp(argv[6], argv + 6);
        int e = errno;
        (void)!write(pfd[1], &e, sizeof e);
        _exit(127);
    }
    close(pfd[1]);
    int exec_errno = 0;
    ssize_t n;
    do n = read(pfd[0], &exec_errno, sizeof exec_errno); while (n < 0 && errno == EINTR);
    close(pfd[0]);

    /* Wait for exit but keep the zombie, so /proc/<pid>/io can still be read. */
    siginfo_t si;
    while (waitid(P_PID, pid, &si, WEXITED | WNOWAIT) != 0 && errno == EINTR) { }
    long long wall = now_ns() - t0;
    long long rchar = -1, wchar = -1;
    read_io(pid, &rchar, &wchar);

    int status = 0;
    struct rusage ru;
    memset(&ru, 0, sizeof ru);
    while (wait4(pid, &status, 0, &ru) < 0 && errno == EINTR) { }

    FILE *f = fopen(result, "w");
    if (!f) return 5;
    if (n == (ssize_t)sizeof exec_errno)
        fprintf(f, "execfail %d\n", exec_errno);
    else
        fprintf(f, "ok %d %lld %lld %lld %ld %lld %lld\n", status, wall,
                (long long)ru.ru_utime.tv_sec * 1000000LL + ru.ru_utime.tv_usec,
                (long long)ru.ru_stime.tv_sec * 1000000LL + ru.ru_stime.tv_usec,
                ru.ru_maxrss, rchar, wchar);
    fclose(f);
    return 0;
}
