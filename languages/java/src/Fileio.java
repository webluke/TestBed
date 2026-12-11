/*
 * Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
 *
 * Approach: FileInputStream/FileOutputStream with one reusable 64 KiB buffer; each chunk is fed
 * through a hand-written CRC-32 (java.util.zip.CRC32 is deliberately not used, per the spec).
 *
 * Java notes: Java has no unsigned int, so the CRC is kept in an int and shifted with the
 * unsigned shift operator >>>; bytes are signed, so they are masked with & 0xFF before indexing.
 */
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;

public class Fileio {
    static final int CHUNK = 65536;

    static int[] makeTable() {
        var table = new int[256];
        for (int n = 0; n < 256; n++) {
            int c = n;
            for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
            table[n] = c;
        }
        return table;
    }

    public static void main(String[] args) throws IOException {
        int[] table = makeTable();
        int crc = 0xFFFFFFFF;
        long total = 0;
        var buf = new byte[CHUNK];
        try (var in = new FileInputStream(args[0]); var out = new FileOutputStream(args[1])) {
            int n;
            while ((n = in.read(buf)) > 0) {
                for (int i = 0; i < n; i++) crc = table[(crc ^ buf[i]) & 0xFF] ^ (crc >>> 8);
                out.write(buf, 0, n);
                total += n;
            }
        }
        crc = ~crc;
        System.out.print("bytes=" + total + "\ncrc32=" + String.format("%08x", crc) + "\n");
    }
}
