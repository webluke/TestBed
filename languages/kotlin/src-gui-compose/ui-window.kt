/*
 * Task: ui-window - open a window with a label and a button, wait for the first paint, read the
 * widgets back and exit. Third-party variant gui-compose: Compose Multiplatform 1.13 for desktop.
 *
 * Approach: Compose Desktop's application { Window { ... } } on the AWT event thread, with a
 * Material Text and Button in a Row. The window wraps its content (window size unspecified), and
 * the content is 480x320 dp, so the inner size is 480x320 at 100% scaling.
 * First paint: a LaunchedEffect in the window waits for two frame callbacks (withFrameNanos).
 * Compose runs the frame callbacks before it draws a frame, so the second callback runs after the
 * first frame was drawn and presented.
 * Read-back: the title from the AWT window Compose created (FrameWindowScope.window); the label and
 * button texts from the text layouts Compose measured and drew for those widgets (onTextLayout ->
 * TextLayoutResult.layoutInput.text). Compose widgets keep no text property of their own; the
 * layout result is the text the widget actually shows.
 *
 * Kotlin notes: @file:JvmName("Main") gives the class a fixed name for the run line. The Compose
 * compiler plugin from the Kotlin distribution (lib/compose-compiler-plugin.jar) is passed to
 * kotlinc through the @argfile, because kotlinc.cmd on Windows splits arguments at '='.
 * application(exitProcessOnExit = false) returns when exitApplication() has closed the windows;
 * exitProcess(0) then ends the JVM without AWT's shutdown delay.
 */
@file:JvmName("Main")

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.material.Button
import androidx.compose.material.Text
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import kotlinx.coroutines.delay
import java.io.PrintStream
import kotlin.system.exitProcess

/** The process's stdout, kept for the report. System.out itself is pointed at stderr: skiko
 *  (Compose's Skia binding) logs with println, for example "Fallback to next API" when it finds
 *  no usable OpenGL (WSLg) and falls back to software rendering, and that must stay out of the
 *  report. */
val stdout: PrintStream = System.out.also { System.setOut(System.err) }

fun main() {
    var labelText = ""
    var buttonText = ""
    application(exitProcessOnExit = false) {
        Window(onCloseRequest = ::exitApplication, title = "Bench",
               state = rememberWindowState(size = DpSize.Unspecified)) {
            Row(Modifier.size(480.dp, 320.dp), Arrangement.spacedBy(24.dp, Alignment.CenterHorizontally),
                Alignment.CenterVertically) {
                Text("Hello, World!", onTextLayout = { labelText = it.layoutInput.text.text })
                Button(onClick = ::exitApplication) {
                    Text("Quit", onTextLayout = { buttonText = it.layoutInput.text.text })
                }
            }
            LaunchedEffect(Unit) {
                withFrameNanos { }
                withFrameNanos { }                   // the first frame has been drawn
                stdout.print("window=${window.title}\nlabel=$labelText\nbutton=$buttonText\n")
                stdout.flush()
                holdForScreenshot()
                exitApplication()
            }
        }
    }
    exitProcess(0)
}

/** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
 *  open for that many ms. delay() suspends on Compose's UI dispatcher, so the event loop keeps
 *  running and repainting. */
suspend fun holdForScreenshot() {
    val ms = System.getenv("BENCH_HOLD_MS")?.trim()?.toLongOrNull() ?: return
    delay(ms)
}
