#pragma once
// KDE's pop-up for the volume, the brightness and whatever else just changed (org.kde.osdService, plasmashell's own object at
// /org/kde/osdService): while Atom draws it, the calls that Atom knows come here instead of to KDE's.
//
//   Osd.knows = ["volumeChanged", ...]       the calls Atom draws; any other one still reaches KDE's, which shows it as ever
//   Osd.active = true                        (Shell.host(); only in plasmashell)
//   Connections { target: Osd; function onAsked(what, values) {...} }
//   Osd.said("audio-volume-high", 60, 100, "")      what KDE's says on the bus as it shows something, for whoever listens
//
// Not active any more (or with the shell gone), KDE's has its place back: nothing of it is changed.
#include <QDBusVirtualObject>
#include <QObject>
#include <QPointer>
#include <QStringList>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class OsdCalls;

class Osd : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QStringList knows MEMBER m_knows NOTIFY knowsChanged)

public:
    static Osd *create(QQmlEngine *, QJSEngine *);
    bool active() const { return m_active; }
    void setActive(bool on);
    Q_INVOKABLE void said(const QString &icon, int percent, int most, const QString &text);        // percent < 0: words alone

Q_SIGNALS:
    void activeChanged();
    void knowsChanged();
    void asked(const QString &what, const QVariantList &values);

private:
    friend class OsdCalls;
    explicit Osd(QObject *parent = nullptr);
    bool take(const QString &what, const QVariantList &values);      // -> did anything show it?
    bool m_active = false;
    QStringList m_knows;
    OsdCalls *m_calls;
    QPointer<QObject> m_kdes;
};

class OsdCalls : public QDBusVirtualObject
{
    Q_OBJECT
public:
    explicit OsdCalls(Osd *o) : QDBusVirtualObject(o), m_osd(o) {}
    QString introspect(const QString &path) const override;
    bool handleMessage(const QDBusMessage &message, const QDBusConnection &bus) override;
private:
    Osd *m_osd;
};
