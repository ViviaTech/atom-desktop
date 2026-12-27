#pragma once
// Another set of icons, seen at once. KDE tells every program (org.kde.KIconLoader), and KIconThemes hands out the new ones from then on; but a
// Kirigami.Icon that's already drawn keeps its picture till something else of it changes, its colours for one. So each of them in this
// process's windows, a KDE widget's too, is asked for its icon anew. Nothing but QObject's own is used of them: a class of the name "Icon" with a `source`.
//
//   IconWatch.active = true
#include <QObject>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class QQuickItem;

class IconWatch : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
    explicit IconWatch(QObject *parent = nullptr);
    bool active() const { return m_active; }
    void setActive(bool on);
    // how many of them there were
    Q_INVOKABLE int refresh();

Q_SIGNALS:
    void activeChanged();
    void refreshed(int icons);

private Q_SLOTS:
    void changed(int group);

private:
    static int refresh(QQuickItem *item);
    bool m_active = false;
    QTimer m_soon;
};
