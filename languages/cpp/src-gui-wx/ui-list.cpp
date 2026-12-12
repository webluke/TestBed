// Task: ui-list - a window titled "Bench List" with the toolkit's standard list control holding
// all N lines of the input file; select item N/2, scroll it into view, wait for the first paint,
// read the count, the first, last and selected texts back from the control.
//
// Third-party variant: wxWidgets 3.3.4 (wxWindows Library Licence). wxWidgets' list control for
// long lists is a virtual wxListCtrl (wxLC_REPORT | wxLC_VIRTUAL, one column, no header): the
// control is given the item count and asks OnGetItemText for the rows it shows, which is the
// documented way to hold many items (a native list view in owner-data mode on Windows, the
// generic wxWidgets list on macOS). Item N/2 is selected and focused, then EnsureVisible scrolls
// it into view. The file is read whole and split on '\n' (a trailing '\r' is dropped).
// Painted = the first wxEVT_PAINT of the window that draws the rows
// (GetMainWindowOfCompositeControl: the control itself on Windows, its inner list window where
// the list is generic); the events ready after it are handled too. The answers are read back
// through the control: GetItemCount, GetItemText and the selected item (GetNextItem).
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with the event loop running.
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

#include <wx/evtloop.h>
#include <wx/listctrl.h>
#include <wx/stopwatch.h>
#include <wx/wx.h>

namespace {

const char* g_path = nullptr;

long hold_ms()
{
    const char* s = std::getenv("BENCH_HOLD_MS");
    return s && *s ? std::strtol(s, nullptr, 10) : 0;
}

// A virtual list over the lines.
class LineList : public wxListCtrl {
public:
    LineList(wxWindow* parent, std::vector<wxString> lines)
        : wxListCtrl(parent, wxID_ANY, wxDefaultPosition, wxDefaultSize,
                     wxLC_REPORT | wxLC_VIRTUAL | wxLC_NO_HEADER | wxLC_SINGLE_SEL),
          lines_(std::move(lines))
    {
        AppendColumn("", wxLIST_FORMAT_LEFT, 440);
        SetItemCount(long(lines_.size()));
    }

protected:
    wxString OnGetItemText(long item, long) const override { return lines_[std::size_t(item)]; }

private:
    std::vector<wxString> lines_;
};

int run()
{
    std::ifstream in(g_path, std::ios::binary);
    if (!in) {
        std::fprintf(stderr, "cannot open %s\n", g_path);
        return 1;
    }
    const std::string data{std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
    std::vector<wxString> lines;
    for (std::size_t start = 0; start < data.size();) {
        std::size_t nl = data.find('\n', start);
        if (nl == std::string::npos) nl = data.size();
        std::size_t end = nl;
        if (end > start && data[end - 1] == '\r') --end;
        lines.push_back(wxString::FromUTF8(data.data() + start, end - start));
        start = nl + 1;
    }
    const long mid = long(lines.size() / 2);

    wxGUIEventLoop loop;
    wxEventLoopActivator activate(&loop);

    auto* frame = new wxFrame(nullptr, wxID_ANY, "Bench List", wxDefaultPosition, wxSize(480, 640));
    auto* panel = new wxPanel(frame);
    auto* sizer = new wxBoxSizer(wxVERTICAL);
    auto* list = new LineList(panel, std::move(lines));
    sizer->Add(list, 1, wxEXPAND);
    panel->SetSizer(sizer);

    list->SetItemState(mid, wxLIST_STATE_SELECTED | wxLIST_STATE_FOCUSED, wxLIST_STATE_SELECTED | wxLIST_STATE_FOCUSED);
    list->EnsureVisible(mid);

    bool painted = false;
    list->GetMainWindowOfCompositeControl()->Bind(wxEVT_PAINT, [&painted](wxPaintEvent& e) { painted = true; e.Skip(); });
    frame->Show();
    while (!painted) loop.Dispatch();
    while (loop.DispatchTimeout(0) > 0) { }       // what is ready now (child windows' paints)

    const long count = list->GetItemCount();
    const long selected = list->GetNextItem(-1, wxLIST_NEXT_ALL, wxLIST_STATE_SELECTED);
    auto text = [&](long i) { return i >= 0 && i < count ? list->GetItemText(i).utf8_string() : std::string(); };
    std::printf("items=%ld\n", count);
    std::printf("first=%s\n", text(0).c_str());
    std::printf("last=%s\n", text(count - 1).c_str());
    std::printf("selected=%s\n", text(selected).c_str());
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
    if (argc < 2) {
        std::fprintf(stderr, "usage: ui-list list.txt\n");
        return 2;
    }
    g_path = argv[1];
    int wx_argc = 1;
    return wxEntry(wx_argc, argv);
}
