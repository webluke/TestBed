/*
 * Task: sensor-decode - decode a binary stream of sensor packets (sync byte, type, length,
 * payload, CRC-16/CCITT-FALSE), resynchronising after corrupt, truncated and garbage regions.
 *
 * Approach: the file is read in 65,536-byte chunks into one buffer that also holds a carry-over of
 * fewer than 13 bytes (the longest packet) from the previous chunk; before each candidate packet
 * the buffer is topped up so a packet crossing a chunk boundary is seen whole. The scan rule is
 * the spec's, byte by byte: a candidate that fails a check costs one byte, and runs of non-sync
 * bytes are skipped with a tight loop. The CRC is table-driven (256 entries, built at start-up).
 * Per-type statistics are integer min/max/sum per field; means are rounded half away from zero in
 * integer maths.
 *
 * Java notes: InputStream.readNBytes fills a whole chunk (or what is left at the end of the
 * file). Java's byte is signed, so bytes are masked with & 0xFF; the little-endian payload fields
 * are assembled by hand: (short) casts give the int16 sign, & 0xFFFF the uint16.
 */
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;

public class SensorDecode {
    static final int CHUNK = 65536, MAX_PACKET = 3 + 8 + 2;
    static final int SYNC = 0xA5;
    static final int[] PAYLOAD_LENGTH = { 0, 2, 6, 8, 2 };   // by type 1..4
    static final int[] CRC_TABLE = new int[256];

    static {
        for (int i = 0; i < 256; i++) {
            int crc = i << 8;
            for (int bit = 0; bit < 8; bit++) crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1;
            CRC_TABLE[i] = crc & 0xFFFF;
        }
    }

    /** min / max / exact sum of one payload field. */
    static final class Field {
        long min = Long.MAX_VALUE, max = Long.MIN_VALUE, sum, count;

        void add(long v) {
            if (v < min) min = v;
            if (v > max) max = v;
            sum += v;
            count++;
        }

        /** sum / count rounded half away from zero. */
        long mean() {
            long q = (2 * Math.abs(sum) + count) / (2 * count);
            return sum < 0 ? -q : q;
        }
    }

    // Scan state.
    static long gaps, skipped;
    static boolean inGap;

    public static void main(String[] args) throws IOException {
        var temperature = new Field();
        Field ax = new Field(), ay = new Field(), az = new Field(), lat = new Field(), lon = new Field();
        var battery = new Field();
        long[] count = new long[5];
        long packets = 0, badHeader = 0, badCrc = 0, truncated = 0;
        long fileSize = Files.size(Path.of(args[0]));

        byte[] buf = new byte[CHUNK + MAX_PACKET];
        int len = 0, pos = 0;
        boolean eof = false;
        try (InputStream in = new FileInputStream(args[0])) {
            while (true) {
                if (len - pos < MAX_PACKET && !eof) {        // top up: carry-over to the front, read a chunk
                    System.arraycopy(buf, pos, buf, 0, len - pos);
                    len -= pos;
                    pos = 0;
                    int n = in.readNBytes(buf, len, CHUNK);
                    len += n;
                    eof = n < CHUNK;
                }
                if (pos >= len) break;

                if ((buf[pos] & 0xFF) != SYNC) {
                    // Skip to the next sync byte in the buffer (or to its end).
                    int next = pos + 1;
                    while (next < len && (buf[next] & 0xFF) != SYNC) next++;
                    pos = skip(pos, next - pos);
                    continue;
                }
                int rest = len - pos;
                if (rest < 3) {
                    truncated++;
                    pos = skip(pos, 1);
                    continue;
                }
                int type = buf[pos + 1] & 0xFF;
                if (type < 1 || type > 4 || (buf[pos + 2] & 0xFF) != PAYLOAD_LENGTH[type]) {
                    badHeader++;
                    pos = skip(pos, 1);
                    continue;
                }
                int l = PAYLOAD_LENGTH[type];
                if (rest < 3 + l + 2) {
                    truncated++;
                    pos = skip(pos, 1);
                    continue;
                }
                int crc = 0xFFFF;
                for (int i = pos + 1; i < pos + 3 + l; i++)
                    crc = ((crc << 8) & 0xFFFF) ^ CRC_TABLE[(crc >>> 8) ^ (buf[i] & 0xFF)];
                int expected = ((buf[pos + 3 + l] & 0xFF) << 8) | (buf[pos + 4 + l] & 0xFF);   // big-endian
                if (crc != expected) {
                    badCrc++;
                    pos = skip(pos, 1);
                    continue;
                }

                int p = pos + 3;
                switch (type) {
                    case 1 -> temperature.add(int16(buf, p));
                    case 2 -> {
                        ax.add(int16(buf, p));
                        ay.add(int16(buf, p + 2));
                        az.add(int16(buf, p + 4));
                    }
                    case 3 -> {
                        lat.add(int32(buf, p));
                        lon.add(int32(buf, p + 4));
                    }
                    default -> battery.add(int16(buf, p) & 0xFFFF);
                }
                count[type]++;
                packets++;
                inGap = false;
                pos += 3 + l + 2;
            }
        }

        var out = new StringBuilder();
        out.append("bytes=").append(fileSize).append("\npackets=").append(packets).append('\n');
        out.append(count[1] == 0 ? "temperature count=0\n"
                : "temperature count=" + count[1] + " min=" + fixed(temperature.min, 2) + " max=" + fixed(temperature.max, 2)
                  + " mean=" + fixed(temperature.mean(), 2) + "\n");
        out.append(count[2] == 0 ? "accel count=0\n"
                : "accel count=" + count[2] + " x=" + triple(ax) + " y=" + triple(ay) + " z=" + triple(az) + "\n");
        out.append(count[3] == 0 ? "gps count=0\n"
                : "gps count=" + count[3] + " lat=" + fixed(lat.min, 7) + "/" + fixed(lat.max, 7) + "/" + fixed(lat.mean(), 7)
                  + " lon=" + fixed(lon.min, 7) + "/" + fixed(lon.max, 7) + "/" + fixed(lon.mean(), 7) + "\n");
        out.append(count[4] == 0 ? "battery count=0\n"
                : "battery count=" + count[4] + " min=" + battery.min + " max=" + battery.max + " mean=" + battery.mean() + "\n");
        out.append("bad_header=").append(badHeader).append("\nbad_crc=").append(badCrc).append("\ntruncated=").append(truncated)
           .append("\ngaps=").append(gaps).append("\nskipped_bytes=").append(skipped).append('\n');
        System.out.print(out);
        System.out.flush();
    }

    /** Counts n skipped bytes (a new gap if the previous byte was not skipped); returns the new position. */
    static int skip(int pos, int n) {
        if (!inGap) gaps++;
        inGap = true;
        skipped += n;
        return pos + n;
    }

    static int int16(byte[] b, int i) { return (short) ((b[i] & 0xFF) | (b[i + 1] << 8)); }

    static int int32(byte[] b, int i) {
        return (b[i] & 0xFF) | (b[i + 1] & 0xFF) << 8 | (b[i + 2] & 0xFF) << 16 | b[i + 3] << 24;
    }

    static String triple(Field f) { return f.min + "/" + f.max + "/" + f.mean(); }

    /** Integer v in units of 10^-d, printed with d decimals: sign, |v| div 10^d, '.', |v| mod 10^d. */
    static String fixed(long v, int d) {
        long scale = d == 2 ? 100 : 10_000_000, a = Math.abs(v);
        String frac = Long.toString(a % scale);
        return (v < 0 ? "-" : "") + a / scale + "." + "0".repeat(d - frac.length()) + frac;
    }
}
