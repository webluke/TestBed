/*
 * Task: ui-list - fill a JavaFX ListView with every line of a file, select and show the middle
 * item, wait for the paint, read the control back and exit.
 * Third-party variant gui-javafx: OpenJFX 27 (javafx.controls) instead of Swing.
 *
 * Approach: all lines go into one ObservableList (FXCollections.observableArrayList(list), a
 * single bulk copy) that a ListView shows; ListView is virtualised by design (a VirtualFlow creates
 * cells only for the visible rows). The middle item is selected through the selection model and
 * scrolled into view with scrollTo, the 480x640 stage "Bench List" is shown, and after the first
 * render the count, the first and last items and the selected item are read back from the control.
 *
 * JavaFX notes: Platform.startup starts the toolkit without an Application subclass, so main()
 * keeps the scripted flow and hands each UI step to the JavaFX application thread (fx(...), a
 * runLater + CompletableFuture). "Painted" is the second animation pulse after show(): JavaFX
 * renders a pulse's frame before it starts the next one. Platform.exit + System.exit(0) end it.
 */
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import javafx.animation.AnimationTimer;
import javafx.animation.PauseTransition;
import javafx.application.Platform;
import javafx.collections.FXCollections;
import javafx.scene.Scene;
import javafx.scene.control.ListView;
import javafx.stage.Stage;
import javafx.util.Duration;

public class UiList {
    private static Stage stage;
    private static ListView<String> list;

    public static void main(String[] args) throws Exception {
        List<String> items = Files.readAllLines(Path.of(args[0]), StandardCharsets.US_ASCII);

        Platform.startup(() -> {});
        fx(() -> {
            stage = new Stage();
            stage.setTitle("Bench List");
            list = new ListView<>(FXCollections.observableArrayList(items));
            stage.setScene(new Scene(list, 480, 640));
            int mid = items.size() / 2;
            list.getSelectionModel().select(mid);
            list.scrollTo(mid);
            stage.show();
            return null;
        });
        waitForPaint();

        String report = fx(() -> {
            var m = list.getItems();
            int n = m.size();
            return "items=" + n + "\nfirst=" + m.get(0) + "\nlast=" + m.get(n - 1)
                    + "\nselected=" + list.getSelectionModel().getSelectedItem() + "\n";
        });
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
