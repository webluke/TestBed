// Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
// paint, read the texts back from the widgets, and exit.
//
// Third-party variant: Qt 6.12.1 Widgets (LGPL-3.0), the same code on Windows, macOS and Linux. A
// QWidget window with a QVBoxLayout holding a QLabel and a QPushButton. No moc is needed (no
// Q_OBJECT class: signals are connected to lambdas / member functions of Qt's own classes).
// "Painted" is the toolkit's own event: the first QEvent::Paint delivered to the window, seen by an
// event filter. Qt paints and flushes the backing store in the same call that handles the expose,
// so once processEvents() returns after that event the frame is on screen. The texts come back
// from windowTitle(), QLabel::text() and QPushButton::text().
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with Qt's event loop running (QApplication::exec until a single-shot timer).
#include <cstdio>
#include <cstdlib>

#include <QApplication>
#include <QEvent>
#include <QLabel>
#include <QPushButton>
#include <QTimer>
#include <QVBoxLayout>
#include <QWidget>

// Sets `painted` when the watched widget gets its first paint event.
class PaintWatch : public QObject {
public:
    bool painted = false;

protected:
    bool eventFilter(QObject* watched, QEvent* event) override
    {
        if (event->type() == QEvent::Paint) painted = true;
        return QObject::eventFilter(watched, event);
    }
};

int main(int argc, char** argv)
{
    int qt_argc = 1;                                   // the task's arguments are not Qt options
    QApplication app(qt_argc, argv);
    (void)argc;

    QWidget win;
    win.setWindowTitle("Bench");
    win.resize(480, 320);
    auto* layout = new QVBoxLayout(&win);
    auto* label = new QLabel("Hello, World!");
    label->setAlignment(Qt::AlignCenter);
    auto* button = new QPushButton("Quit");
    QObject::connect(button, &QPushButton::clicked, &win, &QWidget::close);
    layout->addStretch();
    layout->addWidget(label);
    layout->addWidget(button, 0, Qt::AlignHCenter);
    layout->addStretch();

    PaintWatch watch;
    win.installEventFilter(&watch);
    win.show();
    while (!watch.painted) app.processEvents(QEventLoop::WaitForMoreEvents);

    std::printf("window=%s\n", win.windowTitle().toUtf8().constData());
    std::printf("label=%s\n", label->text().toUtf8().constData());
    std::printf("button=%s\n", button->text().toUtf8().constData());
    std::fflush(stdout);

    const char* hold = std::getenv("BENCH_HOLD_MS");
    if (const long ms = hold && *hold ? std::strtol(hold, nullptr, 10) : 0; ms > 0) {
        QTimer::singleShot(int(ms), &app, &QCoreApplication::quit);
        app.exec();
    }
    win.close();
    return 0;
}
