// Task: fswalk - walk a directory tree recursively and report counts, sizes, empty folders,
// non-ASCII names, the deepest level and bytes per file extension.
//
// Approach: an explicit stack of (path, relative path, depth). Each folder is listed with
// Foundation's FileManager.contentsOfDirectory(atPath:), and every entry's type and size come
// from FileManager.attributesOfItem(atPath:), which does not follow symbolic links. A folder whose
// listing is empty counts as an empty folder.
//
// Swift notes: Foundation uses the Unicode (W) directory APIs on Windows, so names like `資料_40`
// work. FileManager.enumerator(atPath:) would be the shortest code, but in swift-corelibs-foundation
// on Windows it was about 4x slower than listing each folder (it re-resolves every path), so the
// walk is done by hand; paths are joined with "/" (Windows accepts it). "Non-ASCII" is checked on
// the UTF-8 bytes (any byte >= 0x80). The extension is lower-cased with String.lowercased(), which
// is Unicode-aware.

import Foundation

func fileExtension(_ name: String) -> String {
    guard let dot = name.lastIndex(of: "."), dot != name.startIndex, name.index(after: dot) != name.endIndex else {
        return "(none)"
    }
    return name[name.index(after: dot)...].lowercased()
}

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write("usage: fswalk root-path\n".data(using: .utf8)!)
    exit(1)
}

let fileManager = FileManager.default
var dirs = 0, files = 0, totalBytes = 0, emptyDirs = 0, nonAscii = 0, maxDepth = 0
var largest = (path: "", size: -1)
var byExtension: [String: (count: Int, bytes: Int)] = [:]
var stack = [(path: CommandLine.arguments[1], relative: "", depth: 0)]

while let folder = stack.popLast() {
    let names = try fileManager.contentsOfDirectory(atPath: folder.path)
    if names.isEmpty && folder.depth > 0 { emptyDirs += 1 }
    for name in names {
        let path = folder.path + "/" + name
        let relative = folder.depth == 0 ? name : folder.relative + "/" + name
        let depth = folder.depth + 1
        maxDepth = max(maxDepth, depth)
        if name.utf8.contains(where: { $0 >= 0x80 }) { nonAscii += 1 }

        let attributes = try fileManager.attributesOfItem(atPath: path)
        if attributes[.type] as? FileAttributeType == .typeDirectory {
            dirs += 1
            stack.append((path, relative, depth))
        } else {
            files += 1
            let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
            totalBytes += size
            let ext = fileExtension(name)
            byExtension[ext, default: (0, 0)].count += 1
            byExtension[ext, default: (0, 0)].bytes += size
            if size > largest.size { largest = (relative, size) }
        }
    }
}

var out = """
dirs=\(dirs)
files=\(files)
bytes=\(totalBytes)
empty_dirs=\(emptyDirs)
non_ascii=\(nonAscii)
max_depth=\(maxDepth)
largest=\(largest.path) \(largest.size)

"""
let ranked = byExtension.sorted { a, b in
    a.value.bytes != b.value.bytes ? a.value.bytes > b.value.bytes : a.key.utf8.lexicographicallyPrecedes(b.key.utf8)
}
for (ext, total) in ranked.prefix(10) { out += "ext=\(ext) \(total.count) \(total.bytes)\n" }
FileHandle.standardOutput.write(out.data(using: .utf8)!)
