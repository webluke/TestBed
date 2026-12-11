' Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
'
' Approach: a FileStream reads into one reusable 65536-byte buffer; each chunk updates the CRC
' (hand-written, as the spec requires) and is written to the output stream. Both streams are
' closed by Using blocks.
'
' VB.NET notes: the CRC is a UInteger, so >> is a logical shift and Xor/And work bitwise.
' &HEDB88320UI is the reflected IEEE polynomial as an unsigned literal.
Imports System.IO

Module Program
    Private Const ChunkSize As Integer = 65536

    Private Function MakeTable() As UInteger()
        Dim table(255) As UInteger
        For n = 0UI To 255UI
            Dim c = n
            For k = 1 To 8
                c = If((c And 1UI) <> 0UI, &HEDB88320UI Xor (c >> 1), c >> 1)
            Next
            table(CInt(n)) = c
        Next
        Return table
    End Function

    Sub Main(args As String())
        Dim table = MakeTable()
        Dim crc = &HFFFFFFFFUI
        Dim total As Long = 0
        Dim buffer(ChunkSize - 1) As Byte

        Using input = File.OpenRead(args(0)), output = File.Create(args(1))
            Dim read = input.Read(buffer, 0, buffer.Length)
            Do While read > 0
                For i = 0 To read - 1
                    crc = table(CInt((crc Xor buffer(i)) And &HFFUI)) Xor (crc >> 8)
                Next
                output.Write(buffer, 0, read)
                total += read
                read = input.Read(buffer, 0, buffer.Length)
            Loop
        End Using
        crc = crc Xor &HFFFFFFFFUI

        Console.WriteLine($"bytes={total}")
        Console.WriteLine($"crc32={crc:x8}")
    End Sub
End Module
