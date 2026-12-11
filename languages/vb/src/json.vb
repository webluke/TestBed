' Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
'
' Approach: System.Text.Json's JsonDocument parses the whole file (read as UTF-8 bytes) into a
' read-only DOM; one pass over "records" collects the counts, the score sum, the tag and city
' sets and the active high scorers. The result file is written with Utf8JsonWriter.
'
' VB.NET notes: the same System.Text.Json types as C#; VB has no JSON literals or serializer
' sugar of its own. .NET strings are UTF-16, so note lengths are counted with EnumerateRunes()
' (a surrogate pair is one Rune = one code point). Names are ordered with StringComparer.Ordinal
' (UTF-16 order), which equals code-point order unless astral characters meet U+E000..U+FFFF;
' no city name here has either. Console.OutputEncoding is UTF-8 so "Zürich" survives on Windows.
Imports System.Globalization
Imports System.IO
Imports System.Text
Imports System.Text.Json

Module Program
    Sub Main(args As String())
        Console.OutputEncoding = Encoding.UTF8

        Dim count = 0, active = 0
        Dim noteCodepoints As Long = 0
        Dim scoreSum As Double = 0
        Dim tags As New HashSet(Of String)()
        Dim cities As New Dictionary(Of String, Integer)()
        Dim picked As New List(Of (Id As Long, Name As String, City As String, Score As Double))()

        Using doc = JsonDocument.Parse(File.ReadAllBytes(args(0)))
            For Each r In doc.RootElement.GetProperty("records").EnumerateArray()
                count += 1
                Dim isActive = r.GetProperty("active").GetBoolean()
                Dim score = r.GetProperty("score").GetDouble()
                Dim city = r.GetProperty("address").GetProperty("city").GetString()
                If isActive Then active += 1
                scoreSum += score
                For Each t In r.GetProperty("tags").EnumerateArray()
                    tags.Add(t.GetString())
                Next
                Dim notes = r.GetProperty("notes")
                If notes.ValueKind = JsonValueKind.String Then
                    For Each rune In notes.GetString().EnumerateRunes()
                        noteCodepoints += 1
                    Next
                End If
                cities(city) = cities.GetValueOrDefault(city) + 1
                If isActive AndAlso score >= 90 Then
                    picked.Add((r.GetProperty("id").GetInt64(), r.GetProperty("name").GetString(), city, score))
                End If
            Next
        End Using

        picked.Sort(Function(a, b) If(a.Score <> b.Score, b.Score.CompareTo(a.Score), a.Id.CompareTo(b.Id)))
        Using fs = File.Create(args(1)), w As New Utf8JsonWriter(fs)
            w.WriteStartArray()
            For Each p In picked
                w.WriteStartObject()
                w.WriteNumber("id", p.Id)
                w.WriteString("name", p.Name)
                w.WriteString("city", p.City)
                w.WriteNumber("score", p.Score)
                w.WriteEndObject()
            Next
            w.WriteEndArray()
        End Using

        Dim sb As New StringBuilder()
        sb.Append($"records={count}" & vbLf)
        sb.Append($"active={active}" & vbLf)
        sb.Append($"score_sum={scoreSum.ToString("F2", CultureInfo.InvariantCulture)}" & vbLf)
        sb.Append($"unique_tags={tags.Count}" & vbLf)
        sb.Append($"note_codepoints={noteCodepoints}" & vbLf)
        Dim top = cities.OrderByDescending(Function(kv) kv.Value).ThenBy(Function(kv) kv.Key, StringComparer.Ordinal).Take(5)
        For Each kv In top
            sb.Append($"city={kv.Key} {kv.Value}" & vbLf)
        Next
        Console.Out.Write(sb.ToString())
    End Sub
End Module
