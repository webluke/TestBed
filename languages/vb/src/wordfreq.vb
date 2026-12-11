' Task: wordfreq - count lower-cased ASCII words in a text file and print the 10 most frequent.
'
' Approach: read the whole file into a Byte(), lower-case ASCII letters in place, then scan it once.
' Each maximal run of letters becomes a String key in a Dictionary(Of String, Integer). The
' distinct words are sorted by count descending, then by word with String.CompareOrdinal
' (byte order for ASCII), and the first 10 are printed.
'
' VB.NET notes: VB cannot declare Span(Of T) locals (ref structs are restricted), so unlike the C#
' version each word occurrence is materialised as a String via Encoding.ASCII.GetString before the
' dictionary lookup. Output is gathered in a StringBuilder and written once.
Imports System.IO
Imports System.Text

Module Program
    Private Function IsLetter(b As Byte) As Boolean
        Return (b >= AscW("a"c) AndAlso b <= AscW("z"c)) OrElse (b >= AscW("A"c) AndAlso b <= AscW("Z"c))
    End Function

    Sub Main(args As String())
        Dim data = File.ReadAllBytes(args(0))
        For i = 0 To data.Length - 1
            If data(i) >= AscW("A"c) AndAlso data(i) <= AscW("Z"c) Then data(i) = data(i) Or CByte(&H20)
        Next

        Dim counts As New Dictionary(Of String, Integer)()
        Dim total As Long = 0
        Dim pos = 0
        Do While pos < data.Length
            If Not IsLetter(data(pos)) Then
                pos += 1
                Continue Do
            End If
            Dim start = pos
            Do While pos < data.Length AndAlso IsLetter(data(pos))
                pos += 1
            Loop
            Dim word = Encoding.ASCII.GetString(data, start, pos - start)
            Dim count As Integer
            counts.TryGetValue(word, count)
            counts(word) = count + 1
            total += 1
        Loop

        Dim entries = counts.ToArray()
        Array.Sort(entries, Function(x, y)
                                If x.Value <> y.Value Then Return y.Value.CompareTo(x.Value)
                                Return String.CompareOrdinal(x.Key, y.Key)
                            End Function)

        Dim output As New StringBuilder()
        output.Append("total=").Append(total).Append(vbLf)
        output.Append("unique=").Append(counts.Count).Append(vbLf)
        For Each entry In entries.Take(10)
            output.Append(entry.Key).Append(" "c).Append(entry.Value).Append(vbLf)
        Next
        Console.Out.Write(output.ToString())
    End Sub
End Module
