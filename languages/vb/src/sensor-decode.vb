' Task: sensor-decode - decode a binary stream of sensor packets (sync byte, type, length,
' payload, CRC-16/CCITT-FALSE), resynchronising after corrupt, truncated and garbage regions.
'
' Approach: the file is read in 65,536-byte chunks into one buffer that also holds a carry-over of
' fewer than 13 bytes (the longest packet) from the previous chunk; before each candidate packet
' the buffer is topped up so a packet crossing a chunk boundary is seen whole. The scan rule is
' the spec's, byte by byte: a candidate that fails a check costs one byte. The CRC is table-driven
' (256 entries, built at start-up). Per-type statistics are integer min/max/sum per field; means
' are rounded half away from zero in integer maths.
'
' VB.NET notes: VB cannot declare Span(Of T) locals (ref structs are restricted), so the C#
' version's spans and BinaryPrimitives become plain array indexing: payload fields are assembled
' from bytes with shifts and the int16 sign applied by hand (CShort would throw on overflow,
' since VB checks integer overflow; shifts never do). Array.IndexOf finds the next sync byte (it
' is vectorised inside the runtime), and the skipped bytes before it are counted at once.
' Stream.Read is called until a whole chunk (or the end of the file) is in the buffer.
Imports System.IO
Imports System.Text

Module Program
    Private Const Chunk As Integer = 65536, MaxPacket As Integer = 3 + 8 + 2
    Private Const Sync As Byte = &HA5
    Private ReadOnly PayloadLength As Integer() = {0, 2, 6, 8, 2}   ' by type 1..4
    Private ReadOnly CrcTable(255) As Integer

    ''' <summary>min / max / exact sum of one payload field.</summary>
    Private NotInheritable Class Field
        Public Min As Long = Long.MaxValue, Max As Long = Long.MinValue, Sum As Long, Count As Long

        Public Sub Add(v As Long)
            If v < Min Then Min = v
            If v > Max Then Max = v
            Sum += v
            Count += 1
        End Sub

        ''' <summary>Sum / count rounded half away from zero.</summary>
        Public ReadOnly Property Mean As Long
            Get
                Dim q = (2 * Math.Abs(Sum) + Count) \ (2 * Count)
                Return If(Sum < 0, -q, q)
            End Get
        End Property

        Public Overrides Function ToString() As String
            Return $"{Min}/{Max}/{Mean}"
        End Function
    End Class

    ' Scan state.
    Private Gaps As Long, Skipped As Long, InGap As Boolean

    ''' <summary>Counts n skipped bytes (a new gap if the previous byte was not skipped).</summary>
    Private Sub Skip(ByRef pos As Integer, n As Integer)
        If Not InGap Then Gaps += 1
        InGap = True
        Skipped += n
        pos += n
    End Sub

    Private Function Int16At(b As Byte(), i As Integer) As Integer
        Dim v = CInt(b(i)) Or (CInt(b(i + 1)) << 8)
        Return If(v >= &H8000, v - &H10000, v)
    End Function

    Private Function Int32At(b As Byte(), i As Integer) As Integer
        Return CInt(b(i)) Or (CInt(b(i + 1)) << 8) Or (CInt(b(i + 2)) << 16) Or (CInt(b(i + 3)) << 24)
    End Function

    ''' <summary>Integer v in units of 10^-d, printed with d decimals: sign, |v| div 10^d, ".", |v| mod 10^d.</summary>
    Private Function Fixed(v As Long, d As Integer) As String
        Dim scale = If(d = 2, 100L, 10_000_000L), a = Math.Abs(v)
        Return $"{If(v < 0, "-", "")}{a \ scale}.{(a Mod scale).ToString(If(d = 2, "D2", "D7"))}"
    End Function

    Sub Main(args As String())
        For i = 0 To 255
            Dim crc = i << 8
            For bit = 0 To 7
                crc = If((crc And &H8000) <> 0, (crc << 1) Xor &H1021, crc << 1)
            Next
            CrcTable(i) = crc And &HFFFF
        Next

        Dim temperature As New Field(), ax As New Field(), ay As New Field(), az As New Field()
        Dim lat As New Field(), lon As New Field(), battery As New Field()
        Dim count(4) As Long
        Dim packets As Long = 0, badHeader As Long = 0, badCrc As Long = 0, truncated As Long = 0
        Dim fileSize As Long

        Using input As New FileStream(args(0), FileMode.Open, FileAccess.Read, FileShare.Read, 1)
            fileSize = input.Length
            Dim buf(Chunk + MaxPacket - 1) As Byte
            Dim len = 0, pos = 0
            Dim eof = False
            Do
                If len - pos < MaxPacket AndAlso Not eof Then      ' top up: carry-over to the front, read a chunk
                    Buffer.BlockCopy(buf, pos, buf, 0, len - pos)
                    len -= pos
                    pos = 0
                    Dim got = 0
                    Do While got < Chunk
                        Dim n = input.Read(buf, len + got, Chunk - got)
                        If n = 0 Then Exit Do
                        got += n
                    Loop
                    len += got
                    eof = got < Chunk
                End If
                If pos >= len Then Exit Do

                If buf(pos) <> Sync Then
                    ' Skip to the next sync byte in the buffer (or to its end).
                    Dim nextSync = Array.IndexOf(buf, Sync, pos, len - pos)
                    Skip(pos, If(nextSync < 0, len, nextSync) - pos)
                    Continue Do
                End If
                Dim rest = len - pos
                If rest < 3 Then
                    truncated += 1
                    Skip(pos, 1)
                    Continue Do
                End If
                Dim type = CInt(buf(pos + 1))
                If type < 1 OrElse type > 4 OrElse buf(pos + 2) <> PayloadLength(type) Then
                    badHeader += 1
                    Skip(pos, 1)
                    Continue Do
                End If
                Dim l = PayloadLength(type)
                If rest < 3 + l + 2 Then
                    truncated += 1
                    Skip(pos, 1)
                    Continue Do
                End If
                Dim crc = &HFFFF
                For i = pos + 1 To pos + 2 + l
                    crc = ((crc << 8) And &HFFFF) Xor CrcTable((crc >> 8) Xor buf(i))
                Next
                If crc <> ((CInt(buf(pos + 3 + l)) << 8) Or buf(pos + 4 + l)) Then   ' big-endian
                    badCrc += 1
                    Skip(pos, 1)
                    Continue Do
                End If

                Dim p = pos + 3
                Select Case type
                    Case 1
                        temperature.Add(Int16At(buf, p))
                    Case 2
                        ax.Add(Int16At(buf, p))
                        ay.Add(Int16At(buf, p + 2))
                        az.Add(Int16At(buf, p + 4))
                    Case 3
                        lat.Add(Int32At(buf, p))
                        lon.Add(Int32At(buf, p + 4))
                    Case Else
                        battery.Add(CInt(buf(p)) Or (CInt(buf(p + 1)) << 8))
                End Select
                count(type) += 1
                packets += 1
                InGap = False
                pos += 3 + l + 2
            Loop
        End Using

        Dim sb As New StringBuilder()
        sb.Append($"bytes={fileSize}{vbLf}packets={packets}{vbLf}")
        sb.Append(If(count(1) = 0, "temperature count=0" & vbLf,
            $"temperature count={count(1)} min={Fixed(temperature.Min, 2)} max={Fixed(temperature.Max, 2)} mean={Fixed(temperature.Mean, 2)}{vbLf}"))
        sb.Append(If(count(2) = 0, "accel count=0" & vbLf, $"accel count={count(2)} x={ax} y={ay} z={az}{vbLf}"))
        sb.Append(If(count(3) = 0, "gps count=0" & vbLf,
            $"gps count={count(3)} lat={Fixed(lat.Min, 7)}/{Fixed(lat.Max, 7)}/{Fixed(lat.Mean, 7)} " &
            $"lon={Fixed(lon.Min, 7)}/{Fixed(lon.Max, 7)}/{Fixed(lon.Mean, 7)}{vbLf}"))
        sb.Append(If(count(4) = 0, "battery count=0" & vbLf, $"battery count={count(4)} min={battery.Min} max={battery.Max} mean={battery.Mean}{vbLf}"))
        sb.Append($"bad_header={badHeader}{vbLf}bad_crc={badCrc}{vbLf}truncated={truncated}{vbLf}gaps={Gaps}{vbLf}skipped_bytes={Skipped}{vbLf}")
        Console.Out.Write(sb.ToString())
    End Sub
End Module
