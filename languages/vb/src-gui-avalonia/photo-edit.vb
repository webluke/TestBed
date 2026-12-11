' Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
' maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
' Third-party variant gui-avalonia: Avalonia 12.2 (NuGet), code-only.
'
' Approach: the pixel maths is the stdlib row's (one 256-entry tone curve for brightness +20 and
' contrast x1.2, a separable [1 4 6 4 1] blur with clamped edges rounded once at the end, a crop of
' row slices). GUI: the cropped image goes into an Avalonia WriteableBitmap (Bgra8888, opaque, 96
' dpi, filled through Lock()) shown by an Image control (Stretch.None, nearest-neighbour) in a
' window "Photo" that sizes itself to the image (SizeToContent), so 1:1 in device-independent
' pixels. First paint as in ui-window: after Opened, two RequestAnimationFrame callbacks. The
' centre pixel is read back from that WriteableBitmap through Lock().
'
' VB.NET notes: images are flat arrays indexed with row offsets; integer division is "\". See
' ui-window.vb for the code-only Application and the console exe.
Imports System.Globalization
Imports System.IO
Imports System.Runtime.InteropServices
Imports System.Text
Imports Avalonia
Imports Avalonia.Controls
Imports Avalonia.Controls.ApplicationLifetimes
Imports Avalonia.Media
Imports Avalonia.Media.Imaging
Imports Avalonia.Platform
Imports Avalonia.Themes.Fluent
Imports Avalonia.Threading

Module Program
    <STAThread>
    Function Main(args As String()) As Integer
        Return AppBuilder.Configure(Of App)().UsePlatformDetect().StartWithClassicDesktopLifetime(args)
    End Function

    Sub Start(desktop As IClassicDesktopStyleApplicationLifetime)
        Dim args = desktop.Args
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
        Dim bitmap = ToBitmap(cropped, cw, ch)
        Dim view As New Image With {.Source = bitmap, .Stretch = Stretch.None}
        RenderOptions.SetBitmapInterpolationMode(view, BitmapInterpolationMode.None)
        Dim window As New Window With {
            .Title = "Photo", .SizeToContent = SizeToContent.WidthAndHeight, .CanResize = False,
            .WindowStartupLocation = WindowStartupLocation.CenterScreen, .Content = view}
        AddHandler window.Opened,
            Sub(sender, e)
                AfterFirstFrame(window,
                    Sub()
                        ' 7. Read the centre pixel back from the WriteableBitmap the Image shows (BGRA).
                        Dim center(3) As Byte
                        Using fb = bitmap.Lock()
                            Marshal.Copy(fb.Address + (ch \ 2) * fb.RowBytes + (cw \ 2) * 4, center, 0, 4)
                        End Using

                        ' 8. Write the PPM.
                        Using file = IO.File.Create(args(1))
                            file.Write(Encoding.ASCII.GetBytes($"P6{vbLf}{cw} {ch}{vbLf}255{vbLf}"))
                            file.Write(cropped)
                        End Using

                        ' 9. Per-channel sums.
                        Dim r As Long = 0, g As Long = 0, b As Long = 0
                        For i = 0 To cropped.Length - 1 Step 3
                            r += cropped(i)
                            g += cropped(i + 1)
                            b += cropped(i + 2)
                        Next
                        Console.Out.Write($"window={window.Title}{vbLf}width={cw}{vbLf}height={ch}{vbLf}sum_r={r}{vbLf}sum_g={g}{vbLf}sum_b={b}{vbLf}" &
                                          $"center={cw \ 2},{ch \ 2}:{center(2)},{center(1)},{center(0)}{vbLf}")
                        Console.Out.Flush()
                        CloseAfterHold(window)
                    End Sub)
            End Sub
        desktop.MainWindow = window
    End Sub

    ' RGB bytes -> an opaque BGRA WriteableBitmap at 96 dpi (one bitmap pixel per DIP).
    Private Function ToBitmap(rgb As Byte(), w As Integer, h As Integer) As WriteableBitmap
        Dim bitmap As New WriteableBitmap(New PixelSize(w, h), New Vector(96, 96), PixelFormat.Bgra8888, AlphaFormat.Opaque)
        Using fb = bitmap.Lock()
            Dim row(w * 4 - 1) As Byte
            For y = 0 To h - 1
                For x = 0 To w - 1
                    Dim s = (y * w + x) * 3
                    row(x * 4) = rgb(s + 2)
                    row(x * 4 + 1) = rgb(s + 1)
                    row(x * 4 + 2) = rgb(s)
                    row(x * 4 + 3) = 255
                Next
                Marshal.Copy(row, 0, fb.Address + y * fb.RowBytes, row.Length)
            Next
        End Using
        Return bitmap
    End Function

    ' Runs andThen on the UI thread once the window's first frame has been rendered.
    Sub AfterFirstFrame(top As TopLevel, andThen As Action)
        top.RequestAnimationFrame(Sub(t1) top.RequestAnimationFrame(Sub(t2) andThen()))
    End Sub

    ' Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
    ' open with the dispatcher running for that many ms (a DispatcherTimer), then close it.
    Sub CloseAfterHold(window As Window)
        Dim ms As Integer
        If Not Integer.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), ms) OrElse ms <= 0 Then
            window.Close()
            Return
        End If
        DispatcherTimer.RunOnce(Sub() window.Close(), TimeSpan.FromMilliseconds(ms))
    End Sub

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

Public NotInheritable Class App
    Inherits Application

    Public Overrides Sub Initialize()
        Styles.Add(New FluentTheme())
    End Sub

    Public Overrides Sub OnFrameworkInitializationCompleted()
        Dim desktop = TryCast(ApplicationLifetime, IClassicDesktopStyleApplicationLifetime)
        If desktop IsNot Nothing Then Start(desktop)
        MyBase.OnFrameworkInitializationCompleted()
    End Sub
End Class
