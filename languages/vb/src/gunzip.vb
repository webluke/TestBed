' Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
'
' Approach: the 10-byte gzip header and its optional fields are parsed by hand to get the FNAME
' (GZipStream does not expose it). The file is then decompressed with
' System.IO.Compression.GZipStream in 1 MiB chunks, counting bytes and newline bytes. GZipStream
' runs zlib in gzip mode, which itself checks the trailer's CRC-32 and size and throws
' InvalidDataException on a mismatch; the size is also compared here. The CRC printed is the
' trailer's, read from the last 8 bytes of the file.
'
' VB.NET notes: VB cannot use Span(Of T) (ref structs are blocked), so newlines are counted with a
' plain loop over the byte array rather than the vectorised Span.Count used in C#. BinaryReader
' reads the little-endian header/trailer fields on any platform.
Imports System.IO
Imports System.IO.Compression
Imports System.Text

Module Program
    Private Const FHCRC As Byte = 2, FEXTRA As Byte = 4, FNAME As Byte = 8, FCOMMENT As Byte = 16

    ' A zero-terminated ISO 8859-1 string (FNAME / FCOMMENT).
    Private Function ReadCString(s As Stream) As String
        Dim sb As New StringBuilder()
        Dim b = s.ReadByte()
        Do While b > 0
            sb.Append(ChrW(b))
            b = s.ReadByte()
        Loop
        Return sb.ToString()
    End Function

    Function Main(args As String()) As Integer
        Console.OutputEncoding = Encoding.UTF8     ' FNAME is Latin-1 and may be non-ASCII

        Using file = IO.File.OpenRead(args(0)), head As New BinaryReader(file, Encoding.Latin1, leaveOpen:=True)
            ' --- header (RFC 1952 section 2.3) ---
            Dim fixedHeader = head.ReadBytes(10)
            If fixedHeader.Length < 10 OrElse fixedHeader(0) <> &H1F OrElse fixedHeader(1) <> &H8B OrElse fixedHeader(2) <> 8 Then
                Console.Error.WriteLine("not a gzip/deflate file")
                Return 1
            End If
            Dim flags = fixedHeader(3)
            If (flags And FEXTRA) <> 0 Then file.Seek(head.ReadUInt16(), SeekOrigin.Current)
            Dim name = If((flags And FNAME) <> 0, ReadCString(file), "")
            If (flags And FCOMMENT) <> 0 Then ReadCString(file)
            If (flags And FHCRC) <> 0 Then file.Seek(2, SeekOrigin.Current)

            ' --- trailer: CRC-32 and ISIZE, little-endian, in the last 8 bytes ---
            file.Seek(-8, SeekOrigin.End)
            Dim wantCrc = head.ReadUInt32()
            Dim wantSize = head.ReadUInt32()

            ' --- inflate (GZipStream parses the header again itself and verifies the trailer) ---
            file.Seek(0, SeekOrigin.Begin)
            Dim size As Long = 0, lines As Long = 0
            Dim buffer((1 << 20) - 1) As Byte
            Try
                Using gz As New GZipStream(file, CompressionMode.Decompress, leaveOpen:=True)
                    Dim n = gz.Read(buffer, 0, buffer.Length)
                    Do While n > 0
                        size += n
                        For i = 0 To n - 1
                            If buffer(i) = 10 Then lines += 1
                        Next
                        n = gz.Read(buffer, 0, buffer.Length)
                    Loop
                End Using
            Catch e As InvalidDataException     ' zlib's CRC/size check (its message text is generic)
                Console.Error.WriteLine($"corrupt deflate data or gzip trailer mismatch: {e.Message}")
                Return 1
            End Try
            If (size And &HFFFFFFFFL) <> wantSize Then
                Console.Error.WriteLine("gzip trailer mismatch")
                Return 1
            End If

            Console.Out.Write($"name={name}" & vbLf & $"bytes={size}" & vbLf & $"lines={lines}" & vbLf & $"crc32={wantCrc:x8}" & vbLf)
        End Using
        Return 0
    End Function
End Module
