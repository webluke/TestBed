/*
 * Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
 * maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
 *
 * Approach: the PPM is read into a byte[] (interleaved RGB) and its ASCII header parsed by hand.
 * Brightness +20 and contrast x1.2 are both per-value functions, so they are applied together to
 * every channel value through one 256-entry tone curve (brightness first, then contrast, as the
 * spec orders them). The blur is separable over the whole image, each channel separately with
 * edges clamped: a horizontal [1 4 6 4 1] pass into an int[] (sums up to 4080), then a vertical
 * pass (sums up to 65280), rounded once at the end with (sum + 128) / 256. The crop copies row
 * slices with System.arraycopy.
 * GUI: AWT (java.awt, the JDK's original toolkit; GUI tier 1). The cropped image goes into a
 * java.awt.image.BufferedImage (TYPE_INT_RGB, filled with setRGB) that a Canvas (a heavyweight
 * component with its own native peer) paints 1:1 with Graphics.drawImage inside a Frame titled
 * "Photo", sized from its insets so the inner area is the image. First paint as in ui-window: the
 * Canvas's paint(Graphics), called when the OS asks it to paint, counts down a latch the first
 * time; the main thread waits for it, then an EDT task flushes drawing with Toolkit.sync and reads
 * the centre pixel back from that BufferedImage with getRGB.
 *
 * Java notes: Java's byte is signed, so pixel bytes are masked with & 0xFF. The PPM is written
 * with one FileOutputStream write per part. The frame is built on the event dispatch thread
 * (EventQueue.invokeAndWait). System.exit(0) ends the JVM deterministically (AWT's own shutdown
 * after the last window closes comes with a delay).
 */
import java.awt.Canvas;
import java.awt.Dimension;
import java.awt.EventQueue;
import java.awt.Frame;
import java.awt.Graphics;
import java.awt.Insets;
import java.awt.Toolkit;
import java.awt.image.BufferedImage;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.CountDownLatch;

public class PhotoEdit {
    private static final CountDownLatch painted = new CountDownLatch(1);
    private static Frame frame;
    private static String title;
    private static int center;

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
        var bitmap = new BufferedImage(cw, ch, BufferedImage.TYPE_INT_RGB);
        int[] rgb = new int[cw * ch];
        for (int i = 0; i < rgb.length; i++)
            rgb[i] = (cropped[i * 3] & 0xFF) << 16 | (cropped[i * 3 + 1] & 0xFF) << 8 | (cropped[i * 3 + 2] & 0xFF);
        bitmap.setRGB(0, 0, cw, ch, rgb, 0, cw);
        EventQueue.invokeAndWait(() -> {
            frame = new Frame("Photo");
            var view = new Canvas() {
                @Override
                public void paint(Graphics g) {
                    g.drawImage(bitmap, 0, 0, null);
                    painted.countDown();              // first (and any later) paint from the OS
                }
            };
            view.setPreferredSize(new Dimension(cw, ch));
            frame.add(view);
            frame.addNotify();                        // create the native peers to learn the insets
            Insets in = frame.getInsets();
            frame.setSize(cw + in.left + in.right, ch + in.top + in.bottom);   // inner size = the image
            frame.setResizable(false);
            frame.setLocationRelativeTo(null);
            frame.setVisible(true);
        });
        painted.await();
        EventQueue.invokeAndWait(() -> {
            Toolkit.getDefaultToolkit().sync();
            // 7. Read the centre pixel back from the BufferedImage the window shows.
            title = frame.getTitle();
            center = bitmap.getRGB(cw / 2, ch / 2);
        });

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
                + "\ncenter=" + cw / 2 + "," + ch / 2 + ":" + (center >> 16 & 0xFF) + "," + (center >> 8 & 0xFF) + "," + (center & 0xFF) + "\n");
        System.out.flush();

        holdForScreenshot();
        EventQueue.invokeAndWait(() -> frame.dispose());
        System.exit(0);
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

    /** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
     *  open for that many ms, then return. AWT has no timer class of its own; its event loop runs on
     *  its own thread (the EDT), so waiting here on the main thread keeps the window live and
     *  repainting. */
    static void holdForScreenshot() throws InterruptedException {
        String ms = System.getenv("BENCH_HOLD_MS");
        if (ms == null || ms.isBlank()) return;
        Thread.sleep(Long.parseLong(ms.trim()));
    }
}
