' Task: backup-sync - hash a source and a destination folder tree, print a sync plan and copy the
' new and changed files into an output folder.
'
' Approach: list every regular file of both trees recursively, hash each one with SHA-256, merge
' the two path -> hash maps into COPY / DELETE / SAME plan lines sorted by path, then copy the
' COPY files (creating folders as needed). Single-threaded.
'
' VB.NET notes: Directory.EnumerateFiles with EnumerationOptions (RecurseSubdirectories,
' AttributesToSkip = 0; the default skips Hidden/System entries, and on Linux/macOS .NET marks
' dot-files as Hidden). SHA256.HashData(Stream) from System.Security.Cryptography hashes a file in
' chunks (the OS crypto library underneath: CNG on Windows, OpenSSL on Linux, CommonCrypto on
' macOS); Convert.ToHexStringLower formats it. Paths are made relative with Path.GetRelativePath
' and given "/" separators, then sorted with StringComparer.Ordinal (UTF-16 order, equal to UTF-8
' byte order for names without characters above U+D7FF, as the spec guarantees). File.Copy copies
' the content. My.Computer.FileSystem is not used (not generated in SDK-style console projects).
Imports System.IO
Imports System.Security.Cryptography
Imports System.Text

Module Program
    ''' <summary>Relative path ("/" separators) -> SHA-256 (lower-case hex) of every file under root.</summary>
    Private Function HashTree(root As String) As Dictionary(Of String, String)
        Dim options As New EnumerationOptions With {.RecurseSubdirectories = True, .AttributesToSkip = 0}
        Dim hashes As New Dictionary(Of String, String)(StringComparer.Ordinal)
        For Each file In Directory.EnumerateFiles(root, "*", options)
            Using stream As New FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16)
                Dim rel = Path.GetRelativePath(root, file).Replace(Path.DirectorySeparatorChar, "/"c)
                hashes(rel) = Convert.ToHexStringLower(SHA256.HashData(stream))
            End Using
        Next
        Return hashes
    End Function

    Sub Main(args As String())
        Dim srcRoot = args(0), dstRoot = args(1), outRoot = args(2)
        Dim src = HashTree(srcRoot)
        Dim dst = HashTree(dstRoot)

        Dim paths As New SortedSet(Of String)(src.Keys, StringComparer.Ordinal)
        paths.UnionWith(dst.Keys)

        Dim plan As New StringBuilder()
        Dim copy = 0, delete = 0, same = 0
        Dim copiedBytes As Long = 0
        Directory.CreateDirectory(outRoot)
        For Each rel In paths
            Dim srcHash As String = Nothing, dstHash As String = Nothing
            Dim inSrc = src.TryGetValue(rel, srcHash), inDst = dst.TryGetValue(rel, dstHash)
            If inSrc AndAlso inDst AndAlso srcHash = dstHash Then
                same += 1
                plan.Append($"SAME{vbTab}{rel}{vbTab}{srcHash}{vbLf}")
            ElseIf inSrc Then
                copy += 1
                plan.Append($"COPY{vbTab}{rel}{vbTab}{srcHash}{vbLf}")
                Dim fromPath = Path.Combine(srcRoot, rel), toPath = Path.Combine(outRoot, rel)
                Directory.CreateDirectory(Path.GetDirectoryName(toPath))
                File.Copy(fromPath, toPath)
                copiedBytes += New FileInfo(fromPath).Length
            Else
                delete += 1
                plan.Append($"DELETE{vbTab}{rel}{vbTab}{dstHash}{vbLf}")
            End If
        Next

        Using stdout As New StreamWriter(Console.OpenStandardOutput(), New UTF8Encoding(False))
            stdout.Write($"src_files={src.Count}{vbLf}dst_files={dst.Count}{vbLf}copy={copy}{vbLf}delete={delete}{vbLf}" &
                         $"same={same}{vbLf}copied_bytes={copiedBytes}{vbLf}")
            stdout.Write(plan.ToString())
        End Using
    End Sub
End Module
