// Task: ui-window - open a window with a label and a button, wait for the first paint, read the
// widgets back and exit. First-party package variant gui-maui: .NET MAUI (Microsoft), code-only.
//
// Approach: a MAUI Application whose CreateWindow returns a Window "Bench" (480x320) holding a
// ContentPage with a Label and a Button in a horizontal stack. First paint: after the page's Loaded
// event, the platform's second frame (Platform.cs). The title and texts are read back from the
// controls (Window.Title, Label.Text, Button.Text).
//
// C# notes: Platform.cs has the code-only entry point for Windows (WinUI 3) and Mac Catalyst, so
// this file is the same on both.
using Microsoft.Maui;
using Microsoft.Maui.Controls;

sealed class BenchApp : Application
{
    protected override Window CreateWindow(IActivationState? activationState)
    {
        var label = new Label { Text = "Hello, World!", VerticalOptions = LayoutOptions.Center };
        var button = new Button { Text = "Quit" };
        var page = new ContentPage
        {
            Content = new HorizontalStackLayout
            {
                Spacing = 24, HorizontalOptions = LayoutOptions.Center, VerticalOptions = LayoutOptions.Center,
                Children = { label, button },
            },
        };
        var window = new Window(page) { Title = "Bench", Width = 480, Height = 320 };
        button.Clicked += (_, _) => Program.Finish("");
        Program.AfterFirstFrame(page, () =>
            Program.Finish($"window={window.Title}\nlabel={label.Text}\nbutton={button.Text}\n"));
        return window;
    }
}
