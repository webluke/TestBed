' Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5); print stats.
'
' Third-party variant image-magicknet: Magick.NET 15 (ImageMagick 7, Q8) decodes the PPM and
' encodes the PGM. New MagickImage(path) reads the P6 file; GetPixels().ToByteArray("RGB") gives its
' interleaved RGB bytes. The output bytes go back in as a raw 8-bit gray image (MagickReadSettings,
' Format Gray) and Write(..., MagickFormat.Pgm) writes "P5\n<w> <h>\n255\n" and the pixels
' (ImageMagick adds a "#" comment line only when the image has a comment property). Grayscale and
' blur stay hand-written: ImageMagick's Grayscale and Convolve compute in floating point and round
' differently from the spec's integer formulas.
'
' Approach: gray values are (299R + 587G + 114B) \ 1000 in integer math. The blur is separable: a horizontal 3-tap sum per row
' (clamped at the ends), then a vertical 3-tap sum of those rows (clamped at the top and bottom),
' integer-divided by 9. That equals the direct 9-neighbour sum, with a third of the work.
'
' VB.NET notes: "\" is integer division ("/" would produce a Double). Images are flat arrays indexed
' y*w + x. Magick.NET 14+ uses UInteger for image sizes.
Imports System.IO
Imports ImageMagick

Module Program
    Sub Main(args As String())
        Dim w, h As Integer
        Dim rgb As Byte()
        Using input As New MagickImage(args(0))
            If input.Format <> MagickFormat.Ppm Then Throw New InvalidDataException("not a binary PPM (P6)")
            w = CInt(input.Width)
            h = CInt(input.Height)
            Using pixels = input.GetPixels()
                rgb = pixels.ToByteArray(PixelMapping.RGB)
            End Using
        End Using

        ' 1) grayscale
        Dim gray(w * h - 1) As Integer
        For i = 0 To gray.Length - 1
            Dim p = 3 * i
            gray(i) = (299 * CInt(rgb(p)) + 587 * CInt(rgb(p + 1)) + 114 * CInt(rgb(p + 2))) \ 1000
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

        ' 4) write the PGM with Magick.NET: the output bytes as a raw 8-bit gray image
        Using pgm As New MagickImage(output, New MagickReadSettings With {.Width = CUInt(w), .Height = CUInt(h), .Format = MagickFormat.Gray, .Depth = 8})
            pgm.Write(args(1), MagickFormat.Pgm)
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
