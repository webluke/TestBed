// Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
//
// Approach: FileStream reads into one reusable 65536-byte buffer; each chunk updates the CRC
// (hand-written, as the spec requires: System.IO.Hashing.Crc32 is a NuGet package anyway) and is
// written to the output. Both streams are closed by `using`.
//
// C# notes: the buffer is passed around as Span<byte>/ReadOnlySpan<byte>; CRC arithmetic is on
// uint so the shifts are logical.

const int ChunkSize = 65536;

uint[] table = MakeTable();
uint crc = 0xFFFFFFFF;
long total = 0;
var buffer = new byte[ChunkSize];

using (FileStream input = File.OpenRead(args[0]))
using (FileStream output = File.Create(args[1]))
{
    int read;
    while ((read = input.Read(buffer)) > 0)
    {
        ReadOnlySpan<byte> chunk = buffer.AsSpan(0, read);
        foreach (byte b in chunk)
            crc = table[(byte)(crc ^ b)] ^ (crc >> 8);
        output.Write(chunk);
        total += read;
    }
}
crc ^= 0xFFFFFFFF;

Console.WriteLine($"bytes={total}");
Console.WriteLine($"crc32={crc:x8}");

static uint[] MakeTable()
{
    var table = new uint[256];
    for (uint n = 0; n < 256; n++)
    {
        uint c = n;
        for (int k = 0; k < 8; k++)
            c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
        table[n] = c;
    }
    return table;
}
