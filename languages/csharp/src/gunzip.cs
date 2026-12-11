// Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
//
// Approach: the 10-byte gzip header and its optional fields are parsed by hand to get the FNAME
// (GZipStream does not expose it). The file is then decompressed with
// System.IO.Compression.GZipStream in 1 MiB chunks, counting bytes and '\n' bytes. GZipStream runs
// zlib in gzip mode, which itself checks the trailer's CRC-32 and size and throws
// InvalidDataException on a mismatch; the size is also compared here. The CRC printed is the
// trailer's, read from the last 8 bytes of the file.
//
// C# notes: Span<byte>.Count((byte)'\n') is the vectorised MemoryExtensions.Count. The CRC is not
// recomputed by hand: the task's spec accepts the library's own trailer check (fileio measures CRC).
using System.Buffers.Binary;
using System.IO.Compression;
using System.Text;

const byte FHCRC = 2, FEXTRA = 4, FNAME = 8, FCOMMENT = 16;

Console.OutputEncoding = Encoding.UTF8;     // FNAME is Latin-1 and may be non-ASCII

using FileStream file = File.OpenRead(args[0]);

// --- header (RFC 1952 section 2.3) ---
var head = new BinaryReader(file, Encoding.Latin1, leaveOpen: true);
byte[] fixedHeader = head.ReadBytes(10);
if (fixedHeader.Length < 10 || fixedHeader[0] != 0x1f || fixedHeader[1] != 0x8b || fixedHeader[2] != 8)
{
    Console.Error.WriteLine("not a gzip/deflate file");
    return 1;
}
byte flags = fixedHeader[3];
if ((flags & FEXTRA) != 0) file.Seek(head.ReadUInt16(), SeekOrigin.Current);
string name = (flags & FNAME) != 0 ? ReadCString(file) : "";
if ((flags & FCOMMENT) != 0) ReadCString(file);
if ((flags & FHCRC) != 0) file.Seek(2, SeekOrigin.Current);

// --- trailer: CRC-32 and ISIZE, little-endian, in the last 8 bytes ---
var trailer = new byte[8];
file.Seek(-8, SeekOrigin.End);
file.ReadExactly(trailer);
uint wantCrc = BinaryPrimitives.ReadUInt32LittleEndian(trailer);
uint wantSize = BinaryPrimitives.ReadUInt32LittleEndian(trailer.AsSpan(4));

// --- inflate (GZipStream parses the header again itself and verifies the trailer) ---
file.Seek(0, SeekOrigin.Begin);
long size = 0, lines = 0;
var buffer = new byte[1 << 20];
try
{
    using var gz = new GZipStream(file, CompressionMode.Decompress, leaveOpen: true);
    int n;
    while ((n = gz.Read(buffer)) > 0)
    {
        size += n;
        lines += buffer.AsSpan(0, n).Count((byte)'\n');
    }
}
catch (InvalidDataException e)      // zlib's CRC/size check (its message text is generic)
{
    Console.Error.WriteLine($"corrupt deflate data or gzip trailer mismatch: {e.Message}");
    return 1;
}
if ((uint)size != wantSize)
{
    Console.Error.WriteLine("gzip trailer mismatch");
    return 1;
}

Console.Out.Write($"name={name}\nbytes={size}\nlines={lines}\ncrc32={wantCrc:x8}\n");
return 0;

// A zero-terminated ISO 8859-1 string (FNAME / FCOMMENT).
static string ReadCString(Stream s)
{
    var sb = new StringBuilder();
    int b;
    while ((b = s.ReadByte()) > 0) sb.Append((char)b);
    return sb.ToString();
}
