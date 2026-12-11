// Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
// paint, read the texts back from the widgets, and exit.
//
// Toolkit: MFC (Microsoft Foundation Classes), Microsoft's C++ class library over Win32. GUI
// tier 2: the platform SDK's own class library (it ships with Visual Studio's C++ tools as the
// optional "C++ MFC" component, not with the C++ standard library). Windows only.
//
//   - A CWinApp subclass is the program: MFC's own wWinMain (linked from the MFC library) calls
//     InitInstance, then Run() pumps messages until WM_QUIT. The work happens in InitInstance.
//   - Code only, no .rc resource file: a CFrameWnd subclass with a CStatic label and a CButton,
//     created in OnCreate. The frame's window class is registered with AfxRegisterWndClass
//     (button-face background, as in the Win32 version), and CFrameWnd's default sunken client
//     edge is removed in PreCreateWindow so the client area is exactly 480x320.
//   - "Painted" = ShowWindow + UpdateWindow (synchronous WM_PAINT of the frame), then the queued
//     child paints are pumped with the MFC idiom PeekMessage(PM_NOREMOVE) + AfxPumpMessage.
//   - Texts are read back with CWnd::GetWindowText and converted to UTF-8 with CW2A(..., CP_UTF8).
//   - Closing: DestroyWindow on the main frame makes MFC post WM_QUIT (CWnd::OnNcDestroy) and
//     delete the frame (CFrameWnd::PostNcDestroy); Run() then returns ExitInstance()'s code, 0.
//
// Build (see lang.json): MFC is linked statically (no _AFXDLL, static CRT /MT, uafxcw.lib picked
// by MFC's #pragma comment(lib)), so the .exe is self-contained and needs no mfc140u.dll from the
// VC++ redistributable; the artifact size is what ships. The program is a console-subsystem .exe
// (stdout must work) whose entry point is the CRT's wWinMainCRTStartup, which calls MFC's wWinMain:
//   cl /O2 ... ui-window.cpp /link /SUBSYSTEM:CONSOLE /ENTRY:wWinMainCRTStartup
//
// BENCH_HOLD_MS (screenshots only): when set, InitInstance leaves the window up after printing and
// lets Run()'s message loop go on; a CWnd::SetTimer timer closes it after that many milliseconds.
#define UNICODE                                     // MFC's Unicode build (uafxcw.lib)
#define _UNICODE
#define _WIN32_WINNT 0x0A00                         // Windows 10 API level (MFC wizard: targetver.h)
#define VC_EXTRALEAN                                // leave out rarely used Windows headers
#include <afxwin.h>                                 // MFC core and standard components

#include <cstdlib>
#include <iostream>

namespace {

constexpr UINT_PTR kHoldTimer = 1;                  // BENCH_HOLD_MS, screenshots only

constexpr UINT kQuitId = 1001;

// The window text of a CWnd, as UTF-8.
CStringA utf8_text(const CWnd& wnd)
{
    CString text;
    wnd.GetWindowText(text);
    return CStringA(CW2A(text, CP_UTF8));
}

class MainFrame : public CFrameWnd {
public:
    CStatic label;
    CButton button;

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
        if (!label.Create(L"Hello, World!", WS_CHILD | WS_VISIBLE | SS_CENTER, CRect(140, 110, 340, 134), this) ||
            !button.Create(L"Quit", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON, CRect(190, 160, 290, 190), this, kQuitId))
            return -1;
        CFont* font = CFont::FromHandle(static_cast<HFONT>(::GetStockObject(DEFAULT_GUI_FONT)));
        label.SetFont(font, FALSE);
        button.SetFont(font, FALSE);
        return 0;
    }

    afx_msg void OnQuit() { DestroyWindow(); }

    // BENCH_HOLD_MS (screenshots only): the hold timer has fired; close as usual.
    afx_msg void OnTimer(UINT_PTR id)
    {
        if (id != kHoldTimer) return CFrameWnd::OnTimer(id);
        KillTimer(id);
        DestroyWindow();
    }

    DECLARE_MESSAGE_MAP()
};

BEGIN_MESSAGE_MAP(MainFrame, CFrameWnd)
    ON_WM_CREATE()
    ON_WM_TIMER()
    ON_BN_CLICKED(kQuitId, &MainFrame::OnQuit)
END_MESSAGE_MAP()

class BenchApp : public CWinApp {
public:
    BOOL InitInstance() override
    {
        CWinApp::InitInstance();

        const CString wnd_class = AfxRegisterWndClass(0, ::LoadCursor(nullptr, IDC_ARROW),
                                                      reinterpret_cast<HBRUSH>(COLOR_BTNFACE + 1));
        CRect rect(0, 0, 480, 320);                 // inner size -> outer size
        ::AdjustWindowRectEx(&rect, WS_OVERLAPPEDWINDOW, FALSE, 0);
        rect.MoveToXY(0, 0);

        auto* frame = new MainFrame;                // deletes itself in PostNcDestroy
        if (!frame->Create(wnd_class, L"Bench", WS_OVERLAPPEDWINDOW, rect)) {
            std::cerr << "CFrameWnd::Create failed\n";
            status_ = 1;
            return FALSE;                           // MFC exits through ExitInstance
        }
        m_pMainWnd = frame;
        frame->CenterWindow();

        frame->ShowWindow(SW_SHOWNORMAL);
        frame->UpdateWindow();                      // WM_PAINT of the frame, synchronously
        MSG msg;
        while (::PeekMessage(&msg, nullptr, 0, 0, PM_NOREMOVE))   // WM_PAINT of the label and the button
            if (!AfxPumpMessage()) break;

        std::cout << "window=" << utf8_text(*frame).GetString() << "\nlabel=" << utf8_text(frame->label).GetString()
                  << "\nbutton=" << utf8_text(frame->button).GetString() << std::endl;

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
