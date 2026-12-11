// Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
//
// Approach: filepath.WalkDir visits every entry once, depth-first, without following symbolic
// links. The depth and the "/"-separated relative path come from the path below the root. A
// folder is empty when no entry named it as its parent, so the walk counts children per folder.
//
// Go notes: WalkDir hands out fs.DirEntry values from os.ReadDir; their Info() is filled from the
// directory listing itself (on Windows from FindFirstFileW-style data, on Unix one lstat), and
// file names are UTF-8 strings on every OS (Go converts the Windows UTF-16 names).
package main

import (
	"bufio"
	"cmp"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

// extension returns the lower-cased text after the last dot, or "(none)".
func extension(name string) string {
	dot := strings.LastIndexByte(name, '.')
	if dot <= 0 || dot == len(name)-1 {
		return "(none)"
	}
	return strings.ToLower(name[dot+1:])
}

func isASCII(s string) bool {
	for i := 0; i < len(s); i++ {
		if s[i] >= 0x80 {
			return false
		}
	}
	return true
}

type extTotal struct {
	ext          string
	files, bytes int64
}

func run(root string) error {
	var dirs, files, total, nonASCII int64
	maxDepth := 0
	largestPath, largestSize := "", int64(-1)
	byExt := map[string]*extTotal{}
	children := map[string]int{} // folder path -> number of entries in it

	err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if path == root {
			return nil
		}
		children[filepath.Dir(path)]++
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		rel = filepath.ToSlash(rel)
		maxDepth = max(maxDepth, strings.Count(rel, "/")+1)
		name := d.Name()
		if !isASCII(name) {
			nonASCII++
		}
		if d.IsDir() {
			dirs++
			children[path] += 0 // register the folder so an empty one is seen
			return nil
		}
		info, err := d.Info()
		if err != nil {
			return err
		}
		size := info.Size()
		files++
		total += size
		e := byExt[extension(name)]
		if e == nil {
			e = &extTotal{ext: extension(name)}
			byExt[e.ext] = e
		}
		e.files++
		e.bytes += size
		if size > largestSize {
			largestPath, largestSize = rel, size
		}
		return nil
	})
	if err != nil {
		return err
	}
	emptyDirs := 0
	for path, n := range children {
		if n == 0 && path != root {
			emptyDirs++
		}
	}

	exts := make([]*extTotal, 0, len(byExt))
	for _, e := range byExt {
		exts = append(exts, e)
	}
	slices.SortFunc(exts, func(a, b *extTotal) int {
		return cmp.Or(cmp.Compare(b.bytes, a.bytes), cmp.Compare(a.ext, b.ext))
	})

	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "dirs=%d\nfiles=%d\nbytes=%d\nempty_dirs=%d\nnon_ascii=%d\nmax_depth=%d\nlargest=%s %d\n",
		dirs, files, total, emptyDirs, nonASCII, maxDepth, largestPath, largestSize)
	for _, e := range exts[:min(10, len(exts))] {
		fmt.Fprintf(w, "ext=%s %d %d\n", e.ext, e.files, e.bytes)
	}
	return nil
}

func main() {
	if err := run(os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
