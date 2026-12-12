// Task: ui-list - fill a list with every line of a file, select and show the middle item, wait
// for the paint, read the control back and exit. First-party package variant gui-maui: .NET MAUI
// (Microsoft), code-only.
//
// Approach: MAUI's list control, CollectionView, in a window "Bench List" (480x640). All lines go
// in at once as its ItemsSource (a string[]); with no ItemTemplate each row shows the item's text.
// CollectionView virtualizes (a WinUI ListView on Windows, a UICollectionView on Mac Catalyst), so
// only the rows in view get platform cells. The middle item is selected with SelectedItem and
// scrolled to (ScrollTo, centred) when the page has loaded; first paint as in ui-window. The count,
// item 0, item N-1 and the selected item are read back through the control (ItemsSource,
// SelectedItem).
//
// Mac Catalyst is slow here (about 8 s at 100,000 lines against Avalonia's 0.5 s): MAUI's
// CollectionView on UIKit takes about 5 s to take the items even with no selection and no scroll,
// and ScrollTo to the middle about 3 s more; ItemSizingStrategy.MeasureFirstItem does not change it.
// CollectionView is MAUI's list control (ListView is obsolete), so this is the cost as it stands.
//
// C# notes: Platform.cs has the code-only entry point (see ui-window.cs).
using System.Collections;
using Microsoft.Maui;
using Microsoft.Maui.Controls;

sealed class BenchApp : Application
{
    protected override Window CreateWindow(IActivationState? activationState)
    {
        string[] items = File.ReadAllLines(Program.Args[0]);
        int mid = items.Length / 2;
        var list = new CollectionView { ItemsSource = items, SelectionMode = SelectionMode.Single, SelectedItem = items[mid] };
        var page = new ContentPage { Content = list };
        var window = new Window(page) { Title = "Bench List", Width = 480, Height = 640 };
        page.Loaded += (_, _) =>
        {
            list.ScrollTo(mid, position: ScrollToPosition.Center, animate: false);
            Program.AfterFirstFrame(page, () =>
            {
                var source = (IList)list.ItemsSource;
                int n = source.Count;
                Program.Finish($"items={n}\nfirst={source[0]}\nlast={source[n - 1]}\nselected={list.SelectedItem}\n");
            });
        };
        return window;
    }
}
