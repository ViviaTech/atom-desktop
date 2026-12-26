#pragma once
#include <QPointer>
#include <QQuickItem>
#include <QUrl>
#include <QVariant>
#include <QWidget>
#include <QWindow>
#include <memory>

namespace PlasmaQuick { class ConfigView; }

// Atom.KdeWidgets: what the Customize page needs to draw the settings of KDE's widgets itself (qml/Atom/customize/widget/). A module of
// its own beside Atom.Native: it's the one thing that needs libplasma, and without it only those settings are missing.

// A widget's settings with a page of ours where KDE's dialog would be. Plasma's public ConfigView gives them the engine and the context
// they expect; its window never shows, and what it loads is `page`, which stands in this item. (`page` lives in that engine: text,
// numbers and objects pass between the two, a script's lists don't.)
class WidgetSettings : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QObject *applet READ applet WRITE setApplet NOTIFY appletChanged)
    Q_PROPERTY(QUrl page MEMBER m_page NOTIFY pageChanged)
    Q_PROPERTY(QQuickItem *content READ content NOTIFY contentChanged)

public:
    explicit WidgetSettings(QQuickItem *parent = nullptr);
    ~WidgetSettings() override;
    QObject *applet() const { return m_applet; }
    void setApplet(QObject *applet);
    QQuickItem *content() const { return m_content; }

Q_SIGNALS:
    void appletChanged();
    void pageChanged();
    void contentChanged();

protected:
    void geometryChange(const QRectF &now, const QRectF &was) override;
    void componentComplete() override;

private:
    void open();
    void close();
    QPointer<QObject> m_applet;
    QUrl m_page;
    QPointer<QQuickItem> m_content;
    std::unique_ptr<PlasmaQuick::ConfigView> m_view;
};

// What a script can't ask of somebody else's controls
class Controls : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;
    // what a control is, whatever style draws it: "check", "radio", "combo", "spin", "slider", "text", "area", "colour", "keys", "button",
    // "label", "message", "list", "grid", "handle" (what a list's row is dragged by), "chooser" (KDE's sensors), "store" (KDE's Get New…), "skip"; "": a box of others
    Q_INVOKABLE QString kind(QObject *o) const;
    Q_INVOKABLE QVariantList kids(QQuickItem *o) const;
    // everything in `page` that opens over it: [{ object, is: "menu" | "popup" | "font" | "icon" | "colour" | "file" | "window" }]
    Q_INVOKABLE QVariantList popups(QObject *page) const;
    Q_INVOKABLE void set(QObject *o, const QString &name, const QVariant &value) const;        // as a hand would: its binding stays
    Q_INVOKABLE void press(QObject *button) const;          // as a click does it (a script can't: `pressed` is a property to it)
    // the windows there are now; hush(): those that came since are closed before they're drawn. How many there were
    Q_INVOKABLE void note();
    Q_INVOKABLE int hush();
    // the icon chosen in Atom's own picker, given to KDE's one that was closed (its answer can't be set any other way)
    Q_INVOKABLE bool giveIcon(const QString &name) const;
    // "Configure…" of a widget (its menu's, or a button in it) says asked() from now on; ownWindow(): KDE's window for it after all
    Q_INVOKABLE void answerFor(QObject *applet);
    Q_INVOKABLE void ownWindow(QObject *applet) const;

Q_SIGNALS:
    void asked(QObject *applet);

private:
    QList<QPointer<QWindow>> m_known;
    QPointer<QWidget> m_icons;          // KDE's icon picker, closed
};
