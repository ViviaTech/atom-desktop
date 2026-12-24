#include "logoutprompt.h"

#include <QJSEngine>

LogoutPrompt::LogoutPrompt(QObject *parent)
    : QObject(parent)
    , m_place(QStringLiteral("org.kde.LogoutPrompt"), this, [this] { Q_EMIT ownerChanged(); })
{
}

LogoutPrompt *LogoutPrompt::create(QQmlEngine *, QJSEngine *)
{
    static LogoutPrompt *p = new LogoutPrompt;      // one per process, like Bus
    QJSEngine::setObjectOwnership(p, QJSEngine::CppOwnership);
    return p;
}

void LogoutPrompt::setActive(bool on)
{
    if (on == m_active || (on && !BusPlace::allowed())) {
        return;
    }
    m_active = on;
    Q_EMIT activeChanged();
    if (!on) {
        m_place.release();
        return;
    }
    if (!m_exported) {
        QDBusConnection::sessionBus().registerObject(QStringLiteral("/LogoutPrompt"), new LogoutPromptCalls(this), QDBusConnection::ExportScriptableSlots);
        m_exported = true;
    }
    m_place.hold();
}
