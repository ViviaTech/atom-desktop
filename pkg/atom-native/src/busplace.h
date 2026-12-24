#pragma once
// A KDE program's place on the session bus, taken by Atom: whoever calls that name reaches us instead. Only plasmashell takes
// one (a test or another process never does), and when the program itself holds the name, it's taken the moment it lets go.
// Let go of, or with plasmashell gone, D-Bus starts KDE's own program again: nothing is ever left without an answer.
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusServiceWatcher>
#include <functional>

class BusPlace
{
public:
    // changed: called when it turns ours, or no longer is
    BusPlace(const QString &service, QObject *parent, std::function<void()> changed)
        : m_service(service), m_parent(parent), m_changed(std::move(changed)) {}

    static bool allowed() { return QCoreApplication::applicationName() == QLatin1String("plasmashell"); }
    bool owner() const { return m_owner; }

    void hold()
    {
        m_held = true;
        if (!m_watcher) {
            m_watcher = new QDBusServiceWatcher(m_service, QDBusConnection::sessionBus(), QDBusServiceWatcher::WatchForUnregistration, m_parent);
            QObject::connect(m_watcher, &QDBusServiceWatcher::serviceUnregistered, m_parent, [this] {
                if (m_held && !m_owner) {
                    claim();
                }
            });
        }
        claim();
    }
    void release()
    {
        m_held = false;
        if (m_owner) {
            QDBusConnection::sessionBus().unregisterService(m_service);
            m_owner = false;
            m_changed();
        }
    }

private:
    void claim()
    {
        const bool ok = QDBusConnection::sessionBus().registerService(m_service);
        if (ok != m_owner) {
            m_owner = ok;
            m_changed();
        }
    }
    QString m_service;
    QObject *m_parent;
    std::function<void()> m_changed;
    QDBusServiceWatcher *m_watcher = nullptr;
    bool m_held = false;
    bool m_owner = false;
};
