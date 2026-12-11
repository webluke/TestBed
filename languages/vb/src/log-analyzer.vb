' Task: log-analyzer - web access log analysis (combined log format + response time in us).
'
' Approach: streams the log line by line (StreamReader.ReadLine) and matches every line against
' the spec's regular expression; lines that don't match, or whose month name is unknown, are
' malformed. Per-URL response times are kept in List(Of Integer) (the exact nearest-rank p95 needs
' them all); everything else is counters. Results are sorted at the end and printed in one write.
'
' VB.NET notes: System.Text.RegularExpressions with RegexOptions.Compiled (the expression is
' compiled to IL at start-up). C#'s [GeneratedRegex] source generator is C#-only, so VB cannot
' use it. RegexOptions.CultureInvariant; .NET's \d also matches non-ASCII digits, which cannot
' occur in this ASCII input. The anchors are \A and \z, because .NET's $ also matches before a
' final newline. Hour keys and URLs are compared with StringComparer.Ordinal (ASCII: byte order).
Imports System.Globalization
Imports System.IO
Imports System.Text
Imports System.Text.RegularExpressions

Module Program
    Private Const MinP95Requests As Integer = 20
    Private ReadOnly Months As String() = {"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"}

    ''' <summary>The spec's expression, anchored to the whole line.</summary>
    Private ReadOnly LinePattern As New Regex(
        "\A(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] " &
        """([A-Z]+) (\S+) (HTTP/\d\.\d)"" ([1-5]\d\d) (\d+|-) ""([^""]*)"" ""([^""]*)"" (\d+)\z",
        RegexOptions.Compiled Or RegexOptions.CultureInvariant)

    ''' <summary>count/total as a percentage with two decimals, rounded half-up in integer arithmetic.</summary>
    Private Function Percent(count As Long, total As Long) As String
        Dim h = If(total = 0, 0L, (count * 20000 + total) \ (2 * total))
        Return $"{h \ 100}.{h Mod 100:D2}"
    End Function

    Sub Main(args As String())
        Dim lines As Long = 0, malformed As Long = 0, totalBytes As Long = 0
        Dim ips As New HashSet(Of String)()
        Dim statusClass(5) As Long
        Dim hours As New Dictionary(Of String, Long)()
        Dim times As New Dictionary(Of String, List(Of Integer))()

        Using reader As New StreamReader(args(0), Encoding.ASCII, False, 1 << 16)
            Dim text = reader.ReadLine()
            Do While text IsNot Nothing
                lines += 1
                Dim m = LinePattern.Match(text)
                Dim month = If(m.Success, Array.IndexOf(Months, m.Groups(4).Value) + 1, 0)
                If month = 0 Then
                    malformed += 1
                Else
                    Dim g = m.Groups
                    ips.Add(g(1).Value)
                    statusClass(AscW(g(13).Value(0)) - AscW("0"c)) += 1
                    If g(14).Value <> "-" Then totalBytes += Long.Parse(g(14).Value, CultureInfo.InvariantCulture)
                    Dim key = $"{g(5).Value}-{month:D2}-{g(3).Value}T{g(6).Value}"
                    Dim count As Long
                    hours.TryGetValue(key, count)
                    hours(key) = count + 1
                    Dim target = g(11).Value
                    Dim q = target.IndexOf("?"c)
                    Dim url = If(q < 0, target, target.Substring(0, q))
                    Dim bucket As List(Of Integer) = Nothing
                    If Not times.TryGetValue(url, bucket) Then
                        bucket = New List(Of Integer)()
                        times(url) = bucket
                    End If
                    bucket.Add(Integer.Parse(g(17).Value, CultureInfo.InvariantCulture))
                End If
                text = reader.ReadLine()
            Loop
        End Using

        Dim requests = lines - malformed
        Dim sb As New StringBuilder()
        sb.Append($"lines={lines}" & vbLf & $"requests={requests}" & vbLf & $"malformed={malformed}" & vbLf &
                  $"unique_ips={ips.Count}" & vbLf & $"bytes={totalBytes}" & vbLf)
        For c = 1 To 5
            sb.Append($"status {c}xx {statusClass(c)} {Percent(statusClass(c), requests)}" & vbLf)
        Next
        For Each kv In hours.OrderBy(Function(e) e.Key, StringComparer.Ordinal)
            sb.Append($"hour {kv.Key} {kv.Value}" & vbLf)
        Next

        Dim rank = 0
        For Each kv In times.OrderByDescending(Function(e) e.Value.Count).ThenBy(Function(e) e.Key, StringComparer.Ordinal).Take(10)
            rank += 1
            sb.Append($"top_count {rank} {kv.Value.Count} {kv.Key}" & vbLf)
        Next

        Dim p95 As New List(Of (P95 As Integer, Count As Integer, Url As String))()
        For Each kv In times
            Dim ts = kv.Value
            If ts.Count < MinP95Requests Then Continue For
            ts.Sort()
            p95.Add((ts((95 * ts.Count + 99) \ 100 - 1), ts.Count, kv.Key))   ' nearest rank: ceil(0.95 n)
        Next
        rank = 0
        For Each t In p95.OrderByDescending(Function(e) e.P95).ThenBy(Function(e) e.Url, StringComparer.Ordinal).Take(10)
            rank += 1
            sb.Append($"top_p95 {rank} {t.P95} {t.Count} {t.Url}" & vbLf)
        Next
        Console.Out.Write(sb.ToString())
    End Sub
End Module
