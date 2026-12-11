// Task: sensor-decode - decode a binary stream of sensor packets (sync byte, type, length,
// payload, CRC-16/CCITT-FALSE), resynchronising after corrupt, truncated and garbage regions.
//
// Approach: the file is read in 65,536-byte chunks into one buffer that also holds a carry-over of
// fewer than 13 bytes (the longest packet) from the previous chunk; before each candidate packet
// the buffer is topped up so a packet crossing a chunk boundary is seen whole. The scan rule is the
// spec's, byte by byte: a candidate that fails a check costs one byte. The CRC is table-driven
// (256 entries, built at start-up). Per-type statistics are integer min/max/sum per field; means
// are rounded half away from zero in integer maths.
//
// C# notes: Stream.ReadAtLeast reads a full chunk (or what is left at the end of the file);
// BinaryPrimitives reads the little-endian payload fields from spans; Span.IndexOf((byte)0xA5)
// finds the next sync byte (vectorised), the skipped bytes before it are counted at once.
using System.Buffers.Binary;
using System.Text;

const int Chunk = 65536, MaxPacket = 3 + 8 + 2;
const byte Sync = 0xA5;
int[] payloadLength = [0, 2, 6, 8, 2];   // by type 1..4

var crcTable = new ushort[256];
for (int i = 0; i < 256; i++)
{
    int crc = i << 8;
    for (int bit = 0; bit < 8; bit++) crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1;
    crcTable[i] = (ushort)crc;
}

// Statistics: one Field per value, grouped by type.
var temperature = new Field();
Field ax = new(), ay = new(), az = new(), lat = new(), lon = new();
var battery = new Field();
long[] count = new long[5];
long packets = 0, badHeader = 0, badCrc = 0, truncated = 0, gaps = 0, skipped = 0;
bool inGap = false;

using var input = new FileStream(args[0], FileMode.Open, FileAccess.Read, FileShare.Read, 1);
long fileSize = input.Length;
var buf = new byte[Chunk + MaxPacket];
int len = 0, pos = 0;
bool eof = false;

while (true)
{
    if (len - pos < MaxPacket && !eof)       // top up: move the carry-over to the front, read a chunk
    {
        buf.AsSpan(pos, len - pos).CopyTo(buf);
        len -= pos;
        pos = 0;
        int n = input.ReadAtLeast(buf.AsSpan(len, Chunk), Chunk, throwOnEndOfStream: false);
        len += n;
        eof = n < Chunk;
    }
    if (pos >= len) break;

    var rest = buf.AsSpan(pos, len - pos);
    if (rest[0] != Sync)
    {
        // Skip to the next sync byte in the buffer (or to its end).
        int next = rest.IndexOf(Sync);
        int skip = next < 0 ? rest.Length : next;
        Skip(skip);
        continue;
    }
    if (rest.Length < 3)
    {
        truncated++;
        Skip(1);
        continue;
    }
    int type = rest[1];
    if (type < 1 || type > 4 || rest[2] != payloadLength[type])
    {
        badHeader++;
        Skip(1);
        continue;
    }
    int l = payloadLength[type];
    if (rest.Length < 3 + l + 2)
    {
        truncated++;
        Skip(1);
        continue;
    }
    if (Crc(rest.Slice(1, 2 + l)) != BinaryPrimitives.ReadUInt16BigEndian(rest.Slice(3 + l)))
    {
        badCrc++;
        Skip(1);
        continue;
    }

    var p = rest.Slice(3, l);
    switch (type)
    {
        case 1: temperature.Add(BinaryPrimitives.ReadInt16LittleEndian(p)); break;
        case 2:
            ax.Add(BinaryPrimitives.ReadInt16LittleEndian(p));
            ay.Add(BinaryPrimitives.ReadInt16LittleEndian(p[2..]));
            az.Add(BinaryPrimitives.ReadInt16LittleEndian(p[4..]));
            break;
        case 3:
            lat.Add(BinaryPrimitives.ReadInt32LittleEndian(p));
            lon.Add(BinaryPrimitives.ReadInt32LittleEndian(p[4..]));
            break;
        default: battery.Add(BinaryPrimitives.ReadUInt16LittleEndian(p)); break;
    }
    count[type]++;
    packets++;
    inGap = false;
    pos += 3 + l + 2;
}

var sb = new StringBuilder();
sb.Append($"bytes={fileSize}\npackets={packets}\n");
sb.Append(count[1] == 0 ? "temperature count=0\n"
    : $"temperature count={count[1]} min={Fixed(temperature.Min, 2)} max={Fixed(temperature.Max, 2)} mean={Fixed(temperature.Mean, 2)}\n");
sb.Append(count[2] == 0 ? "accel count=0\n"
    : $"accel count={count[2]} x={ax.Min}/{ax.Max}/{ax.Mean} y={ay.Min}/{ay.Max}/{ay.Mean} z={az.Min}/{az.Max}/{az.Mean}\n");
sb.Append(count[3] == 0 ? "gps count=0\n"
    : $"gps count={count[3]} lat={Fixed(lat.Min, 7)}/{Fixed(lat.Max, 7)}/{Fixed(lat.Mean, 7)} lon={Fixed(lon.Min, 7)}/{Fixed(lon.Max, 7)}/{Fixed(lon.Mean, 7)}\n");
sb.Append(count[4] == 0 ? "battery count=0\n"
    : $"battery count={count[4]} min={battery.Min} max={battery.Max} mean={battery.Mean}\n");
sb.Append($"bad_header={badHeader}\nbad_crc={badCrc}\ntruncated={truncated}\ngaps={gaps}\nskipped_bytes={skipped}\n");
Console.Out.Write(sb.ToString());

void Skip(int n)
{
    if (!inGap) gaps++;
    inGap = true;
    skipped += n;
    pos += n;
}

int Crc(ReadOnlySpan<byte> data)
{
    int crc = 0xFFFF;
    foreach (byte b in data) crc = ((crc << 8) & 0xFFFF) ^ crcTable[(crc >> 8) ^ b];
    return crc;
}

// Integer v in units of 10^-d, printed with d decimals: sign, |v| div 10^d, '.', |v| mod 10^d.
static string Fixed(long v, int d)
{
    long scale = d == 2 ? 100 : 10_000_000, a = Math.Abs(v);
    return $"{(v < 0 ? "-" : "")}{a / scale}.{(a % scale).ToString(d == 2 ? "D2" : "D7")}";
}

/// <summary>min / max / exact sum of one payload field.</summary>
sealed class Field
{
    public long Min = long.MaxValue, Max = long.MinValue, Sum, Count;

    public void Add(long v)
    {
        if (v < Min) Min = v;
        if (v > Max) Max = v;
        Sum += v;
        Count++;
    }

    /// <summary>Sum / count rounded half away from zero.</summary>
    public long Mean
    {
        get
        {
            long q = (2 * Math.Abs(Sum) + Count) / (2 * Count);
            return Sum < 0 ? -q : q;
        }
    }
}
