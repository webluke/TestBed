# Task 11: `fswalk` (directory tree walk)

**Arguments:** `root-path`. The root is `data/tree-small` (20 folders, 150 files) or `data/tree-default`
(800 folders, about 10,000 files, 37 MB).

This is what file managers, backup tools, IDEs and search indexers do all day: enumerate a tree and
look at file metadata. It mostly measures the directory API and system calls. File contents are
**not** read.

The tree contains:
- nested folders up to 8 levels deep and some empty folders;
- files of 0 bytes;
- dot-files such as `.hidden12`;
- multi-dot names such as `backup7.tar.gz`;
- upper-case extensions such as `.JPG`;
- folder and file names with **non-ASCII characters** (`café_12`, `資料_40`, `Ølstue3.txt`).

Use the standard library's directory API. Where the language has none, use the operating-system
API (POSIX `opendir`/`readdir`, Win32 `FindFirstFileW`), as the `http` task does for sockets.
Non-ASCII names must work on every OS; on Windows that means the Unicode (`W`) APIs.

## Rules

- Walk the tree recursively. Do not follow symbolic links; the tree has none.
- The **depth** of an entry directly inside the root is 1.
- **Extension:** the part of the file name after the last `.`, converted to lower case. A name with no `.`, whose only `.` is the first character (`.hidden12`), or that ends with `.` has no extension, written as `(none)`. `backup7.tar.gz` → `gz`, `IMG3.JPG` → `jpg`.
- A folder is **empty** if it contains no entries at all.
- A name is **non-ASCII** if any character is outside U+0000–U+007F. Count both files and folders.
- The root itself is not counted.

## Output

```
dirs=<number of folders>
files=<number of files>
bytes=<total size of all files>
empty_dirs=<n>
non_ascii=<number of files + folders with a non-ASCII name>
max_depth=<deepest depth of any file or folder>
largest=<path relative to the root, with / separators> <size>
ext=<extension> <file count> <total bytes>
...
```

Print up to 10 `ext=` lines: extensions by total bytes descending, ties by extension ascending. The largest file is unique and its path is ASCII-only.
