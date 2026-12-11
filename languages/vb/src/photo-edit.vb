' Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
' maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
'
' Approach: the PPM is read into a Byte() (interleaved RGB) and its ASCII header parsed by hand.
' Brightness +20 and contrast x1.2 are both per-value functions, so they are applied together to
' every channel value through one 256-entry tone curve (brightness first, then contrast, as the
' spec orders them). The blur is separable over the whole image, each channel separately with
' edges clamped: a horizontal [1 4 6 4 1] pass into an Integer() (sums up to 4080), then a vertical
' pass (sums up to 65280), rounded once at the end with (sum + 128) \ 256. The crop copies row
' slices with Buffer.BlockCopy.
' GUI: Windows Forms (GUI tier 2): the cropped image goes into a System.Drawing.Bitmap
' (Format24bppRgb, filled through LockBits; GDI+ stores rows as BGR with a 4-byte-aligned stride)
' shown 1:1 by a PictureBox in a Form titled "Photo". After the Shown event, Refresh() +
' Application.DoEvents() (first paint, as in ui-window); the centre pixel is read back from that
' Bitmap with GetPixel.
'
' VB.NET notes: same design as the C# version, but VB has no Span(Of T), so images are flat arrays
' indexed with row offsets. Integer division is "\" (VB's "/" is floating-point division), and
' Math.Clamp keeps the edge coordinates inside the image. WinForms exists on Windows only and needs
' an STA thread (<STAThread> Sub Main); the program stays a console-subsystem exe so stdout
' reaches the harness.
Imports System.Drawing
Imports System.Drawing.Imaging
Imports System.Globalization
Imports System.IO
Imports System.Runtime.InteropServices
Imports System.Text
Imports System.Windows.Forms

Module Program
    <STAThread>
    Sub Main(args As String())
        Dim inv = CultureInfo.InvariantCulture
        Dim cx = Integer.Parse(args(2), inv), cy = Integer.Parse(args(3), inv)
        Dim cw = Integer.Parse(args(4), inv), ch = Integer.Parse(args(5), inv)

        ' 1. Parse the P6 PPM.
        Dim ppm = File.ReadAllBytes(args(0))
        Dim pos = 0
        If NextToken(ppm, pos) <> "P6" Then Throw New InvalidDataException("not a binary PPM (P6)")
        Dim w = Integer.Parse(NextToken(ppm, pos), inv)
        Dim h = Integer.Parse(NextToken(ppm, pos), inv)
        NextToken(ppm, pos)                                   ' maxval, always 255
        pos += 1                                              ' exactly one whitespace byte
        Dim stride = w * 3
        Dim image(stride * h - 1) As Byte
        Buffer.BlockCopy(ppm, pos, image, 0, image.Length)

        ' 2 + 3. Brightness +20, then contrast x1.2 around 128, as one tone curve.
        Dim curve(255) As Byte
        For v = 0 To 255
            Dim t = 6 * Math.Min(255, v + 20) - 128
            curve(v) = CByte(If(t <= 0, 0, Math.Min(255, t \ 5)))
        Next
        For i = 0 To image.Length - 1
            image(i) = curve(image(i))
        Next

        ' 4. Gaussian blur 5x5 (separable), edges clamped.
        Dim k = {1, 4, 6, 4, 1}
        Dim hsum(image.Length - 1) As Integer
        For y = 0 To h - 1
            Dim row = y * stride
            For x = 0 To w - 1
                For c = 0 To 2
                    Dim s = 0
                    For d = -2 To 2
                        s += k(d + 2) * image(row + Math.Clamp(x + d, 0, w - 1) * 3 + c)
                    Next
                    hsum(row + x * 3 + c) = s
                Next
            Next
        Next
        Dim blurred(image.Length - 1) As Byte
        For y = 0 To h - 1
            Dim row = y * stride
            For i = 0 To stride - 1
                Dim s = 0
                For d = -2 To 2
                    s += k(d + 2) * hsum(Math.Clamp(y + d, 0, h - 1) * stride + i)
                Next
                blurred(row + i) = CByte((s + 128) \ 256)
            Next
        Next

        ' 5. Crop.
        Dim cropped(cw * ch * 3 - 1) As Byte
        For y = 0 To ch - 1
            Buffer.BlockCopy(blurred, (cy + y) * stride + cx * 3, cropped, y * cw * 3, cw * 3)
        Next

        ' 6. Show it in a window, 1:1.
        Using bitmap = ToBitmap(cropped, cw, ch)
            Application.EnableVisualStyles()
            Using form As New Form With {.Text = "Photo", .ClientSize = New Size(cw, ch), .StartPosition = FormStartPosition.CenterScreen}
                form.Controls.Add(New PictureBox With {.Image = bitmap, .Dock = DockStyle.Fill, .SizeMode = PictureBoxSizeMode.Normal})
                AddHandler form.Shown,
                    Sub(sender, e)
                        form.Refresh()                        ' synchronous paint of the form and its children
                        Application.DoEvents()

                        ' 7. Read the centre pixel back from the Bitmap the PictureBox shows.
                        Dim center = bitmap.GetPixel(cw \ 2, ch \ 2)

                        ' 8. Write the PPM.
                        Using output = File.Create(args(1))
                            Dim header = Encoding.ASCII.GetBytes($"P6{vbLf}{cw} {ch}{vbLf}255{vbLf}")
                            output.Write(header, 0, header.Length)
                            output.Write(cropped, 0, cropped.Length)
                        End Using

                        ' 9. Per-channel sums.
                        Dim r As Long = 0, g As Long = 0, b As Long = 0
                        For i = 0 To cropped.Length - 1 Step 3
                            r += cropped(i)
                            g += cropped(i + 1)
                            b += cropped(i + 2)
                        Next
                        Console.Out.Write($"window={form.Text}{vbLf}width={cw}{vbLf}height={ch}{vbLf}sum_r={r}{vbLf}sum_g={g}{vbLf}sum_b={b}{vbLf}" &
                                          $"center={cw \ 2},{ch \ 2}:{center.R},{center.G},{center.B}{vbLf}")
                        Console.Out.Flush()
                        CloseAfterHold(form)
                    End Sub
                Application.Run(form)
            End Using
        End Using
    End Sub

    ' Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
    ' open with the message loop running for that many ms (a WinForms timer), then close it.
    Private Sub CloseAfterHold(form As Form)
        Dim ms As Integer
        If Not Integer.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), ms) OrElse ms <= 0 Then
            form.Close()
            Return
        End If
        Dim timer As New Timer With {.Interval = ms}
        AddHandler timer.Tick, Sub(sender, e)
                                   timer.Stop()
                                   form.Close()
                               End Sub
        timer.Start()
    End Sub

    ' RGB bytes -> a 24-bit GDI+ bitmap (BGR rows, stride padded to 4 bytes).
    Private Function ToBitmap(rgb As Byte(), w As Integer, h As Integer) As Bitmap
        Dim bitmap As New Bitmap(w, h, PixelFormat.Format24bppRgb)
        Dim data = bitmap.LockBits(New Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb)
        Dim row(data.Stride - 1) As Byte
        For y = 0 To h - 1
            For x = 0 To w - 1
                Dim s = (y * w + x) * 3
                row(x * 3) = rgb(s + 2)
                row(x * 3 + 1) = rgb(s + 1)
                row(x * 3 + 2) = rgb(s)
            Next
            Marshal.Copy(row, 0, data.Scan0 + y * data.Stride, data.Stride)
        Next
        bitmap.UnlockBits(data)
        Return bitmap
    End Function

    ' Next whitespace-separated ASCII token of the PPM header; pos is advanced past it.
    Private Function NextToken(data As Byte(), ByRef pos As Integer) As String
        Do While Char.IsWhiteSpace(ChrW(data(pos)))
            pos += 1
        Loop
        Dim start = pos
        Do Until Char.IsWhiteSpace(ChrW(data(pos)))
            pos += 1
        Loop
        Return Encoding.ASCII.GetString(data, start, pos - start)
    End Function
End Module
