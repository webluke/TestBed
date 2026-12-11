// Task: backup-sync - hash a source and a destination folder tree, print a sync plan and copy the
// new and changed files into an output folder.
//
// Approach: list every regular file of both trees recursively, hash each one with SHA-256, merge
// the two path -> hash maps into COPY / DELETE / SAME plan lines sorted by path, then copy the
// COPY files (creating folders as needed). Single-threaded.
//
// C# notes: Directory.EnumerateFiles with EnumerationOptions { RecurseSubdirectories = true,
// AttributesToSkip = 0 } (the default skips Hidden/System entries, and on Linux/macOS .NET marks
// dot-files as Hidden). SHA256.HashData(Stream) from System.Security.Cryptography hashes a file in
// chunks (the OS crypto library underneath: CNG on Windows, OpenSSL on Linux, CommonCrypto on
// macOS); Convert.ToHexStringLower formats it. Paths are made relative with Path.GetRelativePath
// and given '/' separators; they are sorted with StringComparer.Ordinal (UTF-16 order, equal to
// UTF-8 byte order for names without characters above U+D7FF, as the spec guarantees).
// File.Copy copies the content (it also copies timestamps/attributes, which the task ignores).
using System.Security.Cryptography;
using System.Text;

string srcRoot = args[0], dstRoot = args[1], outRoot = args[2];
var src = HashTree(srcRoot);
var dst = HashTree(dstRoot);

var paths = new SortedSet<string>(src.Keys, StringComparer.Ordinal);
paths.UnionWith(dst.Keys);

var plan = new StringBuilder();
int copy = 0, delete = 0, same = 0;
long copiedBytes = 0;
Directory.CreateDirectory(outRoot);
foreach (var path in paths)
{
    bool inSrc = src.TryGetValue(path, out var srcHash), inDst = dst.TryGetValue(path, out var dstHash);
    if (inSrc && inDst && srcHash == dstHash)
    {
        same++;
        plan.Append($"SAME\t{path}\t{srcHash}\n");
    }
    else if (inSrc)
    {
        copy++;
        plan.Append($"COPY\t{path}\t{srcHash}\n");
        string from = Path.Combine(srcRoot, path), to = Path.Combine(outRoot, path);
        Directory.CreateDirectory(Path.GetDirectoryName(to)!);
        File.Copy(from, to);
        copiedBytes += new FileInfo(from).Length;
    }
    else
    {
        delete++;
        plan.Append($"DELETE\t{path}\t{dstHash}\n");
    }
}

var stdout = new StreamWriter(Console.OpenStandardOutput(), new UTF8Encoding(false));
stdout.Write($"src_files={src.Count}\ndst_files={dst.Count}\ncopy={copy}\ndelete={delete}\nsame={same}\ncopied_bytes={copiedBytes}\n");
stdout.Write(plan.ToString());
stdout.Flush();

/// <summary>Relative path ('/' separators) -> SHA-256 (lower-case hex) of every file under root.</summary>
static Dictionary<string, string> HashTree(string root)
{
    var options = new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = 0 };
    var hashes = new Dictionary<string, string>(StringComparer.Ordinal);
    foreach (var file in Directory.EnumerateFiles(root, "*", options))
    {
        using var stream = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16);
        string rel = Path.GetRelativePath(root, file).Replace(Path.DirectorySeparatorChar, '/');
        hashes[rel] = Convert.ToHexStringLower(SHA256.HashData(stream));
    }
    return hashes;
}
