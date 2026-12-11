' Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
'
' Approach: an explicit stack of (folder, depth); each folder is listed once with
' DirectoryInfo.EnumerateFileSystemInfos. The FileInfo objects it returns already carry the size
' from the directory listing (FindNextFileW on Windows), so no extra call per file is needed there.
' Folders that are reparse points (symbolic links, junctions) are counted but not entered.
'
' VB.NET notes: EnumerationOptions.AttributesToSkip is set to 0 - the default skips Hidden and
' System entries, and on Linux/macOS .NET reports dot-files as Hidden. (VB's My.Computer.FileSystem
' is not used: it is not available in SDK-style console projects and would add nothing here.)
' System.Text.Ascii.IsValid tests a name for non-ASCII characters.
Imports System.IO
Imports System.Text

Module Program
    ' The part after the last ".", lower-cased; "(none)" if there is no dot, the only dot is the
    ' first character, or the name ends with a dot.
    Private Function Extension(name As String) As String
        Dim dot = name.LastIndexOf("."c)
        If dot <= 0 OrElse dot = name.Length - 1 Then Return "(none)"
        Return name.Substring(dot + 1).ToLowerInvariant()
    End Function

    Sub Main(args As String())
        Console.OutputEncoding = Encoding.UTF8

        Dim root As New DirectoryInfo(args(0))
        Dim options As New EnumerationOptions With {.AttributesToSkip = 0, .IgnoreInaccessible = False, .RecurseSubdirectories = False}

        Dim dirs As Long = 0, files As Long = 0, total As Long = 0, empty As Long = 0, nonAscii As Long = 0
        Dim maxDepth = 0
        Dim largest As FileInfo = Nothing
        Dim byExt As New Dictionary(Of String, (Files As Long, Bytes As Long))()

        Dim stack As New Stack(Of (Dir As DirectoryInfo, Depth As Integer))()
        stack.Push((root, 0))
        Do While stack.Count > 0
            Dim current = stack.Pop()
            Dim hasEntries = False
            Dim d = current.Depth + 1
            For Each entry In current.Dir.EnumerateFileSystemInfos("*", options)
                hasEntries = True
                maxDepth = Math.Max(maxDepth, d)
                If Not Ascii.IsValid(entry.Name) Then nonAscii += 1
                Dim subDir = TryCast(entry, DirectoryInfo)
                If subDir IsNot Nothing Then
                    dirs += 1
                    If (subDir.Attributes And FileAttributes.ReparsePoint) = 0 Then stack.Push((subDir, d))
                Else
                    Dim file = DirectCast(entry, FileInfo)
                    Dim size = file.Length
                    files += 1
                    total += size
                    Dim ext = Extension(file.Name)
                    Dim agg = byExt.GetValueOrDefault(ext)
                    byExt(ext) = (agg.Files + 1, agg.Bytes + size)
                    If largest Is Nothing OrElse size > largest.Length Then largest = file
                End If
            Next
            If Not hasEntries AndAlso current.Depth > 0 Then empty += 1
        Loop

        Dim sb As New StringBuilder()
        sb.Append($"dirs={dirs}" & vbLf & $"files={files}" & vbLf & $"bytes={total}" & vbLf & $"empty_dirs={empty}" & vbLf)
        sb.Append($"non_ascii={nonAscii}" & vbLf & $"max_depth={maxDepth}" & vbLf)
        Dim rel = If(largest Is Nothing, "", Path.GetRelativePath(root.FullName, largest.FullName).Replace("\"c, "/"c))
        sb.Append($"largest={rel} {If(largest Is Nothing, 0, largest.Length)}" & vbLf)
        For Each kv In byExt.OrderByDescending(Function(e) e.Value.Bytes).ThenBy(Function(e) e.Key, StringComparer.Ordinal).Take(10)
            sb.Append($"ext={kv.Key} {kv.Value.Files} {kv.Value.Bytes}" & vbLf)
        Next
        Console.Out.Write(sb.ToString())
    End Sub
End Module
