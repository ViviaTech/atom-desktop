#pragma once
// The desktop's right-click menu: Atom's own doors where KDE's are. Plasma still makes the menu (the folder's entries, your
// own choice of what the right button does); as it opens, KDE's "Desktop and Wallpaper", edit mode and widget list make room
// for `entries` and go into one submenu, whole. A menu without them (another right-button action) is left as it is.
//
//   DesktopMenu.follow(Plasmoid.containment.corona)     (Shell.host(); only plasmashell has one)
//   DesktopMenu.entries: [{ id: "theme", text: "Wallpaper and Theme…", icon: "preferences-desktop-wallpaper" }, ...]
//   Connections { target: DesktopMenu; function onChosen(id, screen, bar) {...} }
//
// "taskbar" shows only where the desktop's screen has an Atom bar that can be edited: `bar` is its id (else 0).
// Nothing here is written to KDE's config, and nothing of Plasma is linked: its public properties and signals are asked
// for by name, so when a Plasma release has them no more, its own menu is simply what opens.
#include <QList>
#include <QMenu>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

class DesktopMenu : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantList entries MEMBER m_entries NOTIFY entriesChanged)
    Q_PROPERTY(QString plasmaText MEMBER m_plasmaText NOTIFY entriesChanged)     // the submenu's name

public:
    static DesktopMenu *create(QQmlEngine *, QJSEngine *);
    Q_INVOKABLE void follow(QObject *corona);

Q_SIGNALS:
    void entriesChanged();
    void opened(const QStringList &texts);                  // what the menu has, top to bottom ("" = a line), for tests
    void chosen(const QString &id, const QString &screen, int bar);

protected:
    bool eventFilter(QObject *o, QEvent *e) override;

private Q_SLOTS:
    void desktops();        // the desktops there are now, new ones included
    void aboutToOpen();     // a desktop is making its menu now (its contextualActionsAboutToShow)

private:
    explicit DesktopMenu(QObject *parent = nullptr);
    void rewrite(QMenu *menu);
    void stop();
    QVariantList m_entries;
    QString m_plasmaText;
    QPointer<QObject> m_corona, m_desktop;
    QList<QPointer<QMenu>> m_menus;         // made since the desktop said so
    QTimer m_window;
};
