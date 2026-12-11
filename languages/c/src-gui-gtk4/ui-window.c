/*
 * Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
 * paint, read the texts back from the widgets, and exit.
 *
 * Third-party variant: GTK 4 (LGPL-2.1+), the same code on Windows (MSYS2 UCRT64 build), macOS
 * (Homebrew) and Linux (distro package). No GtkApplication: gtk_init() and a hand-run GLib main
 * context, so the program decides when to stop. A GtkWindow holds a vertical GtkBox with a
 * GtkLabel and a GtkButton. "Painted" is the toolkit's own signal: the first "after-paint" of the
 * window's GdkFrameClock (connected when the window is realized). The texts come back from
 * gtk_window_get_title, gtk_label_get_text and gtk_button_get_label.
 */
#include <stdio.h>
#include <stdlib.h>

#include <gtk/gtk.h>

static gboolean painted, hold_over;

static void on_after_paint(GdkFrameClock *clock, gpointer data)
{
    (void)clock; (void)data;
    painted = TRUE;
}

static void on_realize(GtkWidget *win, gpointer data)
{
    (void)data;
    g_signal_connect(gtk_widget_get_frame_clock(win), "after-paint", G_CALLBACK(on_after_paint), NULL);
}

static gboolean end_hold(gpointer data)
{
    (void)data;
    hold_over = TRUE;
    return G_SOURCE_REMOVE;
}

/* For screenshots only: with BENCH_HOLD_MS set, keep the window up that long with the main loop
   running (a GLib timeout, so it keeps repainting). */
static void hold_for_screenshot(void)
{
    const char *s = getenv("BENCH_HOLD_MS");
    long ms = s && *s ? strtol(s, NULL, 10) : 0;
    if (ms <= 0)
        return;
    g_timeout_add((guint)ms, end_hold, NULL);
    while (!hold_over)
        g_main_context_iteration(NULL, TRUE);
}

int main(void)
{
    gtk_init();
    GtkWidget *win = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(win), "Bench");
    gtk_window_set_default_size(GTK_WINDOW(win), 480, 320);
    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12);
    gtk_widget_set_valign(box, GTK_ALIGN_CENTER);
    GtkWidget *label = gtk_label_new("Hello, World!");
    GtkWidget *button = gtk_button_new_with_label("Quit");
    gtk_widget_set_halign(button, GTK_ALIGN_CENTER);
    gtk_box_append(GTK_BOX(box), label);
    gtk_box_append(GTK_BOX(box), button);
    gtk_window_set_child(GTK_WINDOW(win), box);

    g_signal_connect(win, "realize", G_CALLBACK(on_realize), NULL);
    gtk_window_present(GTK_WINDOW(win));
    while (!painted)
        g_main_context_iteration(NULL, TRUE);

    printf("window=%s\n", gtk_window_get_title(GTK_WINDOW(win)));
    printf("label=%s\n", gtk_label_get_text(GTK_LABEL(label)));
    printf("button=%s\n", gtk_button_get_label(GTK_BUTTON(button)));
    fflush(stdout);

    hold_for_screenshot();
    gtk_window_destroy(GTK_WINDOW(win));
    while (g_main_context_pending(NULL))
        g_main_context_iteration(NULL, FALSE);
    return 0;
}
