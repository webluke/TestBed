/*
 * Task: ui-list - a window titled "Bench List" with the toolkit's standard list control holding
 * all N lines of the input file; select item N/2, scroll it into view, wait for the first paint,
 * read the count, the first, last and selected texts back from the control.
 *
 * Third-party variant: GTK 4 (LGPL-2.1+). GTK 4's list control for long lists is GtkListView: a
 * model (here a GtkStringList, filled in one call from the lines) shown through a
 * GtkSignalListItemFactory that creates a GtkLabel per visible row and binds the row's string to
 * it, so only the visible rows have widgets (the toolkit's own recycling; no custom widget).
 * Selection is a GtkSingleSelection; gtk_list_view_scroll_to selects, focuses and scrolls to N/2. The
 * file is read with stdio (the lines are ASCII). Painted = first after-paint of the window's
 * GdkFrameClock. The answers are read back from the list view's model.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

static void setup_row(GtkSignalListItemFactory *f, GtkListItem *item, gpointer data)
{
    (void)f; (void)data;
    GtkWidget *label = gtk_label_new(NULL);
    gtk_label_set_xalign(GTK_LABEL(label), 0);
    gtk_list_item_set_child(item, label);
}

static void bind_row(GtkSignalListItemFactory *f, GtkListItem *item, gpointer data)
{
    (void)f; (void)data;
    GtkStringObject *s = gtk_list_item_get_item(item);
    gtk_label_set_text(GTK_LABEL(gtk_list_item_get_child(item)), gtk_string_object_get_string(s));
}

/* The text of item i of a GtkStringList model. */
static const char *item_text(GListModel *model, guint i)
{
    GtkStringObject *s = g_list_model_get_item(model, i);
    const char *text = gtk_string_object_get_string(s);
    g_object_unref(s);                      /* the list keeps its own reference */
    return text;
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: ui-list list.txt\n");
        return 2;
    }
    /* Read the whole file and split it into lines (NUL-terminated in place). */
    FILE *f = fopen(argv[1], "rb");
    if (!f) {
        fprintf(stderr, "cannot open %s\n", argv[1]);
        return 1;
    }
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *text = malloc((size_t)size + 1);
    if (!text || fread(text, 1, (size_t)size, f) != (size_t)size)
        return 1;
    fclose(f);
    text[size] = '\0';
    size_t n = 0;
    for (long i = 0; i < size; i++)
        n += text[i] == '\n';
    if (size > 0 && text[size - 1] != '\n')
        n++;
    const char **lines = malloc((n + 1) * sizeof *lines);
    size_t k = 0;
    for (char *p = text; *p && k < n; k++) {
        char *nl = strchr(p, '\n');
        lines[k] = p;
        if (!nl)
            break;
        *nl = '\0';
        if (nl > p && nl[-1] == '\r')
            nl[-1] = '\0';
        p = nl + 1;
    }
    lines[n] = NULL;

    gtk_init();
    GtkStringList *strings = gtk_string_list_new(lines);
    GtkSingleSelection *selection = gtk_single_selection_new(G_LIST_MODEL(strings));
    GtkListItemFactory *factory = gtk_signal_list_item_factory_new();
    g_signal_connect(factory, "setup", G_CALLBACK(setup_row), NULL);
    g_signal_connect(factory, "bind", G_CALLBACK(bind_row), NULL);
    GtkWidget *view = gtk_list_view_new(GTK_SELECTION_MODEL(selection), factory);
    GtkWidget *scroller = gtk_scrolled_window_new();
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), view);

    GtkWidget *win = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(win), "Bench List");
    gtk_window_set_default_size(GTK_WINDOW(win), 480, 640);
    gtk_window_set_child(GTK_WINDOW(win), scroller);
    g_signal_connect(win, "realize", G_CALLBACK(on_realize), NULL);

    guint mid = (guint)(n / 2);
    gtk_window_present(GTK_WINDOW(win));
    /* After present: the window's initial focus lands on row 0 and would move the selection there.
       Selecting with GTK_LIST_SCROLL_FOCUS makes N/2 the focused row as well. */
    gtk_list_view_scroll_to(GTK_LIST_VIEW(view), mid, GTK_LIST_SCROLL_SELECT | GTK_LIST_SCROLL_FOCUS, NULL);
    while (!painted)
        g_main_context_iteration(NULL, TRUE);

    GListModel *model = G_LIST_MODEL(gtk_list_view_get_model(GTK_LIST_VIEW(view)));
    guint count = g_list_model_get_n_items(model);
    GtkStringObject *sel = gtk_single_selection_get_selected_item(GTK_SINGLE_SELECTION(model));
    printf("items=%u\n", count);
    printf("first=%s\n", count ? item_text(model, 0) : "");
    printf("last=%s\n", count ? item_text(model, count - 1) : "");
    printf("selected=%s\n", sel ? gtk_string_object_get_string(sel) : "");
    fflush(stdout);

    hold_for_screenshot();
    gtk_window_destroy(GTK_WINDOW(win));
    while (g_main_context_pending(NULL))
        g_main_context_iteration(NULL, FALSE);
    free(lines);
    free(text);
    return 0;
}
