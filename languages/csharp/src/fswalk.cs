// Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
//
// Approach: an explicit stack of (folder, depth); each folder is listed once with
// DirectoryInfo.EnumerateFileSystemInfos. The FileInfo objects it returns already carry the size
// from the directory listing (FindNextFileW on Windows), so no extra call per file is needed there.
// Folders that are reparse points (symbolic links, junctions) are counted but not entered.
//
// C# notes: EnumerationOptions.AttributesToSkip is set to 0 - the default skips Hidden and System
// entries, and on Linux/macOS .NET reports dot-files as Hidden. Paths are UTF-16 strings using the
// Win32 W APIs, so non-ASCII names need nothing special. System.Text.Ascii.IsValid tests a name.
using System.Text;

Console.OutputEncoding = Encoding.UTF8;

var root = new DirectoryInfo(args[0]);
var options = new EnumerationOptions { AttributesToSkip = 0, IgnoreInaccessible = false, RecurseSubdirectories = false };

long dirs = 0, files = 0, total = 0, empty = 0, nonAscii = 0;
int maxDepth = 0;
FileInfo? largest = null;
var byExt = new Dictionary<string, (long Files, long Bytes)>();

var stack = new Stack<(DirectoryInfo Dir, int Depth)>();
stack.Push((root, 0));
while (stack.Count > 0)
{
    var (dir, depth) = stack.Pop();
    bool hasEntries = false;
    int d = depth + 1;
    foreach (FileSystemInfo entry in dir.EnumerateFileSystemInfos("*", options))
    {
        hasEntries = true;
        maxDepth = Math.Max(maxDepth, d);
        if (!Ascii.IsValid(entry.Name)) nonAscii++;
        if (entry is DirectoryInfo sub)
        {
            dirs++;
            if ((sub.Attributes & FileAttributes.ReparsePoint) == 0)
                stack.Push((sub, d));
        }
        else
        {
            var file = (FileInfo)entry;
            long size = file.Length;
            files++;
            total += size;
            string ext = Extension(file.Name);
            var agg = byExt.GetValueOrDefault(ext);
            byExt[ext] = (agg.Files + 1, agg.Bytes + size);
            if (largest is null || size > largest.Length) largest = file;
        }
    }
    if (!hasEntries && depth > 0) empty++;
}

var sb = new StringBuilder();
sb.Append($"dirs={dirs}\nfiles={files}\nbytes={total}\nempty_dirs={empty}\n");
sb.Append($"non_ascii={nonAscii}\nmax_depth={maxDepth}\n");
string rel = largest is null ? "" : Path.GetRelativePath(root.FullName, largest.FullName).Replace('\\', '/');
sb.Append($"largest={rel} {largest?.Length ?? 0}\n");
foreach (var (ext, a) in byExt.OrderByDescending(kv => kv.Value.Bytes).ThenBy(kv => kv.Key, StringComparer.Ordinal).Take(10))
    sb.Append($"ext={ext} {a.Files} {a.Bytes}\n");
Console.Out.Write(sb.ToString());

// The part after the last '.', lower-cased; "(none)" if there is no dot, the only dot is the
// first character, or the name ends with a dot.
static string Extension(string name)
{
    int dot = name.LastIndexOf('.');
    return dot <= 0 || dot == name.Length - 1 ? "(none)" : name[(dot + 1)..].ToLowerInvariant();
}
