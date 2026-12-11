' Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5); print stats.
'
' Approach: the whole PPM is read into a Byte() and its ASCII header parsed by hand. Gray values are
' (299R + 587G + 114B) \ 1000 in integer math. The blur is separable: a horizontal 3-tap sum per row
' (clamped at the ends), then a vertical 3-tap sum of those rows (clamped at the top and bottom),
' integer-divided by 9. That equals the direct 9-neighbour sum, with a third of the work.
'
' VB.NET notes: "\" is integer division ("/" would produce a Double). Images are flat arrays indexed
' y*w + x. The PGM header is written as ASCII bytes, then the pixel buffer, through one FileStream.
Imports System.Globalization
Imports System.IO
Imports System.Text

Module Program
    Private Function IsSpace(b As Byte) As Boolean
        Return b = 32 OrElse b = 9 OrElse b = 13 OrElse b = 10
    End Function

    ''' <summary>Returns the next whitespace-separated ASCII token and leaves pos on the byte after it.</summary>
    Private Function NextToken(data As Byte(), ByRef pos As Integer) As String
        Do While IsSpace(data(pos))
            pos += 1
        Loop
        Dim start = pos
        Do While Not IsSpace(data(pos))
            pos += 1
        Loop
        Return Encoding.ASCII.GetString(data, start, pos - start)
    End Function

    Sub Main(args As String())
        Dim ppm = File.ReadAllBytes(args(0))
        Dim pos = 0
        If NextToken(ppm, pos) <> "P6" Then Throw New InvalidDataException("not a binary PPM (P6)")
        Dim w = Integer.Parse(NextToken(ppm, pos), CultureInfo.InvariantCulture)
        Dim h = Integer.Parse(NextToken(ppm, pos), CultureInfo.InvariantCulture)
        NextToken(ppm, pos)                       ' maxval, always 255
        pos += 1                                  ' exactly one whitespace byte before the pixels

        ' 1) grayscale
        Dim gray(w * h - 1) As Integer
        For i = 0 To gray.Length - 1
            Dim p = pos + 3 * i
            gray(i) = (299 * ppm(p) + 587 * ppm(p + 1) + 114 * ppm(p + 2)) \ 1000
        Next

        ' 2) horizontal 3-tap sums, clamped at the left and right edges
        Dim hsum(w * h - 1) As Integer
        For y = 0 To h - 1
            Dim row = y * w
            For x = 0 To w - 1
                hsum(row + x) = gray(row + Math.Max(x - 1, 0)) + gray(row + x) + gray(row + Math.Min(x + 1, w - 1))
            Next
        Next

        ' 3) vertical 3-tap sums, clamped at the top and bottom, then \ 9
        Dim output(w * h - 1) As Byte
        For y = 0 To h - 1
            Dim up = Math.Max(y - 1, 0) * w
            Dim mid = y * w
            Dim down = Math.Min(y + 1, h - 1) * w
            For x = 0 To w - 1
                output(mid + x) = CByte((hsum(up + x) + hsum(mid + x) + hsum(down + x)) \ 9)
            Next
        Next

        ' 4) write the PGM
        Using file = System.IO.File.Create(args(1))
            Dim header = Encoding.ASCII.GetBytes($"P5{vbLf}{w} {h}{vbLf}255{vbLf}")
            file.Write(header, 0, header.Length)
            file.Write(output, 0, output.Length)
        End Using

        ' 5) statistics
        Dim sum As Long = 0, weighted As Long = 0
        For i = 0 To output.Length - 1
            sum += output(i)
            weighted += output(i) * CLng(i Mod 251 + 1)
        Next

        Console.WriteLine($"width={w}")
        Console.WriteLine($"height={h}")
        Console.WriteLine($"sum={sum}")
        Console.WriteLine($"weighted={weighted}")
    End Sub
End Module
