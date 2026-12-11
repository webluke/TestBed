// Task: ui-list - a window titled "Bench List" with the toolkit's standard list control holding
// all N lines of the input file; select item N/2, scroll it into view, wait for the first paint,
// read the count, the first, last and selected texts back from the control.
//
// Third-party variant: Qt 6.12.1 Widgets (LGPL-3.0). Qt's list control for long lists is a
// QListView over a model: here a QStringListModel filled in one call (setStringList), shown with
// uniformItemSizes on (the documented hint for long lists: Qt then lays out one row height instead
// of measuring every item). Only the visible rows are painted. The current index and selection are
// set to row N/2 and scrollTo(..., PositionAtCenter) brings it into view. The file is read with
// QFile and split on '\n' (a trailing '\r' is dropped). Painted = the first QEvent::Paint of the
// window, seen by an event filter. The answers are read back from the view's model and its
// selection model.
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with Qt's event loop running.
#include <cstdio>
#include <cstdlib>

#include <QApplication>
#include <QEvent>
#include <QFile>
#include <QItemSelectionModel>
#include <QListView>
#include <QStringListModel>
#include <QTimer>
#include <QVBoxLayout>
#include <QWidget>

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
    if (argc < 2) {
        std::fprintf(stderr, "usage: ui-list list.txt\n");
        return 2;
    }
    int qt_argc = 1;
    QApplication app(qt_argc, argv);

    QFile file(QString::fromLocal8Bit(argv[1]));
    if (!file.open(QIODevice::ReadOnly)) {
        std::fprintf(stderr, "cannot open %s\n", argv[1]);
        return 1;
    }
    const QByteArray data = file.readAll();
    QStringList lines;
    for (qsizetype start = 0; start < data.size();) {
        qsizetype nl = data.indexOf('\n', start);
        if (nl < 0) nl = data.size();
        qsizetype end = nl;
        if (end > start && data[end - 1] == '\r') --end;
        lines.append(QString::fromUtf8(data.constData() + start, end - start));
        start = nl + 1;
    }

    QWidget win;
    win.setWindowTitle("Bench List");
    win.resize(480, 640);
    auto* layout = new QVBoxLayout(&win);
    auto* model = new QStringListModel(&win);
    model->setStringList(lines);
    auto* view = new QListView;
    view->setUniformItemSizes(true);
    view->setSelectionMode(QAbstractItemView::SingleSelection);
    view->setEditTriggers(QAbstractItemView::NoEditTriggers);
    view->setModel(model);
    layout->addWidget(view);

    const QModelIndex mid = model->index(int(lines.size() / 2));
    view->selectionModel()->setCurrentIndex(mid, QItemSelectionModel::ClearAndSelect);
    view->scrollTo(mid, QAbstractItemView::PositionAtCenter);

    PaintWatch watch;
    win.installEventFilter(&watch);
    win.show();
    while (!watch.painted) app.processEvents(QEventLoop::WaitForMoreEvents);

    const QAbstractItemModel* m = view->model();
    const int count = m->rowCount();
    const QModelIndexList selected = view->selectionModel()->selectedIndexes();
    auto text = [&](const QModelIndex& i) { return i.isValid() ? m->data(i).toString().toUtf8() : QByteArray(); };
    std::printf("items=%d\n", count);
    std::printf("first=%s\n", text(m->index(0, 0)).constData());
    std::printf("last=%s\n", text(m->index(count - 1, 0)).constData());
    std::printf("selected=%s\n", selected.isEmpty() ? "" : text(selected.first()).constData());
    std::fflush(stdout);

    const char* hold = std::getenv("BENCH_HOLD_MS");
    if (const long ms = hold && *hold ? std::strtol(hold, nullptr, 10) : 0; ms > 0) {
        QTimer::singleShot(int(ms), &app, &QCoreApplication::quit);
        app.exec();
    }
    win.close();
    return 0;
}
