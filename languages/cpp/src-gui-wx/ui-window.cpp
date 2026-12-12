// Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
// paint, read the texts back from the widgets, and exit.
//
// Third-party variant: wxWidgets 3.3.4 (wxWindows Library Licence), the same code on every OS: a
// wxFrame holding a wxPanel with a wxBoxSizer, a wxStaticText and a wxButton - native controls of
// each platform (Win32, Cocoa, GTK 3). wxEntry runs the app; from its main loop the program runs step by step
// with a nested wxGUIEventLoop of its own, as the Qt row does with processEvents.
// "Painted" is the toolkit's own event: the label's first wxEVT_PAINT. On Windows the button is a
// child window with paint messages of its own, so the events ready after that one are handled
// too (DispatchTimeout(0) until none is left) before the texts are read. On GTK the label is a
// GtkLabel without a window of its own, which gets no wxEVT_PAINT, so there the panel's first
// wxEVT_PAINT is the signal: GTK draws the panel's children in the same draw pass, right after the
// panel's handler, so the label is drawn before Dispatch() returns. The texts come back from
// GetTitle() and the controls' GetLabel().
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with the event loop running.
#include <cstdio>
#include <cstdlib>

#include <wx/evtloop.h>
#include <wx/stopwatch.h>
#include <wx/wx.h>

namespace {

long hold_ms()
{
    const char* s = std::getenv("BENCH_HOLD_MS");
    return s && *s ? std::strtol(s, nullptr, 10) : 0;
}

int run()
{
    wxGUIEventLoop loop;
    wxEventLoopActivator activate(&loop);

    auto* frame = new wxFrame(nullptr, wxID_ANY, "Bench", wxDefaultPosition, wxSize(480, 320));
    auto* panel = new wxPanel(frame);
    auto* sizer = new wxBoxSizer(wxVERTICAL);
    auto* label = new wxStaticText(panel, wxID_ANY, "Hello, World!", wxDefaultPosition, wxDefaultSize, wxALIGN_CENTRE_HORIZONTAL);
    auto* button = new wxButton(panel, wxID_ANY, "Quit");
    button->Bind(wxEVT_BUTTON, [frame](wxCommandEvent&) { frame->Close(); });
    sizer->AddStretchSpacer();
    sizer->Add(label, 0, wxEXPAND);
    sizer->Add(button, 0, wxALIGN_CENTER_HORIZONTAL | wxTOP, 8);
    sizer->AddStretchSpacer();
    panel->SetSizer(sizer);

    bool painted = false;
#ifdef __WXGTK__
    wxWindow* painter = panel;                    // a GtkLabel gets no wxEVT_PAINT (see the top)
#else
    wxWindow* painter = label;
#endif
    painter->Bind(wxEVT_PAINT, [&painted](wxPaintEvent& e) { painted = true; e.Skip(); });
    frame->Show();
    while (!painted) loop.Dispatch();
    while (loop.DispatchTimeout(0) > 0) { }       // what is ready now (child windows' paints)

    std::printf("window=%s\n", frame->GetTitle().utf8_string().c_str());
    std::printf("label=%s\n", label->GetLabel().utf8_string().c_str());
    std::printf("button=%s\n", button->GetLabel().utf8_string().c_str());
    std::fflush(stdout);

    if (const long ms = hold_ms(); ms > 0) {
        const wxStopWatch clock;
        while (clock.Time() < ms) loop.DispatchTimeout(50);
    }
    frame->Destroy();
    return 0;
}

// wxApp's own main loop runs (on macOS it also finishes launching the Cocoa application); the task
// runs once from it, driving its own nested wxGUIEventLoop, and its result ends the main loop.
class App : public wxApp {
public:
    bool OnInit() override                    // the task's arguments are not wx options
    {
        CallAfter([this] { GetMainLoop()->Exit(run()); });
        return true;
    }
};

}  // namespace

wxIMPLEMENT_APP_NO_MAIN(App);

int main(int argc, char** argv)
{
    (void)argc;
    int wx_argc = 1;
    return wxEntry(wx_argc, argv);
}
