/*
 * Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
 * maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
 *
 * Third-party variant image-twelvemonkeys: the PPM is decoded by TwelveMonkeys imageio-pnm 3.15
 * (an ImageIO plugin, found by ImageIO.read through the jar's service registration). The decoded
 * BufferedImage's Raster gives the R, G, B samples (getPixels), which become the interleaved RGB
 * byte[] the rest works on. Everything after the decode stays as in the stdlib row, including the
 * PPM header: TwelveMonkeys' PNM writer always adds a "# CREATOR" comment line, and the expected
 * file starts with exactly "P6\n<w> <h>\n255\n".
 *
 * Approach: Brightness +20 and contrast x1.2 are both per-value functions, so they are applied together to
 * every channel value through one 256-entry tone curve (brightness first, then contrast, as the
 * spec orders them). The blur is separable over the whole image, each channel separately with
 * edges clamped: a horizontal [1 4 6 4 1] pass into an int[] (sums up to 4080), then a vertical
 * pass (sums up to 65280), rounded once at the end with (sum + 128) / 256. The crop copies row
 * slices with System.arraycopy.
 * GUI: Swing (GUI tier 1, part of every JDK). The cropped image goes into a
 * java.awt.image.BufferedImage (TYPE_INT_RGB, filled with setRGB) that a small JComponent paints
 * 1:1 with Graphics.drawImage inside a JFrame titled "Photo". As in ui-window, the frame is shown
 * on the event dispatch thread (EDT), then a second EDT task forces the first paint with
 * paintImmediately + Toolkit.sync and reads the centre pixel back from that BufferedImage with
 * getRGB.
 *
 * Java notes: Java's byte is signed, so pixel bytes are masked with & 0xFF. The PPM is written
 * with one FileOutputStream write per part. System.exit(0) ends the JVM deterministically (AWT's
 * own shutdown after the last window closes comes with a delay).
 */
import java.awt.Dimension;
import java.awt.Graphics;
import java.awt.Toolkit;
import java.awt.image.BufferedImage;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CountDownLatch;
import javax.imageio.ImageIO;
import javax.swing.JComponent;
import javax.swing.JFrame;
import javax.swing.SwingUtilities;
import javax.swing.Timer;

public class PhotoEdit {
    private static JFrame frame;
    private static String title;
    private static int center;

    public static void main(String[] args) throws Exception {
        int cx = Integer.parseInt(args[2]), cy = Integer.parseInt(args[3]);
        int cw = Integer.parseInt(args[4]), ch = Integer.parseInt(args[5]);

        // 1. Decode the P6 PPM with ImageIO (TwelveMonkeys).
        BufferedImage decoded = ImageIO.read(new File(args[0]));
        if (decoded == null) throw new IOException("no ImageIO reader for " + args[0]);
        int w = decoded.getWidth(), h = decoded.getHeight();
        if (decoded.getRaster().getNumBands() != 3) throw new IOException("not an RGB image");
        int[] samples = decoded.getRaster().getPixels(0, 0, w, h, (int[]) null);   // R, G, B per pixel
        int stride = w * 3;
        byte[] image = new byte[stride * h];
        for (int i = 0; i < image.length; i++) image[i] = (byte) samples[i];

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
        SwingUtilities.invokeAndWait(() -> {
            frame = new JFrame("Photo");
            frame.setDefaultCloseOperation(JFrame.DISPOSE_ON_CLOSE);
            var view = new JComponent() {
                @Override
                protected void paintComponent(Graphics g) {
                    g.drawImage(bitmap, 0, 0, null);
                }
            };
            view.setPreferredSize(new Dimension(cw, ch));     // inner (client) size
            frame.setContentPane(view);
            frame.pack();
            frame.setLocationRelativeTo(null);
            frame.setVisible(true);
        });
        SwingUtilities.invokeAndWait(() -> {
            var root = frame.getRootPane();
            root.paintImmediately(0, 0, root.getWidth(), root.getHeight());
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
        SwingUtilities.invokeAndWait(() -> frame.dispose());
        System.exit(0);
    }

    static int clamp(int v, int size) { return v < 0 ? 0 : v >= size ? size - 1 : v; }

    /** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
     *  open with the event loop running for that many ms (a Swing timer on the EDT), then return. */
    static void holdForScreenshot() throws InterruptedException {
        String ms = System.getenv("BENCH_HOLD_MS");
        if (ms == null || ms.isBlank()) return;
        var done = new CountDownLatch(1);
        SwingUtilities.invokeLater(() -> {
            var timer = new Timer(Integer.parseInt(ms.trim()), e -> done.countDown());
            timer.setRepeats(false);
            timer.start();
        });
        done.await();
    }
}
