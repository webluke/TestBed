' Task: sort - generate N LCG integers into a List(Of Integer), sort with the standard sort, print stats.
'
' Approach: List(Of Integer).Add for every value (the growable list the spec asks for), then
' List.Sort(), the runtime's introsort. The checksum sum((v mod 1000) * (i mod 1000)) is a Long.
'
' VB.NET notes: every LCG value is < 2^31, so Integer holds the elements; the LCG state is a Long
' because state * 48271 needs up to 47 bits.
Imports System.Globalization

Module Program
    Sub Main(args As String())
        Dim n = Integer.Parse(args(0), CultureInfo.InvariantCulture)

        Dim values As New List(Of Integer)()
        Dim state As Long = 12345
        For i = 1 To n
            state = state * 48271 Mod 2147483647
            values.Add(CInt(state))
        Next

        values.Sort()

        Dim checksum As Long = 0
        For i = 0 To values.Count - 1
            checksum += (values(i) Mod 1000) * (i Mod 1000)
        Next

        Console.WriteLine($"min={values(0)}")
        Console.WriteLine($"max={values(values.Count - 1)}")
        Console.WriteLine($"median={values(n \ 2)}")
        Console.WriteLine($"checksum={checksum}")
    End Sub
End Module
