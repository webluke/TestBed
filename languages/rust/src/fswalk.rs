//! Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
//!
//! Approach: `std::fs::read_dir` with an explicit stack of (folder, relative path, depth). For
//! each entry, `DirEntry::file_type` says file or folder without following symbolic links, and
//! `DirEntry::metadata` gives the size (on Windows straight from the FindNextFileW data, on Unix
//! one lstat). A folder is empty when its listing yields no entries.
//!
//! Rust notes: file names are `OsString`s (UTF-16 on Windows, bytes on Unix). `to_string_lossy`
//! gives a valid Unicode name as `str` without loss; a name that is not valid Unicode would get
//! replacement characters, which this tree does not contain.

use std::collections::HashMap;
use std::env;
use std::fs;
use std::io::{self, BufWriter, Write};
use std::path::PathBuf;

/// Lower-cased text after the last dot, or "(none)".
fn extension(name: &str) -> String {
    match name.rfind('.') {
        Some(dot) if dot > 0 && dot < name.len() - 1 => name[dot + 1..].to_lowercase(),
        _ => "(none)".to_string(),
    }
}

fn main() -> io::Result<()> {
    let root = PathBuf::from(env::args().nth(1).expect("usage: fswalk root-path"));
    let (mut dirs, mut files, mut total, mut empty, mut non_ascii, mut max_depth) = (0u64, 0u64, 0u64, 0u64, 0u64, 0usize);
    let mut largest = (String::new(), 0u64);
    let mut have_largest = false;
    let mut by_ext: HashMap<String, (u64, u64)> = HashMap::new(); // ext -> (files, bytes)

    let mut stack: Vec<(PathBuf, String, usize)> = vec![(root, String::new(), 0)];
    while let Some((path, rel, depth)) = stack.pop() {
        let mut has_entries = false;
        for entry in fs::read_dir(&path)? {
            let entry = entry?;
            has_entries = true;
            let os_name = entry.file_name();
            let name = os_name.to_string_lossy();
            let child_rel = if rel.is_empty() { name.to_string() } else { format!("{rel}/{name}") };
            let d = depth + 1;
            max_depth = max_depth.max(d);
            if !name.is_ascii() {
                non_ascii += 1;
            }
            if entry.file_type()?.is_dir() {
                dirs += 1;
                stack.push((entry.path(), child_rel, d));
            } else {
                files += 1;
                let size = entry.metadata()?.len();
                total += size;
                let agg = by_ext.entry(extension(&name)).or_insert((0, 0));
                agg.0 += 1;
                agg.1 += size;
                if !have_largest || size > largest.1 {
                    largest = (child_rel, size);
                    have_largest = true;
                }
            }
        }
        if !has_entries && depth > 0 {
            empty += 1;
        }
    }

    let mut exts: Vec<(String, (u64, u64))> = by_ext.into_iter().collect();
    exts.sort_unstable_by(|a, b| b.1.1.cmp(&a.1.1).then(a.0.cmp(&b.0)));

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "dirs={dirs}\nfiles={files}\nbytes={total}\nempty_dirs={empty}")?;
    writeln!(out, "non_ascii={non_ascii}\nmax_depth={max_depth}\nlargest={} {}", largest.0, largest.1)?;
    for (ext, (n, bytes)) in exts.iter().take(10) {
        writeln!(out, "ext={ext} {n} {bytes}")?;
    }
    out.flush()
}
