/*
 * Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
 * maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
 * Third-party variant gui-swt: Eclipse SWT 3.136 (native widgets: Win32, GTK 3, Cocoa). The pixel
 * maths, the PPM parsing and writing are the stdlib row's.
 *
 * Approach: the PPM is read into a byte[] (interleaved RGB) and its ASCII header parsed by hand.
 * Brightness +20 and contrast x1.2 go through one 256-entry tone curve; the blur is separable over
 * the whole image with edges clamped (horizontal [1 4 6 4 1] sums into an int[], then the vertical
 * pass, rounded once with (sum + 128) / 256); the crop copies row slices.
 * GUI: the cropped RGB bytes become an SWT ImageData (24 bits, direct RGB palette 0xFF0000,
 * 0xFF00, 0xFF, one setPixels-style copy into its data) and an Image, drawn 1:1 at (0, 0) by a
 * Canvas's paint listener in a shell "Photo" whose inner size is w x h. Painted = the canvas's
 * first SWT.Paint, after it has drawn the image. The centre pixel is read back from that Image
 * (getImageData().getPixel, through its palette). SWT is single-threaded: main() is the UI
 * thread and runs the event loop itself.
 */
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.PaletteData;
import org.eclipse.swt.graphics.RGB;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;

public class PhotoEdit {
    static boolean painted, held;

    public static void main(String[] args) throws Exception {
        int cx = Integer.parseInt(args[2]), cy = Integer.parseInt(args[3]);
        int cw = Integer.parseInt(args[4]), ch = Integer.parseInt(args[5]);

        // 1. Parse the P6 PPM.
        byte[] ppm = Files.readAllBytes(Path.of(args[0]));
        int[] pos = { 0 };
        if (!nextToken(ppm, pos).equals("P6")) throw new IOException("not a binary PPM (P6)");
        int w = Integer.parseInt(nextToken(ppm, pos));
        int h = Integer.parseInt(nextToken(ppm, pos));
        nextToken(ppm, pos);                                  // maxval, always 255
        int start = pos[0] + 1;                               // exactly one whitespace byte
        int stride = w * 3;
        byte[] image = new byte[stride * h];
        System.arraycopy(ppm, start, image, 0, image.length);

        // 2 + 3. Brightness +20, then contrast x1.2 around 128, as one tone curve.
        byte[] curve = new byte[256];
        for (int v = 0; v < 256; v++) {
            int b = Math.min(255, v + 20);
            int t = 6 * b - 128;
            curve[v] = (byte) (t <= 0 ? 0 : Math.min(255, t / 5));
        }
        for (int i = 0; i < image.length; i++) image[i] = curve[image[i] & 0xFF];

        // 4. Gaussian blur 5x5 (separable), edges clamped.
        int[] k = { 1, 4, 6, 4, 1 };
        int[] hsum = new int[image.length];
        for (int y = 0; y < h; y++) {
            int row = y * stride;
            for (int x = 0; x < w; x++)
                for (int c = 0; c < 3; c++) {
                    int s = 0;
                    for (int d = -2; d <= 2; d++) s += k[d + 2] * (image[row + clamp(x + d, w) * 3 + c] & 0xFF);
                    hsum[row + x * 3 + c] = s;
                }
        }
        byte[] blurred = new byte[image.length];
        for (int y = 0; y < h; y++) {
            int row = y * stride;
            for (int i = 0; i < stride; i++) {
                int s = 0;
                for (int d = -2; d <= 2; d++) s += k[d + 2] * hsum[clamp(y + d, h) * stride + i];
                blurred[row + i] = (byte) ((s + 128) / 256);
            }
        }

        // 5. Crop.
        byte[] cropped = new byte[cw * ch * 3];
        for (int y = 0; y < ch; y++)
            System.arraycopy(blurred, (cy + y) * stride + cx * 3, cropped, y * cw * 3, cw * 3);

        // 6. Show it in a window, 1:1, and wait for the first paint.
        Display display = new Display();
        var data = new ImageData(cw, ch, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
        for (int y = 0; y < ch; y++) {
            int[] row = new int[cw];
            for (int x = 0; x < cw; x++) {
                int i = (y * cw + x) * 3;
                row[x] = (cropped[i] & 0xFF) << 16 | (cropped[i + 1] & 0xFF) << 8 | (cropped[i + 2] & 0xFF);
            }
            data.setPixels(0, y, cw, row, 0);
        }
        Image bitmap = new Image(display, data);
        Shell shell = new Shell(display);
        shell.setText("Photo");
        shell.setLayout(new FillLayout());
        Canvas canvas = new Canvas(shell, SWT.NO_BACKGROUND);
        canvas.addListener(SWT.Paint, e -> {
            e.gc.drawImage(bitmap, 0, 0);
            painted = true;
        });
        var trim = shell.computeTrim(0, 0, cw, ch);
        shell.setSize(trim.width, trim.height);
        shell.open();
        while (!painted) if (!display.readAndDispatch()) display.sleep();

        // 7. Read the centre pixel back from the Image the window shows.
        String title = shell.getText();
        ImageData shown = bitmap.getImageData();
        RGB center = shown.palette.getRGB(shown.getPixel(cw / 2, ch / 2));

        // 8. Write the PPM.
        try (var out = new FileOutputStream(args[1])) {
            out.write(("P6\n" + cw + " " + ch + "\n255\n").getBytes(StandardCharsets.US_ASCII));
            out.write(cropped);
        }

        // 9. Per-channel sums.
        long r = 0, g = 0, b = 0;
        for (int i = 0; i < cropped.length; i += 3) {
            r += cropped[i] & 0xFF;
            g += cropped[i + 1] & 0xFF;
            b += cropped[i + 2] & 0xFF;
        }
        System.out.print("window=" + title + "\nwidth=" + cw + "\nheight=" + ch + "\nsum_r=" + r + "\nsum_g=" + g + "\nsum_b=" + b
                + "\ncenter=" + cw / 2 + "," + ch / 2 + ":" + center.red + "," + center.green + "," + center.blue + "\n");
        System.out.flush();

        String ms = System.getenv("BENCH_HOLD_MS");                 // screenshots only
        if (ms != null && !ms.isBlank()) {
            display.timerExec(Integer.parseInt(ms.trim()), () -> held = true);
            while (!held) if (!display.readAndDispatch()) display.sleep();
        }
        shell.dispose();
        bitmap.dispose();
        display.dispose();
    }

    static int clamp(int v, int size) { return v < 0 ? 0 : v >= size ? size - 1 : v; }

    /** Next whitespace-separated ASCII token of the PPM header; pos[0] is advanced past it. */
    static String nextToken(byte[] data, int[] pos) {
        int p = pos[0];
        while (Character.isWhitespace(data[p])) p++;
        int start = p;
        while (!Character.isWhitespace(data[p])) p++;
        pos[0] = p;
        return new String(data, start, p - start, StandardCharsets.US_ASCII);
    }
}
