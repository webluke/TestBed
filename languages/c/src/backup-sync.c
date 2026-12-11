/*
 * Task: backup-sync - hash a source and a destination tree, print a sorted sync plan and copy new
 * and changed files into an output folder.
 *
 * ISO C has neither a directory API nor SHA-256, so:
 *   - Directories are listed with the operating system's API, as in fswalk: FindFirstFileExW /
 *     FindNextFileW on Windows (wide-character names converted to UTF-8, files opened with _wfopen
 *     and folders created with CreateDirectoryW, so non-ASCII names work), opendir / readdir +
 *     lstat and mkdir on POSIX, where names are already UTF-8 bytes.
 *   - SHA-256 is written by hand (FIPS 180-4: 64 rounds over 64-byte blocks, big-endian words).
 *
 * Each tree becomes an array of "/"-separated UTF-8 relative paths, sorted with strcmp (which
 * compares bytes as unsigned char: the ordinal UTF-8 order the spec asks for). One merge pass over
 * the two sorted lists produces the plan. Every file is read whole with fread (the largest is
 * under 1 MB) and hashed once; a COPY file is written from the same buffer to output-dir/<path>,
 * creating its parent folders first. The source and destination trees are only read.
 */
#ifndef _WIN32
#  define _DEFAULT_SOURCE        /* glibc: d_type and lstat with -std=c17 */
#endif
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <windows.h>
#  define MODE(s) L##s                              /* _wfopen takes a wide mode string */
#else
#  define MODE(s) s
#  include <dirent.h>
#  include <errno.h>
#  include <sys/stat.h>
#  include <sys/types.h>
#endif

static void die(const char *what, const char *detail)
{
    fprintf(stderr, "backup-sync: %s%s%s\n", what, detail ? ": " : "", detail ? detail : "");
    exit(1);
}

static void *xrealloc(void *p, size_t n)
{
    p = realloc(p, n ? n : 1);
    if (!p)
        die("out of memory", NULL);
    return p;
}

static char *xstrdup(const char *s)
{
    size_t n = strlen(s) + 1;
    return memcpy(xrealloc(NULL, n), s, n);
}

/* ------------------------------------------------------------------ SHA-256 (FIPS 180-4) */

typedef struct {
    uint32_t h[8];
    uint8_t block[64];
    size_t fill;
    uint64_t total;
} Sha256;

static const uint32_t K[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
};

#define ROTR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))

static void sha256_init(Sha256 *s)
{
    static const uint32_t init[8] = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                                      0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 };
    memcpy(s->h, init, sizeof init);
    s->fill = 0;
    s->total = 0;
}

/* Compresses one 64-byte block into the state. */
static void sha256_block(uint32_t h[8], const uint8_t *p)
{
    uint32_t w[64];
    for (int i = 0; i < 16; i++)
        w[i] = (uint32_t)p[4 * i] << 24 | (uint32_t)p[4 * i + 1] << 16 | (uint32_t)p[4 * i + 2] << 8 | p[4 * i + 3];
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = ROTR(w[i - 15], 7) ^ ROTR(w[i - 15], 18) ^ (w[i - 15] >> 3);
        uint32_t s1 = ROTR(w[i - 2], 17) ^ ROTR(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
    for (int i = 0; i < 64; i++) {
        uint32_t t1 = hh + (ROTR(e, 6) ^ ROTR(e, 11) ^ ROTR(e, 25)) + ((e & f) ^ (~e & g)) + K[i] + w[i];
        uint32_t t2 = (ROTR(a, 2) ^ ROTR(a, 13) ^ ROTR(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        hh = g;
        g = f;
        f = e;
        e = d + t1;
        d = c;
        c = b;
        b = a;
        a = t1 + t2;
    }
    h[0] += a; h[1] += b; h[2] += c; h[3] += d;
    h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
}

static void sha256_update(Sha256 *s, const uint8_t *p, size_t n)
{
    s->total += n;
    if (s->fill) {                                  /* top up a partial block first */
        size_t take = 64 - s->fill < n ? 64 - s->fill : n;
        memcpy(s->block + s->fill, p, take);
        s->fill += take;
        p += take;
        n -= take;
        if (s->fill < 64)
            return;
        sha256_block(s->h, s->block);
        s->fill = 0;
    }
    for (; n >= 64; p += 64, n -= 64)
        sha256_block(s->h, p);
    memcpy(s->block, p, n);
    s->fill = n;
}

/* Pads (0x80, zeros, 64-bit bit length) and writes the digest as 64 lower-case hex digits. */
static void sha256_hex(Sha256 *s, char out[65])
{
    uint64_t bits = s->total * 8;
    uint8_t pad[72] = { 0x80 };
    size_t padlen = (s->fill < 56 ? 56 : 120) - s->fill;
    for (int i = 0; i < 8; i++)
        pad[padlen + (size_t)i] = (uint8_t)(bits >> (56 - 8 * i));
    sha256_update(s, pad, padlen + 8);
    static const char hex[] = "0123456789abcdef";
    for (int i = 0; i < 8; i++)
        for (int j = 0; j < 8; j++)
            out[8 * i + j] = hex[(s->h[i] >> (28 - 4 * j)) & 15];
    out[64] = '\0';
}

/* ------------------------------------------------------------------ file lists */

typedef struct {
    char **paths;
    size_t n, cap;
} List;

static char rel[32768];                             /* path being built, relative, "/"-separated */

static void list_add(List *l, const char *path)
{
    if (l->n == l->cap) {
        l->cap = l->cap ? l->cap * 2 : 1024;
        l->paths = xrealloc(l->paths, l->cap * sizeof(char *));
    }
    l->paths[l->n++] = xstrdup(path);
}

/* Appends "/name" (or "name" at the top) to rel; returns the length to restore it to. */
static size_t rel_push(const char *name)
{
    size_t old = strlen(rel), len = strlen(name);
    if (old + len + 2 > sizeof rel)
        die("path too long", rel);
    size_t at = old;
    if (old)
        rel[at++] = '/';
    memcpy(rel + at, name, len + 1);
    return old;
}

#ifdef _WIN32

static wchar_t *to_wide(const char *utf8, UINT cp)
{
    int n = MultiByteToWideChar(cp, 0, utf8, -1, NULL, 0);
    if (n <= 0)
        die("bad path", utf8);
    wchar_t *w = xrealloc(NULL, (size_t)n * sizeof(wchar_t));
    MultiByteToWideChar(cp, 0, utf8, -1, w, n);
    return w;
}

/* Walks the folder whose full wide path is dir[0..len), adding every regular file to l. */
static void walk(wchar_t *dir, size_t len, List *l)
{
    if (len + 3 > 32768)
        die("path too long", NULL);
    wcscpy(dir + len, L"\\*");
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileExW(dir, FindExInfoBasic, &fd, FindExSearchNameMatch, NULL, FIND_FIRST_EX_LARGE_FETCH);
    if (h == INVALID_HANDLE_VALUE)
        die("cannot open a folder", rel);
    do {
        const wchar_t *w = fd.cFileName;
        if (w[0] == L'.' && (w[1] == 0 || (w[1] == L'.' && w[2] == 0)))
            continue;
        char name[MAX_PATH * 4];
        if (!WideCharToMultiByte(CP_UTF8, 0, w, -1, name, sizeof name, NULL, NULL))
            die("cannot convert a name to UTF-8", NULL);
        size_t restore = rel_push(name);
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            size_t wlen = wcslen(w);
            if (len + 1 + wlen + 3 > 32768)
                die("path too long", rel);
            dir[len] = L'\\';
            wcscpy(dir + len + 1, w);
            walk(dir, len + 1 + wlen, l);
        } else {
            list_add(l, rel);
        }
        rel[restore] = '\0';
    } while (FindNextFileW(h, &fd));
    FindClose(h);
}

static void list_tree(const char *root, List *l)
{
    static wchar_t dir[32768];
    wchar_t *w = to_wide(root, CP_ACP);              /* argv is in the ANSI code page (ASCII here) */
    size_t len = wcslen(w);
    if (len + 3 > 32768)
        die("path too long", root);
    wcscpy(dir, w);
    free(w);
    while (len > 0 && (dir[len - 1] == L'\\' || dir[len - 1] == L'/'))
        dir[--len] = 0;
    rel[0] = '\0';
    walk(dir, len, l);
}

/* Opens root/rel (rel is UTF-8 with '/') with the wide-character API. */
static FILE *open_rel(const char *root, const char *rel_path, const wchar_t *mode)
{
    size_t n = strlen(root) + 1 + strlen(rel_path) + 1;
    char *full = xrealloc(NULL, n);
    snprintf(full, n, "%s/%s", root, rel_path);
    wchar_t *w = to_wide(full, CP_UTF8);             /* the roots are ASCII, so UTF-8 decodes them too */
    for (wchar_t *c = w; *c; c++)
        if (*c == L'/')
            *c = L'\\';
    FILE *f = _wfopen(w, mode);
    free(w);
    free(full);
    return f;
}

/* Creates a folder (UTF-8 path); an existing one is fine. */
static void make_dir(const char *path)
{
    wchar_t *w = to_wide(path, CP_UTF8);
    if (!CreateDirectoryW(w, NULL) && GetLastError() != ERROR_ALREADY_EXISTS)
        die("cannot create a folder", path);
    free(w);
}

#else

static void walk(const char *dir, List *l)
{
    DIR *d = opendir(dir);
    if (!d)
        die("cannot open a folder", dir);
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        const char *name = e->d_name;
        if (name[0] == '.' && (name[1] == 0 || (name[1] == '.' && name[2] == 0)))
            continue;
        size_t restore = rel_push(name);
        size_t n = strlen(dir) + 1 + strlen(name) + 1;
        char *full = xrealloc(NULL, n);
        snprintf(full, n, "%s/%s", dir, name);
        int is_dir = e->d_type == DT_DIR, is_file = e->d_type == DT_REG;
        if (e->d_type == DT_UNKNOWN) {                   /* some file systems don't fill d_type */
            struct stat sb;
            if (lstat(full, &sb) != 0)
                die("cannot stat", full);
            is_dir = S_ISDIR(sb.st_mode);
            is_file = S_ISREG(sb.st_mode);
        }
        if (is_dir)
            walk(full, l);
        else if (is_file)
            list_add(l, rel);
        free(full);
        rel[restore] = '\0';
    }
    closedir(d);
}

static void list_tree(const char *root, List *l)
{
    rel[0] = '\0';
    walk(root, l);
}

static FILE *open_rel(const char *root, const char *rel_path, const char *mode)
{
    size_t n = strlen(root) + 1 + strlen(rel_path) + 1;
    char *full = xrealloc(NULL, n);
    snprintf(full, n, "%s/%s", root, rel_path);
    FILE *f = fopen(full, mode);
    free(full);
    return f;
}

static void make_dir(const char *path)
{
    if (mkdir(path, 0777) != 0 && errno != EEXIST)
        die("cannot create a folder", path);
}

#endif

static int by_path(const void *a, const void *b)
{
    return strcmp(*(char *const *)a, *(char *const *)b);
}

/* ------------------------------------------------------------------ hashing and copying */

typedef struct {
    uint8_t *data;
    size_t len, cap;
} Buffer;

/* Reads root/path whole into buf and returns its SHA-256 in hex. */
static void read_and_hash(const char *root, const char *path, Buffer *buf, char hex[65])
{
    FILE *f = open_rel(root, path, MODE("rb"));
    if (!f)
        die("cannot open", path);
    buf->len = 0;
    for (;;) {
        if (buf->cap - buf->len < 65536) {
            buf->cap = buf->cap ? buf->cap * 2 : 1 << 20;
            buf->data = xrealloc(buf->data, buf->cap);
        }
        size_t n = fread(buf->data + buf->len, 1, buf->cap - buf->len, f);
        buf->len += n;
        if (n == 0)
            break;
    }
    if (ferror(f))
        die("read error", path);
    fclose(f);
    Sha256 s;
    sha256_init(&s);
    sha256_update(&s, buf->data, buf->len);
    sha256_hex(&s, hex);
}

/* Writes buf to out/path, creating the folders on the way. */
static void copy_out(const char *out, const char *path, const Buffer *buf)
{
    size_t n = strlen(out) + 1 + strlen(path) + 1;
    char *full = xrealloc(NULL, n);
    snprintf(full, n, "%s/%s", out, path);
    for (char *p = full + strlen(out) + 1; *p; p++) {  /* every parent folder below out */
        if (*p == '/') {
            *p = '\0';
            make_dir(full);
            *p = '/';
        }
    }
    free(full);
    FILE *f = open_rel(out, path, MODE("wb"));
    if (!f || fwrite(buf->data, 1, buf->len, f) != buf->len || fclose(f) != 0)
        die("cannot write", path);
}

typedef struct {
    const char *op, *path;
    char hash[65];
} PlanLine;

int main(int argc, char **argv)
{
    if (argc < 4) {
        fprintf(stderr, "usage: backup-sync source-dir destination-dir output-dir\n");
        return 2;
    }
    const char *src_root = argv[1], *dst_root = argv[2], *out_root = argv[3];
    List src = { 0 }, dst = { 0 };
    list_tree(src_root, &src);
    list_tree(dst_root, &dst);
    qsort(src.paths, src.n, sizeof(char *), by_path);
    qsort(dst.paths, dst.n, sizeof(char *), by_path);
    make_dir(out_root);

    PlanLine *plan = xrealloc(NULL, (src.n + dst.n) * sizeof(PlanLine));
    size_t n_plan = 0, copies = 0, deletes = 0, sames = 0;
    int64_t copied_bytes = 0;
    Buffer a = { 0 }, b = { 0 };
    size_t i = 0, j = 0;
    while (i < src.n || j < dst.n) {                     /* merge the two sorted lists */
        int c = i == src.n ? 1 : j == dst.n ? -1 : strcmp(src.paths[i], dst.paths[j]);
        PlanLine *p = &plan[n_plan++];
        if (c > 0) {                                     /* only in the destination */
            read_and_hash(dst_root, dst.paths[j], &b, p->hash);
            p->op = "DELETE";
            p->path = dst.paths[j++];
            deletes++;
            continue;
        }
        read_and_hash(src_root, src.paths[i], &a, p->hash);
        p->path = src.paths[i];
        int same = 0;
        if (c == 0) {
            char other[65];
            read_and_hash(dst_root, dst.paths[j++], &b, other);
            same = strcmp(other, p->hash) == 0;
        }
        i++;
        if (same) {
            p->op = "SAME";
            sames++;
        } else {
            p->op = "COPY";
            copies++;
            copied_bytes += (int64_t)a.len;
            copy_out(out_root, p->path, &a);
        }
    }

    printf("src_files=%zu\ndst_files=%zu\ncopy=%zu\ndelete=%zu\nsame=%zu\ncopied_bytes=%" PRId64 "\n",
           src.n, dst.n, copies, deletes, sames, copied_bytes);
    for (size_t k = 0; k < n_plan; k++)
        printf("%s\t%s\t%s\n", plan[k].op, plan[k].path, plan[k].hash);
    return 0;
}
