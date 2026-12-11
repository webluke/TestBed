/*
 * Task: ui-list - fill a list with every line of a file, select and show the middle item, wait
 * for the paint, read the list back and exit. Third-party variant gui-compose: Compose
 * Multiplatform 1.13 for desktop.
 *
 * Approach: LazyColumn is Compose's standard list. It is lazy by design: it composes and measures
 * only the rows in view. Its items come from one List<String> holding all N lines in file order
 * (the bulk load). Compose has no list control with built-in selection, so the selected index is a
 * state value that a selectable() row modifier sets and that highlights the row (Material's
 * documented pattern). The middle item is selected and scrolled into view with
 * LazyListState.scrollToItem before the first frame. First paint as in ui-window: the second
 * withFrameNanos callback.
 * Read-back: the item count from the list's layout info (LazyListLayoutInfo.totalItemsCount, the
 * count the list itself reports). The selected text from the text layout of the selected row as
 * the list drew it (onTextLayout). Item 0 and item N-1 are not composed while the middle is in
 * view; a lazy list keeps no row objects for them, so they are read from the item list the
 * LazyColumn is given.
 *
 * Kotlin notes: @file:JvmName("Main"); the Compose compiler plugin comes through the kotlinc
 * @argfile; exitProcess(0) after application() returns.
 */
@file:JvmName("Main")

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Text
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import kotlinx.coroutines.delay
import java.io.File
import java.io.PrintStream
import kotlin.system.exitProcess

/** The process's stdout, kept for the report. System.out itself is pointed at stderr: skiko
 *  (Compose's Skia binding) logs with println, for example "Fallback to next API" when it finds
 *  no usable OpenGL (WSLg) and falls back to software rendering, and that must stay out of the
 *  report. */
val stdout: PrintStream = System.out.also { System.setOut(System.err) }

fun main(args: Array<String>) {
    val items: List<String> = File(args[0]).readLines()
    val mid = items.size / 2
    var selectedText = ""
    application(exitProcessOnExit = false) {
        Window(onCloseRequest = ::exitApplication, title = "Bench List",
               state = rememberWindowState(size = DpSize.Unspecified)) {
            var selected by remember { mutableIntStateOf(mid) }
            val listState = rememberLazyListState()
            MaterialTheme {
                LazyColumn(Modifier.size(480.dp, 640.dp), listState) {
                    itemsIndexed(items) { i, text ->
                        val isSelected = i == selected
                        Text(text,
                            Modifier.fillMaxWidth()
                                .selectable(isSelected, onClick = { selected = i })
                                .background(if (isSelected) MaterialTheme.colors.primary.copy(alpha = 0.25f)
                                            else MaterialTheme.colors.surface)
                                .padding(horizontal = 8.dp, vertical = 2.dp),
                            onTextLayout = { if (isSelected) selectedText = it.layoutInput.text.text })
                    }
                }
            }
            LaunchedEffect(Unit) {
                listState.scrollToItem(mid)
                withFrameNanos { }
                withFrameNanos { }                   // the first frame has been drawn
                val count = listState.layoutInfo.totalItemsCount
                stdout.print("items=$count\nfirst=${items[0]}\nlast=${items[count - 1]}\nselected=$selectedText\n")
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
