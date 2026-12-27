#include "iconwatch.h"

#include <QDBusConnection>
#include <QGuiApplication>
#include <QQuickItem>
#include <QQuickWindow>

IconWatch::IconWatch(QObject *parent)
    : QObject(parent)
{
    // (KDE says it once for each of its six sizes, and its own loader has to have heard it first)
    m_soon.setSingleShot(true);
    m_soon.setInterval(300);
    connect(&m_soon, &QTimer::timeout, this, [this] { Q_EMIT refreshed(refresh()); });
}

void IconWatch::setActive(bool on)
{
    if (m_active == on) {
        return;
    }
    m_active = on;
    auto bus = QDBusConnection::sessionBus();
    const auto path = QStringLiteral("/KIconLoader"), iface = QStringLiteral("org.kde.KIconLoader"), signal = QStringLiteral("iconChanged");
    if (on) {
        bus.connect(QString(), path, iface, signal, this, SLOT(changed(int)));
    } else {
        bus.disconnect(QString(), path, iface, signal, this, SLOT(changed(int)));
        m_soon.stop();
    }
    Q_EMIT activeChanged();
}

void IconWatch::changed(int)
{
    m_soon.start();
}

int IconWatch::refresh()
{
    int n = 0;
    const auto windows = QGuiApplication::allWindows();
    for (QWindow *w : windows) {
        if (auto *quick = qobject_cast<QQuickWindow *>(w)) {
            n += refresh(quick->contentItem());
        }
    }
    return n;
}

int IconWatch::refresh(QQuickItem *item)
{
    int n = 0;
    if (item->inherits("Icon")) {
        const QVariant source = item->property("source");
        if (source.isValid()) {
            // (written past QML, so a binding on it stays)
            item->setProperty("source", QVariant());
            item->setProperty("source", source);
            n++;
        }
    }
    const auto children = item->childItems();
    for (QQuickItem *child : children) {
        n += refresh(child);
    }
    return n;
}
