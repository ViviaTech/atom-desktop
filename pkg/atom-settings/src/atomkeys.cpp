#include "atomkeys.h"

#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeyEvent>
#include <QProcess>

namespace {
constexpr int kMods = int(Qt::ShiftModifier) | int(Qt::ControlModifier) | int(Qt::AltModifier) | int(Qt::MetaModifier);

bool isModifier(int key)
{
    return key == Qt::Key_Shift || key == Qt::Key_Control || key == Qt::Key_Alt || key == Qt::Key_AltGr || key == Qt::Key_Meta
        || key == Qt::Key_Super_L || key == Qt::Key_Super_R;
}

// Keys that no app loses when they're taken without a modifier
bool worksAlone(int key)
{
    return (key >= Qt::Key_F1 && key <= Qt::Key_F35) || key == Qt::Key_Print || key == Qt::Key_Pause
        || (key >= Qt::Key_Back && key < Qt::Key_AltGr);      // (the media keys; the dead accents come after them)
}
}

AtomKeys::AtomKeys(const QString &repoRoot, QObject *parent)
    : QObject(parent)
    , m_repoRoot(repoRoot)
    , m_recorder(nullptr)
{
    m_recorder.setMultiKeyShortcutsAllowed(false);
    connect(&m_recorder, &KKeySequenceRecorder::gotKeySequence, this, [this](const QKeySequence &keys) {
        const QString id = m_catching;
        if (id.isEmpty() || keys.isEmpty()) {
            return;
        }
        const int code = keys[0].toCombined();
        stop();
        give(id, code, false);
    });
}

void AtomKeys::ask(const QStringList &args, std::function<void(const QJsonObject &)> then)
{
    auto *p = new QProcess(this);
    connect(p, &QProcess::errorOccurred, this, [this, p](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            p->deleteLater();
            m_error = QStringLiteral("Atom's own tools didn't start.");
            Q_EMIT rowsChanged();
        }
    });
    connect(p, &QProcess::finished, this, [p, then](int, QProcess::ExitStatus) {
        const QJsonDocument doc = QJsonDocument::fromJson(p->readAllStandardOutput());
        p->deleteLater();
        // (the list comes as an array: under "rows")
        then(doc.isArray() ? QJsonObject{{QStringLiteral("rows"), doc.array()}} : doc.object());
    });
    p->start(QStringLiteral("python3"),
             QStringList{QDir(m_repoRoot).filePath(QStringLiteral("rice.py")), QStringLiteral("keys"), QStringLiteral("--json")} + args);
    p->closeWriteChannel();
}

void AtomKeys::refresh()
{
    const int mine = ++m_asked;
    ask({}, [this, mine](const QJsonObject &got) {
        if (mine != m_asked) {
            return;
        }
        m_loaded = true;
        const bool ok = got.contains(QStringLiteral("rows"));
        m_error = ok ? QString() : QStringLiteral("KDE's shortcut service doesn't answer.");
        if (ok) {
            m_rows = got.value(QStringLiteral("rows")).toArray().toVariantList();
        }
        Q_EMIT rowsChanged();
    });
}

void AtomKeys::listen(const QString &id, QWindow *window)
{
    stop();
    if (!window || id.isEmpty()) {
        return;
    }
    m_window = window;
    m_recorder.setWindow(window);
    window->installEventFilter(this);       // (after the recorder's: this one sees a key first)
    // Meta alone is a key only for the launcher: anywhere else, letting it go to think again would count
    m_recorder.setPatterns(id == QLatin1String("launcher")
                               ? KKeySequenceRecorder::Patterns(KKeySequenceRecorder::Modifier | KKeySequenceRecorder::Key | KKeySequenceRecorder::ModifierAndKey)
                               : KKeySequenceRecorder::Patterns(KKeySequenceRecorder::Key | KKeySequenceRecorder::ModifierAndKey));
    m_catching = id;
    hold({});
    m_recorder.startRecording();
    Q_EMIT catchingChanged();
}

void AtomKeys::stop()
{
    if (m_catching.isEmpty()) {
        return;
    }
    m_catching.clear();
    if (m_window) {
        m_window->removeEventFilter(this);
    }
    m_recorder.cancelRecording();
    hold({});
    Q_EMIT catchingChanged();
}

void AtomKeys::hold(const QStringList &held)
{
    if (held != m_held) {
        m_held = held;
        Q_EMIT heldChanged();
    }
}

bool AtomKeys::eventFilter(QObject *watched, QEvent *event)
{
    if (m_catching.isEmpty() || watched != m_window) {
        return QObject::eventFilter(watched, event);
    }
    if (event->type() == QEvent::FocusOut) {
        stop();
        return false;
    }
    if (event->type() != QEvent::KeyPress && event->type() != QEvent::KeyRelease) {
        return false;
    }
    auto *key = static_cast<QKeyEvent *>(event);
    const bool down = event->type() == QEvent::KeyPress;
    int mods = int(key->modifiers()) & kMods;
    if (isModifier(key->key())) {
        // (the event says what was held before it)
        const int own = key->key() == Qt::Key_Shift ? int(Qt::ShiftModifier) : key->key() == Qt::Key_Control ? int(Qt::ControlModifier)
            : key->key() == Qt::Key_Alt ? int(Qt::AltModifier) : key->key() == Qt::Key_AltGr ? 0 : int(Qt::MetaModifier);
        mods = down ? mods | own : mods & ~own;
        QStringList held;
        for (const auto &[m, k] : {std::pair{Qt::MetaModifier, Qt::Key_Meta}, {Qt::ControlModifier, Qt::Key_Control},
                                   {Qt::AltModifier, Qt::Key_Alt}, {Qt::ShiftModifier, Qt::Key_Shift}}) {
            if (mods & int(m)) {
                held += words(int(k));
            }
        }
        hold(held);
        return false;
    }
    if (!down) {
        return false;
    }
    if (key->isAutoRepeat()) {              // (the Enter that started it, still held)
        return true;
    }
    if (!(mods & ~int(Qt::ShiftModifier))) {
        const QString id = m_catching;
        if (key->key() == Qt::Key_Escape && !mods) {
            stop();
            return true;
        }
        if ((key->key() == Qt::Key_Backspace || key->key() == Qt::Key_Delete) && !mods) {
            stop();
            give(id, 0, false);
            return true;
        }
        if (!worksAlone(key->key())) {
            Q_EMIT refused(id, QStringLiteral("Hold Meta, Ctrl or Alt with it."));
            return true;
        }
    }
    return false;
}

void AtomKeys::give(const QString &id, int code, bool take)
{
    QStringList args = code ? QStringList{QStringLiteral("set"), id, QString::number(code)} : QStringList{QStringLiteral("clear"), id};
    if (take) {
        args += QStringLiteral("--take");
    }
    ask(args, [this, id, code](const QJsonObject &got) {
        if (got.value(QStringLiteral("ok")).toBool()) {
            Q_EMIT given(id, code);
            refresh();
            return;
        }
        QStringList holders;
        const QJsonArray held = got.value(QStringLiteral("holders")).toArray();
        for (const QJsonValue &h : held) {
            holders += h.toString();
        }
        if (!holders.isEmpty()) {
            Q_EMIT inUse(id, code, holders);
        } else {
            Q_EMIT refused(id, got.value(QStringLiteral("why")).toString(QStringLiteral("KDE didn't take this key.")));
        }
    });
}

void AtomKeys::reset(const QString &id)
{
    ask({QStringLiteral("reset"), id.isEmpty() ? QStringLiteral("--all") : id}, [this](const QJsonObject &got) {
        Q_EMIT keptBack(got.value(QStringLiteral("kept")).toArray().toVariantList());
        refresh();
    });
}

void AtomKeys::run(const QString &id)
{
    ask({QStringLiteral("run"), id}, [](const QJsonObject &) {});
}

QStringList AtomKeys::words(int code) const
{
    QStringList out;
    for (const auto &[m, k] : {std::pair{Qt::MetaModifier, Qt::Key_Meta}, {Qt::ControlModifier, Qt::Key_Control},
                               {Qt::AltModifier, Qt::Key_Alt}, {Qt::ShiftModifier, Qt::Key_Shift}}) {
        if (code & int(m)) {
            out += words(int(k));
        }
    }
    const int key = code & ~int(Qt::KeyboardModifierMask);
    switch (key) {
    case 0:
        break;
    case Qt::Key_Meta:
        out += QStringLiteral("Meta");
        break;
    case Qt::Key_Control:
        out += QStringLiteral("Ctrl");
        break;
    case Qt::Key_Alt:
        out += QStringLiteral("Alt");
        break;
    case Qt::Key_Shift:
        out += QStringLiteral("Shift");
        break;
    default:
        out += QKeySequence(key).toString(QKeySequence::NativeText);
    }
    return out;
}
