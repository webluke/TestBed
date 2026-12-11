/*
 * Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
 *
 * ISO C has no directory API at all, so this uses the operating system's (not the C standard
 * library), like http does for sockets:
 *   - Windows: FindFirstFileExW / FindNextFileW. The wide-character (W) API is required for
 *     non-ASCII names; each entry already carries its attributes and size, so no extra call is
 *     needed per file. Names are converted to UTF-8 with WideCharToMultiByte.
 *   - POSIX (Linux, macOS): openat + fdopendir / readdir, and fstatat(AT_SYMLINK_NOFOLLOW) relative
 *     to the open directory for each file's size. Names are already UTF-8 bytes.
 * The walk is recursive (the tree is at most 8 levels deep) and builds the "/"-separated path
 * relative to the root in one shared buffer. Extensions are collected in a small growable array
 * with linear search (a tree has only a handful of distinct extensions); ASCII letters are
 * lower-cased. Symbolic links / reparse points are counted as files and never followed.
 */
#ifndef _WIN32
#  define _DEFAULT_SOURCE        /* glibc: d_type, openat, fdopendir with -std=c17 */
#endif
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <windows.h>
#else
#  include <dirent.h>
#  include <fcntl.h>
#  include <sys/stat.h>
#  include <unistd.h>
#endif

typedef struct {
    char *name;
    int64_t files, bytes;
} Ext;

static struct {
    int64_t dirs, files, bytes, empty, non_ascii;
    int max_depth;
    char *largest;
    int64_t largest_size;
    Ext *exts;
    size_t next, cap;
} st = { .largest_size = -1 };

static char rel[32768];              /* path relative to the root, "/"-separated */

static void die(const char *what)
{
    fprintf(stderr, "fswalk: %s\n", what);
    exit(1);
}

/* Records one file: its UTF-8 name and size; rel already holds its relative path. */
static void add_file(const char *name, int64_t size)
{
    st.files++;
    st.bytes += size;
    if (size > st.largest_size) {
        st.largest_size = size;
        free(st.largest);
        st.largest = malloc(strlen(rel) + 1);
        if (!st.largest)
            die("out of memory");
        strcpy(st.largest, rel);
    }

    const char *dot = strrchr(name, '.');
    char ext[256] = "(none)";
    if (dot && dot != name && dot[1] != '\0' && strlen(dot + 1) < sizeof ext) {
        size_t i = 0;
        for (const char *c = dot + 1; *c; c++)
            ext[i++] = (*c >= 'A' && *c <= 'Z') ? (char)(*c | 0x20) : *c;
        ext[i] = '\0';
    }
    for (size_t i = 0; i < st.next; i++) {
        if (strcmp(st.exts[i].name, ext) == 0) {
            st.exts[i].files++;
            st.exts[i].bytes += size;
            return;
        }
    }
    if (st.next == st.cap) {
        st.cap = st.cap ? st.cap * 2 : 16;
        st.exts = realloc(st.exts, st.cap * sizeof(Ext));
        if (!st.exts)
            die("out of memory");
    }
    char *copy = malloc(strlen(ext) + 1);
    if (!copy)
        die("out of memory");
    strcpy(copy, ext);
    st.exts[st.next++] = (Ext){ copy, 1, size };
}

/* Counts the name, appends it to rel and returns the old length of rel (to restore later). */
static size_t enter(const char *name, int depth)
{
    size_t old = strlen(rel), len = strlen(name);
    if (old + len + 2 > sizeof rel)
        die("path too long");
    if (old)
        rel[old++] = '/';
    memcpy(rel + old, name, len + 1);
    if (depth > st.max_depth)
        st.max_depth = depth;
    for (const unsigned char *c = (const unsigned char *)name; *c; c++) {
        if (*c >= 0x80) {
            st.non_ascii++;
            break;
        }
    }
    return old ? old - 1 : 0;
}

#ifdef _WIN32

/* Walks the directory whose full wide path is in dir[0..len). */
static void walk(wchar_t *dir, size_t len, int depth)
{
    if (len + 3 > 32768)
        die("path too long");
    wcscpy(dir + len, L"\\*");
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileExW(dir, FindExInfoBasic, &fd, FindExSearchNameMatch, NULL, FIND_FIRST_EX_LARGE_FETCH);
    if (h == INVALID_HANDLE_VALUE)
        die("cannot open a directory");
    int has_entries = 0;
    do {
        const wchar_t *w = fd.cFileName;
        if (w[0] == L'.' && (w[1] == 0 || (w[1] == L'.' && w[2] == 0)))
            continue;
        has_entries = 1;
        char name[MAX_PATH * 4];
        if (!WideCharToMultiByte(CP_UTF8, 0, w, -1, name, sizeof name, NULL, NULL))
            die("cannot convert a name to UTF-8");
        size_t restore = enter(name, depth + 1);
        int is_dir = (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && !(fd.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT);
        if (is_dir) {
            st.dirs++;
            size_t wlen = wcslen(w);
            if (len + 1 + wlen + 3 > 32768)
                die("path too long");
            dir[len] = L'\\';
            wcscpy(dir + len + 1, w);
            walk(dir, len + 1 + wlen, depth + 1);
        } else {
            add_file(name, ((int64_t)fd.nFileSizeHigh << 32) | fd.nFileSizeLow);
        }
        rel[restore] = '\0';
    } while (FindNextFileW(h, &fd));
    FindClose(h);
    if (!has_entries && depth > 0)
        st.empty++;
}

static void walk_root(const char *root)
{
    static wchar_t dir[32768];
    /* argv is in the ANSI code page; the data root itself is an ASCII path */
    int n = MultiByteToWideChar(CP_ACP, 0, root, -1, dir, 32768);
    if (n <= 0)
        die("bad root path");
    size_t len = (size_t)n - 1;
    while (len > 0 && (dir[len - 1] == L'\\' || dir[len - 1] == L'/'))
        dir[--len] = 0;
    walk(dir, len, 0);
}

#else

/* Walks the open directory fd (which this function closes). */
static void walk(int fd, int depth)
{
    DIR *d = fdopendir(fd);
    if (!d)
        die("cannot open a directory");
    int has_entries = 0;
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        const char *name = e->d_name;
        if (name[0] == '.' && (name[1] == 0 || (name[1] == '.' && name[2] == 0)))
            continue;
        has_entries = 1;
        size_t restore = enter(name, depth + 1);
        int is_dir;
        struct stat sb;
        int have_stat = 0;
        if (e->d_type != DT_UNKNOWN) {
            is_dir = e->d_type == DT_DIR;
        } else {                                     /* some file systems don't fill d_type */
            if (fstatat(dirfd(d), name, &sb, AT_SYMLINK_NOFOLLOW) != 0)
                die("cannot stat a file");
            have_stat = 1;
            is_dir = S_ISDIR(sb.st_mode);
        }
        if (is_dir) {
            st.dirs++;
            int sub = openat(dirfd(d), name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
            if (sub < 0)
                die("cannot open a directory");
            walk(sub, depth + 1);
        } else {
            if (!have_stat && fstatat(dirfd(d), name, &sb, AT_SYMLINK_NOFOLLOW) != 0)
                die("cannot stat a file");
            add_file(name, (int64_t)sb.st_size);
        }
        rel[restore] = '\0';
    }
    closedir(d);
    if (!has_entries && depth > 0)
        st.empty++;
}

static void walk_root(const char *root)
{
    int fd = open(root, O_RDONLY | O_DIRECTORY);
    if (fd < 0) {
        perror(root);
        exit(1);
    }
    walk(fd, 0);
}

#endif

/* Extensions by total bytes descending, then name ascending. */
static int by_bytes(const void *pa, const void *pb)
{
    const Ext *a = pa, *b = pb;
    if (a->bytes != b->bytes)
        return a->bytes < b->bytes ? 1 : -1;
    return strcmp(a->name, b->name);
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: fswalk root\n");
        return 1;
    }
    walk_root(argv[1]);
    qsort(st.exts, st.next, sizeof(Ext), by_bytes);

    printf("dirs=%" PRId64 "\n", st.dirs);
    printf("files=%" PRId64 "\n", st.files);
    printf("bytes=%" PRId64 "\n", st.bytes);
    printf("empty_dirs=%" PRId64 "\n", st.empty);
    printf("non_ascii=%" PRId64 "\n", st.non_ascii);
    printf("max_depth=%d\n", st.max_depth);
    printf("largest=%s %" PRId64 "\n", st.largest ? st.largest : "", st.largest_size);
    for (size_t i = 0; i < st.next && i < 10; i++)
        printf("ext=%s %" PRId64 " %" PRId64 "\n", st.exts[i].name, st.exts[i].files, st.exts[i].bytes);

    for (size_t i = 0; i < st.next; i++)
        free(st.exts[i].name);
    free(st.exts);
    free(st.largest);
    return 0;
}
