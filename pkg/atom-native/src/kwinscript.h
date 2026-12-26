#pragma once
// A script of ours that KWin runs for as long as we want it: what only KWin knows (its windows, their places) said as it changes.
// The script answers through the Bus (bus.h: callDBus("org.kde.plasmashell", "/Atom", "org.viviatech.Atom", "Post", topic, json)).
//
//   KWinScript { name: "atom-customize"; source: Qt.resolvedUrl("..."); running: win.visible }
//
// `name` is its one place in KWin: one left there by a plasmashell that crashed is replaced.
#include <QObject>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

class KWinScript : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString name MEMBER m_name)
    Q_PROPERTY(QUrl source MEMBER m_source)
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)

public:
    explicit KWinScript(QObject *parent = nullptr);
    ~KWinScript() override;

    bool running() const { return m_running; }
    void setRunning(bool on);

Q_SIGNALS:
    void runningChanged();

private:
    void load();
    void unload();

    QString m_name;
    QUrl m_source;
    bool m_running = false;
    bool m_loaded = false;      // it was asked for, so it has to go
};
