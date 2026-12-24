#include "krunner.h"

#include <QJSEngine>

KRunner::KRunner(QObject *parent)
    : QObject(parent)
    , m_place(QStringLiteral("org.kde.krunner"), this, [this] { Q_EMIT ownerChanged(); })
{
}

KRunner *KRunner::create(QQmlEngine *, QJSEngine *)
{
    static KRunner *k = new KRunner;    // one per process, like Bus
    QJSEngine::setObjectOwnership(k, QJSEngine::CppOwnership);
    return k;
}

void KRunner::setActive(bool on)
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
        QDBusConnection bus = QDBusConnection::sessionBus();
        bus.registerObject(QStringLiteral("/App"), new KRunnerApp(this), QDBusConnection::ExportScriptableSlots);
        bus.registerObject(QStringLiteral("/org/kde/krunner"), new KRunnerActivation(this), QDBusConnection::ExportScriptableSlots);
        m_exported = true;
    }
    m_place.hold();
}

void KRunner::request(const QString &action, const QString &query)
{
    if (m_active) {
        Q_EMIT requested(action, query);
    }
}
