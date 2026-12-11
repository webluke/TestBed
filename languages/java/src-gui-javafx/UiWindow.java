/*
 * Task: ui-window - open a window with a label and a button, wait for the first paint, read the
 * widgets back and exit.
 * Third-party variant gui-javafx: OpenJFX 27 (javafx.controls) instead of Swing.
 *
 * Approach: a Stage titled "Bench" with a Scene of 480x320 (the inner size) holding an HBox with a
 * Label and a Button. The stage is shown on the JavaFX application thread; after the first render
 * the title, label and button text are read back from the controls.
 *
 * JavaFX notes: Platform.startup starts the toolkit without an Application subclass, so main()
 * keeps the scripted flow and hands each UI step to the JavaFX application thread (fx(...), a
 * runLater + CompletableFuture). "Painted" is the second animation pulse after show(): JavaFX
 * renders a pulse's frame before it starts the next one. Platform.exit + System.exit(0) end it.
 */
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import javafx.animation.AnimationTimer;
import javafx.animation.PauseTransition;
import javafx.application.Platform;
import javafx.geometry.Pos;
import javafx.scene.Scene;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.layout.HBox;
import javafx.stage.Stage;
import javafx.util.Duration;

public class UiWindow {
    private static Stage stage;
    private static Label label;
    private static Button button;

    public static void main(String[] args) throws Exception {
        Platform.startup(() -> {});
        fx(() -> {
            stage = new Stage();
            stage.setTitle("Bench");
            label = new Label("Hello, World!");
            button = new Button("Quit");
            button.setOnAction(e -> stage.close());
            var box = new HBox(24, label, button);
            box.setAlignment(Pos.CENTER);
            stage.setScene(new Scene(box, 480, 320));       // inner (client) size
            stage.show();
            return null;
        });
        waitForPaint();

        String report = fx(() -> "window=" + stage.getTitle() + "\nlabel=" + label.getText() + "\nbutton=" + button.getText() + "\n");
        System.out.print(report);
        System.out.flush();

        holdForScreenshot();
        fx(() -> {
            stage.close();
            return null;
        });
        Platform.exit();
        System.exit(0);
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
