#pragma once
// KDE's log-out screen's place on the bus: Ctrl+Alt+Del, the PC's power button (PowerDevil) and any program that asks KDE to
// confirm a log out, a restart or a shut down open Atom's power page instead of ksmserver-logout-greeter.
//
//   LogoutPrompt.active = true       (Shell.host(); only in plasmashell)
//   Connections { target: LogoutPrompt; function onRequested(what) {...} }    what: "" | "logout" | "reboot" | "shutdown"
//
// With plasmashell gone the name is free, and KDE's own screen comes up as ever.
#include "busplace.h"
#include <QObject>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

class LogoutPrompt : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(bool owner READ owner NOTIFY ownerChanged)       // it holds org.kde.LogoutPrompt now

public:
    static LogoutPrompt *create(QQmlEngine *, QJSEngine *);
    bool active() const { return m_active; }
    void setActive(bool on);
    bool owner() const { return m_place.owner(); }
    void request(const QString &what)
    {
        if (m_active) {
            Q_EMIT requested(what);
        }
    }

Q_SIGNALS:
    void activeChanged();
    void ownerChanged();
    void requested(const QString &what);

private:
    explicit LogoutPrompt(QObject *parent = nullptr);
    bool m_active = false;
    bool m_exported = false;
    BusPlace m_place;
};

// /LogoutPrompt, org.kde.LogoutPrompt (plasma-workspace's own interface)
class LogoutPromptCalls : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.LogoutPrompt")
public:
    explicit LogoutPromptCalls(LogoutPrompt *p) : QObject(p), m_p(p) {}
public Q_SLOTS:
    Q_SCRIPTABLE void promptAll() { m_p->request(QString()); }
    Q_SCRIPTABLE void promptLogout() { m_p->request(QStringLiteral("logout")); }
    Q_SCRIPTABLE void promptReboot() { m_p->request(QStringLiteral("reboot")); }
    Q_SCRIPTABLE void promptShutDown() { m_p->request(QStringLiteral("shutdown")); }
private:
    LogoutPrompt *m_p;
};
