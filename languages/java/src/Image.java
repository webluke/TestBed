/*
 * Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
 *
 * Approach: read the file into a byte[], parse the ASCII header by hand, then work on flat int[]
 * arrays indexed y*w+x. The blur is separable: a horizontal 3-tap sum per row, then a vertical
 * 3-tap sum of those, then integer division by 9. This equals summing the 9 clamped neighbours.
 *
 * Java notes: bytes are signed, so pixel values are read with & 0xFF. The output is written with
 * one FileOutputStream: the ASCII header, then the pixel bytes.
 */
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

public class Image {
    /** Parsed header fields plus the offset of the first pixel byte. */
    record Header(int width, int height, int offset) {}

    static boolean isSpace(byte b) {
        return b == ' ' || b == '\t' || b == '\r' || b == '\n';
    }

    static Header parseHeader(byte[] data) {
        var fields = new String[4];        // magic, width, height, maxval
        int pos = 0;
        for (int f = 0; f < 4; f++) {
            while (isSpace(data[pos])) pos++;
            int start = pos;
            while (!isSpace(data[pos])) pos++;
            fields[f] = new String(data, start, pos - start, StandardCharsets.US_ASCII);
        }
        pos++;                              // the single whitespace byte after maxval
        if (!fields[0].equals("P6")) throw new IllegalArgumentException("not a binary PPM");
        return new Header(Integer.parseInt(fields[1]), Integer.parseInt(fields[2]), pos);
    }

    public static void main(String[] args) throws IOException {
        byte[] data = Files.readAllBytes(Path.of(args[0]));
        Header hdr = parseHeader(data);
        int w = hdr.width(), h = hdr.height();

        // grayscale: g = (299R + 587G + 114B) / 1000
        var gray = new int[w * h];
        for (int i = 0, p = hdr.offset(); i < gray.length; i++, p += 3) {
            int r = data[p] & 0xFF, g = data[p + 1] & 0xFF, b = data[p + 2] & 0xFF;
            gray[i] = (299 * r + 587 * g + 114 * b) / 1000;
        }

        // horizontal 3-tap sums with clamped edges
        var hsum = new int[w * h];
        for (int y = 0; y < h; y++) {
            int row = y * w;
            for (int x = 0; x < w; x++) {
                int left = gray[row + Math.max(x - 1, 0)];
                int right = gray[row + Math.min(x + 1, w - 1)];
                hsum[row + x] = left + gray[row + x] + right;
            }
        }

        // vertical 3-tap sums with clamped edges, then / 9
        var out = new byte[w * h];
        for (int y = 0; y < h; y++) {
            int up = Math.max(y - 1, 0) * w, mid = y * w, down = Math.min(y + 1, h - 1) * w;
            for (int x = 0; x < w; x++)
                out[mid + x] = (byte) ((hsum[up + x] + hsum[mid + x] + hsum[down + x]) / 9);
        }

        try (var f = new FileOutputStream(args[1])) {
            f.write(("P5\n" + w + " " + h + "\n255\n").getBytes(StandardCharsets.US_ASCII));
            f.write(out);
        }

        long sum = 0, weighted = 0;
        for (int i = 0; i < out.length; i++) {
            int v = out[i] & 0xFF;
            sum += v;
            weighted += (long) v * (i % 251 + 1);
        }
        System.out.print("width=" + w + "\nheight=" + h + "\nsum=" + sum + "\nweighted=" + weighted + "\n");
    }
}
