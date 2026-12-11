// Task: backup-sync - hash two folder trees with SHA-256, print a sync plan, copy what changed.
//
// Approach: path/filepath.WalkDir lists every regular file of both trees; crypto/sha256 hashes
// each file, streamed through io.CopyBuffer with one reused 64 KiB buffer. The union of the
// relative paths is sorted (Go strings compare by their UTF-8 bytes, which is the order the spec
// asks for) and turned into COPY / DELETE / SAME lines. COPY files are copied into the output
// folder with os.MkdirAll + io.Copy (content only).
//
// Go notes: crypto/sha256 is the standard library's (it uses the CPU's SHA extensions where
// available, as the platform's hashing would). filepath.ToSlash turns Windows separators into
// "/". Go file names are byte strings, so non-ASCII names pass through unchanged; on Windows the
// os package converts UTF-16 names to UTF-8 and back. Single-threaded, as the spec does not ask
// for threads.
package main

import (
	"bufio"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

// hashFile returns the lower-case hex SHA-256 of a file's content.
func hashFile(path string, buf []byte) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.CopyBuffer(h, f, buf); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// scan maps the "/"-separated relative path of every regular file under root to its SHA-256.
func scan(root string, buf []byte) (map[string]string, error) {
	out := map[string]string{}
	err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil || !d.Type().IsRegular() {
			return err
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		sum, err := hashFile(path, buf)
		out[filepath.ToSlash(rel)] = sum
		return err
	})
	return out, err
}

// copyFile copies src's content to dst, creating dst's folder; it returns the bytes copied.
func copyFile(src, dst string, buf []byte) (int64, error) {
	if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
		return 0, err
	}
	in, err := os.Open(src)
	if err != nil {
		return 0, err
	}
	defer in.Close()
	out, err := os.Create(dst)
	if err != nil {
		return 0, err
	}
	n, err := io.CopyBuffer(out, in, buf)
	if cerr := out.Close(); err == nil {
		err = cerr
	}
	return n, err
}

func run(srcRoot, dstRoot, outRoot string) error {
	buf := make([]byte, 64*1024)
	src, err := scan(srcRoot, buf)
	if err != nil {
		return err
	}
	dst, err := scan(dstRoot, buf)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(outRoot, 0o755); err != nil { // exists even if nothing is copied
		return err
	}

	paths := make([]string, 0, len(src)+len(dst))
	for p := range src {
		paths = append(paths, p)
	}
	for p := range dst {
		if _, ok := src[p]; !ok {
			paths = append(paths, p)
		}
	}
	slices.Sort(paths) // byte order of the UTF-8 strings

	var copies, deletes, sames, copiedBytes int64
	var plan strings.Builder
	for _, p := range paths {
		s, inSrc := src[p]
		d, inDst := dst[p]
		switch {
		case !inSrc:
			fmt.Fprintf(&plan, "DELETE\t%s\t%s\n", p, d)
			deletes++
		case inDst && s == d:
			fmt.Fprintf(&plan, "SAME\t%s\t%s\n", p, s)
			sames++
		default:
			fmt.Fprintf(&plan, "COPY\t%s\t%s\n", p, s)
			copies++
			n, err := copyFile(filepath.Join(srcRoot, filepath.FromSlash(p)), filepath.Join(outRoot, filepath.FromSlash(p)), buf)
			if err != nil {
				return err
			}
			copiedBytes += n
		}
	}

	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "src_files=%d\ndst_files=%d\ncopy=%d\ndelete=%d\nsame=%d\ncopied_bytes=%d\n",
		len(src), len(dst), copies, deletes, sames, copiedBytes)
	w.WriteString(plan.String())
	return nil
}

func main() {
	if len(os.Args) < 4 {
		fmt.Fprintln(os.Stderr, "usage: backup-sync source-dir destination-dir output-dir")
		os.Exit(2)
	}
	if err := run(os.Args[1], os.Args[2], os.Args[3]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
