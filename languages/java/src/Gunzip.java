/*
 * Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
 *
 * Approach: java.util.zip.GZIPInputStream does the work. It parses the header, inflates the
 * deflate stream and, at the end of the member, checks the trailer's CRC-32 and size itself
 * (a mismatch throws ZipException), so no CRC is computed here. GZIPInputStream skips the FNAME
 * field without exposing it, so the 10-byte header and its optional fields are also parsed by
 * hand to get the original file name; the trailer CRC is read from the last 8 bytes for printing.
 * The decompressed data is streamed through a 64 KiB buffer and only counted, never stored.
 *
 * Java notes: bytes are signed, so header fields are masked with 0xFF; the FNAME field is
 * ISO-8859-1 per RFC 1952.
 */
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.zip.GZIPInputStream;

public class Gunzip {
    static final int FHCRC = 2, FEXTRA = 4, FNAME = 8, FCOMMENT = 16;

    /** Returns the index just past the zero byte that ends the string starting at pos. */
    static int skipCString(byte[] data, int pos) {
        while (data[pos] != 0) pos++;
        return pos + 1;
    }

    public static void main(String[] args) throws IOException {
        byte[] data = Files.readAllBytes(Path.of(args[0]));
        if (data.length < 18 || (data[0] & 0xFF) != 0x1F || (data[1] & 0xFF) != 0x8B || data[2] != 8) {
            System.err.println("not a gzip/deflate file");
            System.exit(1);
        }
        int flags = data[3] & 0xFF;
        int pos = 10;
        if ((flags & FEXTRA) != 0) pos += 2 + ((data[pos] & 0xFF) | (data[pos + 1] & 0xFF) << 8);
        String name = "";
        if ((flags & FNAME) != 0) {
            int end = skipCString(data, pos);
            name = new String(data, pos, end - 1 - pos, StandardCharsets.ISO_8859_1);
            pos = end;
        }
        if ((flags & FCOMMENT) != 0) pos = skipCString(data, pos);
        if ((flags & FHCRC) != 0) pos += 2;                 // header parsed only for the name

        long size = 0, lines = 0;
        var buf = new byte[65536];
        try (var in = new GZIPInputStream(new ByteArrayInputStream(data), 65536)) {
            int n;
            while ((n = in.read(buf)) > 0) {
                size += n;
                for (int i = 0; i < n; i++) if (buf[i] == '\n') lines++;
            }
        }                                                   // trailer CRC and size verified by the stream

        int t = data.length - 8;
        int crc = (data[t] & 0xFF) | (data[t + 1] & 0xFF) << 8 | (data[t + 2] & 0xFF) << 16 | (data[t + 3] & 0xFF) << 24;
        System.out.print("name=" + name + "\nbytes=" + size + "\nlines=" + lines
                + "\ncrc32=" + String.format("%08x", crc) + "\n");
    }
}
