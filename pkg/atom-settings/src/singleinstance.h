#pragma once

#include <QObject>
#include <QPointer>
#include <QStringList>

#include <QWindow>

// One Atom Settings at a time, like KDE's System Settings. The first launch owns org.viviatech.AtomSettings;
// a later one (bin/settings-route sends every "Configure…" and Control Center button here) hands it its
// arguments and Wayland activation token over D-Bus and quits. The first one then opens that page (through
// the QML's Apply guard) and raises its window: with the token when the launcher gave one, else through a
// one-shot KWin script (a launch from a shell, like the Control Center's, carries no token, and KWin's focus
// stealing prevention would only flash the window).
class SingleInstance : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.viviatech.AtomSettings")

public:
    explicit SingleInstance(QObject *parent = nullptr);

    // true = this process owns the name (go on starting); false = another one does.
    bool claim();
    // Hands argv (without the program) + the activation token to the owner. true = it took them.
    bool forward(const QStringList &args) const;

    void setWindow(QWindow *window) { m_window = window; }
    // Brings the window forward: the token if there is one, else KWin.
    void raise(const QString &token);

public Q_SLOTS:
    Q_SCRIPTABLE void Open(const QStringList &args, const QString &token);

Q_SIGNALS:
    void openRequested(const QStringList &args);

private:
    void raiseThroughKWin();

    QPointer<QWindow> m_window;
};
