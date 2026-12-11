// Task: ui-list - fill the platform's standard list control with every line of a file, select and
// scroll to the middle item, wait for the paint, read the control back, and exit.
//
// Toolkit: MFC (Microsoft Foundation Classes), GUI tier 2: the platform SDK's C++ class library
// over Win32 (see ui-window.cpp for the application structure and how it is built: static MFC,
// console subsystem, MFC's own wWinMain). Windows only.
//
//   - The file is read with CFile, converted from UTF-8 to UTF-16 once, and split into CStrings.
//   - The list control is MFC's CListBox, a thin wrapper of the Win32 LISTBOX, filled the same way
//     as the Win32 version: redraw off (CWnd::SetRedraw(FALSE)), storage reserved
//     (CListBox::InitStorage), then CListBox::AddString for every line, the control's standard
//     bulk path. SetCurSel selects the middle item and scrolls it into view.
//   - Everything is read back from the control: GetCount, GetText, GetCurSel.
//   - As with every Win32 LISTBOX, insertion gets much slower when other programs on the desktop
//     listen to window events (see tasks/ui-list/README.md).
//
// BENCH_HOLD_MS (screenshots only): when set, InitInstance leaves the window up after printing and
// lets Run()'s message loop go on; a CWnd::SetTimer timer closes it after that many milliseconds.
#define UNICODE                                     // MFC's Unicode build (uafxcw.lib)
#define _UNICODE
#define _WIN32_WINNT 0x0A00                         // Windows 10 API level (MFC wizard: targetver.h)
#define VC_EXTRALEAN
#include <afxwin.h>                                 // MFC core and standard components

#include <cstdlib>                                  // __argc, __wargv, getenv
#include <iostream>
#include <string_view>
#include <vector>

namespace {

constexpr UINT_PTR kHoldTimer = 1;                  // BENCH_HOLD_MS, screenshots only

constexpr UINT kListId = 1001;

// The whole file as UTF-16 (the file is UTF-8).
CString read_file(const wchar_t* path)
{
    CFile file;
    CFileException error;
    if (!file.Open(path, CFile::modeRead | CFile::shareDenyWrite | CFile::typeBinary, &error)) {
        std::wcerr << L"cannot open " << path << L'\n';
        std::exit(1);
    }
    const auto size = static_cast<UINT>(file.GetLength());
    std::vector<char> bytes(size);
    if (file.Read(bytes.data(), size) != size) {
        std::wcerr << L"cannot read " << path << L'\n';
        std::exit(1);
    }

    const int n = ::MultiByteToWideChar(CP_UTF8, 0, bytes.data(), static_cast<int>(size), nullptr, 0);
    CString text;
    ::MultiByteToWideChar(CP_UTF8, 0, bytes.data(), static_cast<int>(size), text.GetBuffer(n), n);
    text.ReleaseBuffer(n);
    return text;
}

// Splits text into lines like Python's splitlines() for \n and \r\n endings.
std::vector<CString> split_lines(std::wstring_view text)
{
    std::vector<CString> lines;
    while (!text.empty()) {
        const auto nl = text.find(L'\n');
        auto line = text.substr(0, nl);
        if (!line.empty() && line.back() == L'\r') line.remove_suffix(1);
        lines.emplace_back(line.data(), static_cast<int>(line.size()));
        text.remove_prefix(nl == text.npos ? text.size() : nl + 1);
    }
    return lines;
}

// The text of list item i, as UTF-8 ("" if there is no such item).
CStringA item_text(const CListBox& list, int i)
{
    if (i < 0 || i >= list.GetCount()) return {};
    CString text;
    list.GetText(i, text);
    return CStringA(CW2A(text, CP_UTF8));
}

class ListFrame : public CFrameWnd {
public:
    CListBox list;

protected:
    BOOL PreCreateWindow(CREATESTRUCT& cs) override
    {
        if (!CFrameWnd::PreCreateWindow(cs)) return FALSE;
        cs.dwExStyle &= ~WS_EX_CLIENTEDGE;          // CFrameWnd adds it for views; there is no view
        return TRUE;
    }

    afx_msg int OnCreate(LPCREATESTRUCT cs)
    {
        if (CFrameWnd::OnCreate(cs) == -1) return -1;
        // CListBox::Create has no extended-style form; CWnd::CreateEx with the LISTBOX class is
        // what it calls, plus the sunken edge of the Win32 version.
        if (!list.CreateEx(WS_EX_CLIENTEDGE, L"LISTBOX", nullptr,
                           WS_CHILD | WS_VISIBLE | WS_VSCROLL | LBS_NOINTEGRALHEIGHT | LBS_NOTIFY,
                           CRect(0, 0, 480, 640), this, kListId))
            return -1;
        list.SetFont(CFont::FromHandle(static_cast<HFONT>(::GetStockObject(DEFAULT_GUI_FONT))), FALSE);
        return 0;
    }

    // BENCH_HOLD_MS (screenshots only): the hold timer has fired; close as usual.
    afx_msg void OnTimer(UINT_PTR id)
    {
        if (id != kHoldTimer) return CFrameWnd::OnTimer(id);
        KillTimer(id);
        DestroyWindow();
    }

    DECLARE_MESSAGE_MAP()
};

BEGIN_MESSAGE_MAP(ListFrame, CFrameWnd)
    ON_WM_CREATE()
    ON_WM_TIMER()
END_MESSAGE_MAP()

class BenchApp : public CWinApp {
public:
    BOOL InitInstance() override
    {
        CWinApp::InitInstance();
        if (__argc < 2) {
            std::cerr << "usage: ui-list list.txt\n";
            status_ = 1;
            return FALSE;
        }
        const CString text = read_file(__wargv[1]);
        const std::vector<CString> lines = split_lines(std::wstring_view(text.GetString(), text.GetLength()));

        const CString wnd_class = AfxRegisterWndClass(0, ::LoadCursor(nullptr, IDC_ARROW),
                                                      reinterpret_cast<HBRUSH>(COLOR_BTNFACE + 1));
        CRect rect(0, 0, 480, 640);                 // inner size -> outer size
        ::AdjustWindowRectEx(&rect, WS_OVERLAPPEDWINDOW, FALSE, 0);
        rect.MoveToXY(0, 0);

        auto* frame = new ListFrame;                // deletes itself in PostNcDestroy
        if (!frame->Create(wnd_class, L"Bench List", WS_OVERLAPPEDWINDOW, rect)) {
            std::cerr << "CFrameWnd::Create failed\n";
            status_ = 1;
            return FALSE;
        }
        m_pMainWnd = frame;
        frame->CenterWindow();

        CListBox& list = frame->list;
        list.SetRedraw(FALSE);
        list.InitStorage(static_cast<int>(lines.size()), static_cast<UINT>(text.GetLength() * sizeof(wchar_t)));
        for (const CString& line : lines) {
            const int res = list.AddString(line);
            if (res == LB_ERR || res == LB_ERRSPACE) {
                std::cerr << "CListBox::AddString failed\n";
                status_ = 1;
                return FALSE;                       // MFC destroys m_pMainWnd and exits
            }
        }
        list.SetRedraw(TRUE);
        list.SetCurSel(static_cast<int>(lines.size() / 2));   // selects and scrolls into view

        frame->ShowWindow(SW_SHOWNORMAL);
        frame->UpdateWindow();
        list.UpdateWindow();                        // WM_PAINT of the list box, synchronously
        MSG msg;
        while (::PeekMessage(&msg, nullptr, 0, 0, PM_NOREMOVE))
            if (!AfxPumpMessage()) break;

        const int count = list.GetCount();
        std::cout << "items=" << count << "\nfirst=" << item_text(list, 0).GetString()
                  << "\nlast=" << item_text(list, count - 1).GetString()
                  << "\nselected=" << item_text(list, list.GetCurSel()).GetString() << std::endl;

        // BENCH_HOLD_MS (screenshots only): keep the window up that long with Run()'s message loop
        // running; the frame's timer then closes it as below.
        const char* hold = std::getenv("BENCH_HOLD_MS");
        if (const long ms = hold && *hold ? std::strtol(hold, nullptr, 10) : 0; ms > 0) {
            frame->SetTimer(kHoldTimer, static_cast<UINT>(ms), nullptr);
            return TRUE;
        }
        frame->DestroyWindow();                     // posts WM_QUIT: Run() returns at once
        return TRUE;
    }

    int ExitInstance() override
    {
        const int code = CWinApp::ExitInstance();
        return status_ != 0 ? status_ : code;
    }

private:
    int status_ = 0;
};

BenchApp the_app;                                   // MFC's one global application object

}  // namespace
