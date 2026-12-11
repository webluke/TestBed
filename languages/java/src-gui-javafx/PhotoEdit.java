/*
 * Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
 * maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
 * Third-party variant gui-javafx: OpenJFX 27 (javafx.controls) instead of Swing. The pixel maths,
 * the PPM parsing and writing are the stdlib row's.
 *
 * Approach: the PPM is read into a byte[] (interleaved RGB) and its ASCII header parsed by hand.
 * Brightness +20 and contrast x1.2 go through one 256-entry tone curve; the blur is separable over
 * the whole image with edges clamped (horizontal [1 4 6 4 1] sums into an int[], then the vertical
 * pass, rounded once with (sum + 128) / 256); the crop copies row slices.
 * GUI: the cropped RGB bytes go into a javafx.scene.image.WritableImage through its PixelWriter
 * (PixelFormat.getByteRgbInstance, one setPixels call), shown 1:1 by an ImageView in a stage
 * "Photo" whose scene is w x h. After the first render the centre pixel is read back from that
 * WritableImage with its PixelReader (getArgb).
 *
 * JavaFX notes: Platform.startup starts the toolkit without an Application subclass, so main()
 * keeps the scripted flow and hands each UI step to the JavaFX application thread (fx(...), a
 * runLater + CompletableFuture). "Painted" is the second animation pulse after show(): JavaFX
 * renders a pulse's frame before it starts the next one. Platform.exit + System.exit(0) end it.
 */
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import javafx.animation.AnimationTimer;
import javafx.animation.PauseTransition;
import javafx.application.Platform;
import javafx.scene.Group;
import javafx.scene.Scene;
import javafx.scene.image.ImageView;
import javafx.scene.image.PixelFormat;
import javafx.scene.image.WritableImage;
import javafx.stage.Stage;
import javafx.util.Duration;

public class PhotoEdit {
    private static Stage stage;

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

        // 6. Show it in a window, 1:1, and wait for the first render.
        Platform.startup(() -> {});
        var bitmap = new WritableImage(cw, ch);
        bitmap.getPixelWriter().setPixels(0, 0, cw, ch, PixelFormat.getByteRgbInstance(), cropped, 0, cw * 3);
        fx(() -> {
            stage = new Stage();
            stage.setTitle("Photo");
            stage.setScene(new Scene(new Group(new ImageView(bitmap)), cw, ch));   // inner (client) size
            stage.show();
            return null;
        });
        waitForPaint();
        // 7. Read the centre pixel back from the WritableImage the window shows.
        String title = fx(stage::getTitle);
        int center = fx(() -> bitmap.getPixelReader().getArgb(cw / 2, ch / 2));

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
        fx(() -> {
            stage.close();
            return null;
        });
        Platform.exit();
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

    /** Runs a step on the JavaFX application thread and returns its result to the calling (main) thread. */
    static <T> T fx(Callable<T> step) throws Exception {
        var result = new CompletableFuture<T>();
        Platform.runLater(() -> {
            try {
                result.complete(step.call());
            } catch (Throwable e) {
                result.completeExceptionally(e);
            }
        });
        try {
            return result.get();
        } catch (ExecutionException e) {
            throw e.getCause() instanceof Exception x ? x : new RuntimeException(e.getCause());
        }
    }

    /** Blocks until the shown stage has been rendered. An AnimationTimer runs once per pulse; a
     *  pulse does not start before the previous pulse's frame has been rendered, so the second
     *  callback after show() means the first frame with the window is on screen. */
    static void waitForPaint() throws InterruptedException {
        var painted = new CountDownLatch(1);
        Platform.runLater(() -> new AnimationTimer() {
            int pulses;

            @Override
            public void handle(long now) {
                if (++pulses == 2) {
                    stop();
                    painted.countDown();
                }
            }
        }.start());
        painted.await();
    }

    /** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
     *  open with the event loop running for that many ms (a JavaFX PauseTransition), then return. */
    static void holdForScreenshot() throws InterruptedException {
        String ms = System.getenv("BENCH_HOLD_MS");
        if (ms == null || ms.isBlank()) return;
        var done = new CountDownLatch(1);
        Platform.runLater(() -> {
            var pause = new PauseTransition(Duration.millis(Integer.parseInt(ms.trim())));
            pause.setOnFinished(e -> done.countDown());
            pause.play();
        });
        done.await();
    }
}
