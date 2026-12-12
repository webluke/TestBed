' Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
' maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
'
' Approach: the pixel maths is the WinForms row's: one 256-entry tone curve for brightness +20 and
' contrast x1.2, a separable [1 4 6 4 1] blur with clamped edges rounded once at the end with
' (sum + 128) \ 256, a crop of row slices with Buffer.BlockCopy.
' GUI: WPF (GUI tier 2), code-only: the cropped image goes into a WriteableBitmap (Bgr24, 96 dpi,
' so one bitmap pixel per device-independent pixel) filled with WritePixels, shown by an Image
' control (Stretch None) as the content of a Window titled "Photo" that sizes itself to the image
' (SizeToContent). After ContentRendered and a dispatcher drain (first paint, as in ui-window) the
' centre pixel is read back from that WriteableBitmap with CopyPixels.
'
' VB.NET notes: VB has no Span(Of T), so images are flat arrays indexed with row offsets. Integer
' division is "\" (VB's "/" is floating-point division). See ui-window.vb for the WPF project
' settings and <STAThread>.
Imports System.Globalization
Imports System.IO
Imports System.Text
Imports System.Windows
Imports System.Windows.Controls
Imports System.Windows.Media
Imports System.Windows.Media.Imaging
Imports System.Windows.Threading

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
        Dim app As New Application()
        Dim bitmap = ToBitmap(cropped, cw, ch)
        Dim window As New Window With {
            .Title = "Photo",
            .Content = New Controls.Image With {.Source = bitmap, .Stretch = Stretch.None, .Width = cw, .Height = ch},
            .SizeToContent = SizeToContent.WidthAndHeight,
            .ResizeMode = ResizeMode.NoResize,
            .WindowStartupLocation = WindowStartupLocation.CenterScreen}
        AddHandler window.ContentRendered,
            Sub(sender, e)
                window.Dispatcher.Invoke(Sub()
                                         End Sub, DispatcherPriority.Background)   ' drain queued render/layout work

                ' 7. Read the centre pixel back from the WriteableBitmap the Image shows (Bgr24).
                Dim px(2) As Byte
                bitmap.CopyPixels(New Int32Rect(cw \ 2, ch \ 2, 1, 1), px, 3, 0)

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
                Console.Out.Write($"window={window.Title}{vbLf}width={cw}{vbLf}height={ch}{vbLf}sum_r={r}{vbLf}sum_g={g}{vbLf}sum_b={b}{vbLf}" &
                                  $"center={cw \ 2},{ch \ 2}:{px(2)},{px(1)},{px(0)}{vbLf}")
                Console.Out.Flush()
                CloseAfterHold(window)
            End Sub
        app.Run(window)
    End Sub

    ' Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
    ' open with the dispatcher running for that many ms (a DispatcherTimer), then close it.
    Private Sub CloseAfterHold(window As Window)
        Dim ms As Integer
        If Not Integer.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), ms) OrElse ms <= 0 Then
            window.Close()
            Return
        End If
        Dim timer As New DispatcherTimer With {.Interval = TimeSpan.FromMilliseconds(ms)}
        AddHandler timer.Tick, Sub(sender, e)
                                   timer.Stop()
                                   window.Close()
                               End Sub
        timer.Start()
    End Sub

    ' RGB bytes -> a 96-dpi Bgr24 WriteableBitmap (rows padded to 4 bytes).
    Private Function ToBitmap(rgb As Byte(), w As Integer, h As Integer) As WriteableBitmap
        Dim bitmap As New WriteableBitmap(w, h, 96, 96, PixelFormats.Bgr24, Nothing)
        Dim stride = (w * 3 + 3) And Not 3
        Dim bgr(stride * h - 1) As Byte
        For y = 0 To h - 1
            For x = 0 To w - 1
                Dim s = (y * w + x) * 3, d = y * stride + x * 3
                bgr(d) = rgb(s + 2)
                bgr(d + 1) = rgb(s + 1)
                bgr(d + 2) = rgb(s)
            Next
        Next
        bitmap.WritePixels(New Int32Rect(0, 0, w, h), bgr, stride, 0)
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
