# Task 23: `backup-sync` (hash and sync a folder tree)

**Group:** apps · **Runs as:** command-line tool · **Profiles:** devtools

**Arguments:** `source-dir destination-dir output-dir`

| Size | Source files | Destination files | Total size |
|---|---|---|---|
| `small` | 73 | 75 | 0.9 MB |
| `default` | 4,721 | 4,651 | 97 MB |

The inputs are `data/backup-<size>/src` and `data/backup-<size>/dst`, created by `bench gen`; the
output directory is `{tmp}/sync-out`.

What `rsync --dry-run`, a backup tool or a deploy script does: compare a source tree with a
destination tree **by content**, print the plan, and stage the files that need copying. The
destination is the last backup; the source has since changed. Between them there are identical
files, files changed with the **same size** and with a different size, added files, deleted files,
and renamed or moved files (which show up as a delete plus an add). Empty files, dot-files, files
without an extension, multi-dot names (`.tar.gz`) and non-ASCII names (`café23.py`, `資料_1/`,
`Ølstue7`) occur, up to six folder levels deep.

## What to do

1. List every **regular file** under the source and under the destination, recursively. Folders
   themselves don't matter (there are no symbolic links). A file's **path** is relative to its tree
   root, with `/` as the separator on every OS (`資料_1/archive_2/index16.JPG`).
2. Hash every file's content with **SHA-256**, as 64 lower-case hex digits. Use the standard
   library's SHA-256 if it has one; otherwise implement it by hand (FIPS 180-4; the code counts
   toward code size, as CRC-32 does in `fileio`). Don't shell out to `sha256sum`. Read files in
   chunks (e.g. 64 KiB) or whole; the largest is under 1 MB. Compare by hash only: sizes and
   modification times are not reliable here.
3. For every path that exists in either tree:
   * only in the source, or in both with different hashes → `COPY` (hash = the source file's);
   * in both with the same hash → `SAME` (that hash);
   * only in the destination → `DELETE` (hash = the destination file's).
4. Copy the content of every `COPY` file to `output-dir/<path>`, creating folders as needed. Only
   the content matters (no timestamps or permissions). Create `output-dir` itself even if nothing is
   copied. The harness makes sure `output-dir` does not exist when the program starts, and removes
   it after checking. **Don't modify the source or destination trees.** Nothing is deleted
   anywhere: `DELETE` lines are only the plan.

**Sorting:** paths are compared by their **UTF-8 bytes** (ordinal). The names contain no characters
above U+D7FF, so comparing UTF-16 code units (Java, C#, JavaScript string order) gives the same
order. Don't use a locale-aware or case-insensitive comparison.

Names are in Unicode NFC as generated. Read them with the OS's normal directory API and write them
back unchanged.

## Output

Summary lines, then one plan line per path in sorted order, fields separated by a single **tab**:

```
src_files=<files in the source>
dst_files=<files in the destination>
copy=<COPY lines>
delete=<DELETE lines>
same=<SAME lines>
copied_bytes=<total size of the copied files>
<COPY|DELETE|SAME>\t<path>\t<sha256>
...
```

Example: `SAME	résumé8	e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` (an
empty file).

## Checked by the harness

* stdout, exactly;
* the output directory, by a fingerprint: SHA-256 of the UTF-8 text made of one line
  `<relative/path>\t<sha256 of the file>\n` per file under `output-dir`, sorted by ordinal byte
  order (the harness's `output_dir` check; the expected value is in `expected/<size>.dir.sha256`).
