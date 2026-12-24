#pragma once
// For a screen reader (Orca): is one listening, and what in a surface doesn't it hear yet? Qt Quick hands it only the items
// that carry an `Accessible`, so a plain Text says nothing: qml/Atom/Reader.qml asks here for those and gives them one,
// only while somebody listens.
//
//   ScreenReader.active                       a reader (or a test) is on the accessibility bus
//   ScreenReader.texts(root, iconFont)        the shown Text items under `root` that nothing reads: neither they themselves nor a
//                                             button around them (glyphs of the icon font aren't words)
//   ScreenReader.presses(root)                tests: what can be pressed (a pointing hand) and says no name, as text
#include <QAccessible>
#include <QCursor>
#include <QFont>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

class ScreenReader : public QObject, public QAccessible::ActivationObserver
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)

public:
    explicit ScreenReader(QObject *parent = nullptr)
        : QObject(parent)
        , m_active(QAccessible::isActive())
    {
        QAccessible::installActivationObserver(this);
    }
    ~ScreenReader() override { QAccessible::removeActivationObserver(this); }

    bool active() const { return m_active; }
    void accessibilityActiveChanged(bool active) override
    {
        if (m_active != active) {
            m_active = active;
            Q_EMIT activeChanged();
        }
    }

    Q_INVOKABLE QList<QQuickItem *> texts(QQuickItem *root, const QString &iconFont) const
    {
        QList<QQuickItem *> out;
        walk(root, [&](QQuickItem *item) {
            if (item->inherits("QQuickText") && !QAccessible::queryAccessibleInterface(item)
                && item->property("font").value<QFont>().family() != iconFont && !item->property("text").toString().trimmed().isEmpty()) {
                out << item;
            }
        });
        return out;
    }
    Q_INVOKABLE QStringList presses(QQuickItem *root) const
    {
        QStringList out;
        walk(root, [&](QQuickItem *item) {
            if (item->inherits("QQuickMouseArea") && item->isEnabled() && item->cursor().shape() == Qt::PointingHandCursor && !named(item)) {
                QStringList at;
                for (QQuickItem *up = item; up && up != root && at.size() < 5; up = up->parentItem()) {
                    at << QString::fromLatin1(up->metaObject()->className()).section(QLatin1Char('_'), 0, 0);
                }
                out << QStringLiteral("%1x%2 %3").arg(item->width()).arg(item->height()).arg(at.join(QLatin1String(" < ")));
            }
        });
        return out;
    }

Q_SIGNALS:
    void activeChanged();

private:
    // every shown item under it, leaving out what's inside a control that says a name for all of it
    template<typename F>
    static void walk(QQuickItem *item, F &&each)
    {
        if (!item || !item->isVisible()) {
            return;
        }
        each(item);
        if (speaksForAll(item)) {
            return;
        }
        const auto kids = item->childItems();
        for (QQuickItem *child : kids) {
            walk(child, each);
        }
    }
    static bool speaksForAll(QQuickItem *item)
    {
        QAccessibleInterface *i = QAccessible::queryAccessibleInterface(item);
        if (!i) {
            return false;
        }
        switch (i->role()) {
        case QAccessible::Button:
        case QAccessible::CheckBox:
        case QAccessible::RadioButton:
        case QAccessible::Switch:
        case QAccessible::Slider:
        case QAccessible::MenuItem:
        case QAccessible::ListItem:
        case QAccessible::PageTab:
        case QAccessible::Link:
        case QAccessible::Graphic:
        case QAccessible::StaticText:
            return !i->text(QAccessible::Name).isEmpty();
        default:
            return false;
        }
    }
    static bool named(QQuickItem *item)
    {
        for (QQuickItem *up = item; up; up = up->parentItem()) {
            if (speaksForAll(up)) {
                return true;
            }
        }
        // (a press area beside the item it belongs to: the parent's)
        return false;
    }

    bool m_active;
};
