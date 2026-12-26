#include "kwinscript.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QTimer>

namespace
{
QDBusMessage scripting(const char *method, const QVariantList &args)
{
    auto m = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Scripting"),
                                            QStringLiteral("org.kde.kwin.Scripting"), QLatin1String(method));
    m.setArguments(args);
    return m;
}
}

KWinScript::KWinScript(QObject *parent)
    : QObject(parent)
{
}

KWinScript::~KWinScript()
{
    unload();
}

void KWinScript::setRunning(bool on)
{
    if (m_running == on) {
        return;
    }
    m_running = on;
    // (what it's made of may be set after this, in the same turn)
    QTimer::singleShot(0, this, [this] {
        if (m_running) {
            load();
        } else {
            unload();
        }
    });
    Q_EMIT runningChanged();
}

void KWinScript::load()
{
    if (m_loaded || m_name.isEmpty() || !m_source.isLocalFile()) {
        return;
    }
    m_loaded = true;
    auto bus = QDBusConnection::sessionBus();
    bus.send(scripting("unloadScript", {m_name}));
    auto *asked = new QDBusPendingCallWatcher(bus.asyncCall(scripting("loadScript", {m_source.toLocalFile(), m_name})), this);
    connect(asked, &QDBusPendingCallWatcher::finished, this, [this, asked] {
        asked->deleteLater();
        const QDBusPendingReply<int> id = *asked;
        if (id.isError() || id.value() < 0) {
            qWarning("Atom: KWin didn't take the script %s: %s", qPrintable(m_name), qPrintable(id.error().message()));
            m_loaded = false;
            return;
        }
        QDBusConnection::sessionBus().send(QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Scripting/Script%1").arg(id.value()),
                                                                          QStringLiteral("org.kde.kwin.Script"), QStringLiteral("run")));
    });
}

void KWinScript::unload()
{
    if (m_loaded) {
        m_loaded = false;
        QDBusConnection::sessionBus().send(scripting("unloadScript", {m_name}));
    }
}
