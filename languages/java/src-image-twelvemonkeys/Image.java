/*
 * Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
 *
 * Third-party variant image-twelvemonkeys: the PPM is decoded by TwelveMonkeys imageio-pnm 3.15
 * (an ImageIO plugin, found by ImageIO.read through the jar's service registration).
 *
 * Approach: ImageIO.read returns a BufferedImage; its Raster's getPixels gives the R, G, B samples
 * of every pixel in row-major order. Everything after the decode stays hand-written on flat int[]
 * arrays indexed y*w+x, because the spec's integer formulas are not what a library computes. The blur is separable: a horizontal 3-tap sum per row, then a vertical
 * 3-tap sum of those, then integer division by 9. This equals summing the 9 clamped neighbours.
 *
 * The PGM is written by hand too: TwelveMonkeys' PNM writer always adds a "# CREATOR" comment
 * line, and the expected file starts with exactly "P5\n<w> <h>\n255\n".
 *
 * Java notes: the output is written with one FileOutputStream: the ASCII header, then the pixel
 * bytes.
 */
import java.awt.image.BufferedImage;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import javax.imageio.ImageIO;

public class Image {
    public static void main(String[] args) throws IOException {
        BufferedImage img = ImageIO.read(new File(args[0]));
        if (img == null) throw new IOException("no ImageIO reader for " + args[0]);
        int w = img.getWidth(), h = img.getHeight();
        if (img.getRaster().getNumBands() != 3) throw new IOException("not an RGB image");
        int[] rgb = img.getRaster().getPixels(0, 0, w, h, (int[]) null);   // R, G, B per pixel

        // grayscale: g = (299R + 587G + 114B) / 1000
        var gray = new int[w * h];
        for (int i = 0, p = 0; i < gray.length; i++, p += 3)
            gray[i] = (299 * rgb[p] + 587 * rgb[p + 1] + 114 * rgb[p + 2]) / 1000;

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
