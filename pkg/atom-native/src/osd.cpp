#include "osd.h"
#include "busplace.h"

#include <QDBusArgument>
#include <QDBusMessage>
#include <QJSEngine>
#include <QMetaMethod>
#include <QRect>

namespace
{
const QString PATH = QStringLiteral("/org/kde/osdService");
const QString IFACE = QStringLiteral("org.kde.osdService");

// What a call brings, as QML can read it (a rectangle comes as four numbers in a box of the bus's own)
QVariant plain(const QVariant &v)
{
    if (v.metaType() != QMetaType::fromType<QDBusArgument>()) {
        return v;
    }
    const auto box = v.value<QDBusArgument>();
    return box.currentSignature() == QLatin1String("(iiii)") ? QVariant(qdbus_cast<QRect>(box)) : QVariant();
}

// A slot of KDE's object, by its name and what it's called with
bool call(QObject *o, const QString &name, const QVariantList &values)
{
    const QMetaObject *meta = o->metaObject();
    for (int i = QObject::staticMetaObject.methodCount(); i < meta->methodCount(); ++i) {
        const QMetaMethod m = meta->method(i);
        if (m.methodType() != QMetaMethod::Slot || m.access() != QMetaMethod::Public || m.parameterCount() != values.size() || values.size() > 10
            || m.name() != name.toUtf8()) {
            continue;
        }
        QVariantList with = values;
        QGenericArgument args[10];
        bool fits = true;
        for (int a = 0; a < with.size() && fits; ++a) {
            fits = with[a].metaType() == m.parameterMetaType(a) || with[a].convert(m.parameterMetaType(a));
            args[a] = QGenericArgument(with[a].typeName(), with[a].constData());
        }
        if (fits && m.invoke(o, Qt::DirectConnection, args[0], args[1], args[2], args[3], args[4], args[5], args[6], args[7], args[8], args[9])) {
            return true;
        }
    }
    return false;
}
}

Osd::Osd(QObject *parent)
    : QObject(parent)
    , m_calls(new OsdCalls(this))
{
}

Osd *Osd::create(QQmlEngine *, QJSEngine *)
{
    static Osd *o = new Osd;        // one per process, like Bus
    QJSEngine::setObjectOwnership(o, QJSEngine::CppOwnership);
    return o;
}

void Osd::setActive(bool on)
{
    if (on == m_active || (on && !BusPlace::allowed())) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (on) {
        m_kdes = bus.objectRegisteredAt(PATH);
        bus.unregisterObject(PATH);
        if (!bus.registerVirtualObject(PATH, m_calls)) {
            if (m_kdes) {
                bus.registerObject(PATH, m_kdes, QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllSignals);
            }
            return;
        }
    } else {
        bus.unregisterObject(PATH);
        if (m_kdes) {       // (as plasmashell itself does it)
            bus.registerObject(PATH, m_kdes, QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllSignals);
        }
    }
    m_active = on;
    Q_EMIT activeChanged();
}

bool Osd::take(const QString &what, const QVariantList &values)
{
    if (m_knows.contains(what)) {
        Q_EMIT asked(what, values);
        return true;
    }
    return m_kdes && call(m_kdes, what, values);
}

void Osd::said(const QString &icon, int percent, int most, const QString &text)
{
    QDBusMessage m = QDBusMessage::createSignal(PATH, IFACE, percent < 0 ? QStringLiteral("osdText") : QStringLiteral("osdProgress"));
    if (percent < 0) {
        m << icon << text;
    } else {
        m << icon << percent << most << text;
    }
    QDBusConnection::sessionBus().send(m);
}

QString OsdCalls::introspect(const QString &path) const
{
    if (path != PATH) {
        return {};
    }
    const auto method = [](const char *name, std::initializer_list<const char *> types) {
        QString out = QStringLiteral("    <method name=\"%1\">\n").arg(QLatin1String(name));
        for (const char *t : types) {
            out += QStringLiteral("      <arg type=\"%1\" direction=\"in\"/>\n").arg(QLatin1String(t));
        }
        return out + QStringLiteral("    </method>\n");
    };
    return QStringLiteral("  <interface name=\"%1\">\n").arg(IFACE)
        + QStringLiteral("    <signal name=\"osdProgress\"><arg name=\"icon\" type=\"s\"/><arg name=\"percent\" type=\"i\"/><arg name=\"maximumPercent\" type=\"i\"/>"
                         "<arg name=\"additionalText\" type=\"s\"/></signal>\n"
                         "    <signal name=\"osdText\"><arg name=\"icon\" type=\"s\"/><arg name=\"text\" type=\"s\"/></signal>\n")
        + method("brightnessChanged", {"i"}) + method("screenBrightnessChanged", {"i", "s", "s", "i", "(iiii)"}) + method("keyboardBrightnessChanged", {"i"})
        + method("volumeChanged", {"i"}) + method("volumeChanged", {"i", "i"}) + method("microphoneVolumeChanged", {"i"})
        + method("mediaPlayerVolumeChanged", {"i", "s", "s"}) + method("kbdLayoutChanged", {"s"}) + method("virtualDesktopChanged", {"s"})
        + method("touchpadEnabledChanged", {"b"}) + method("wifiEnabledChanged", {"b"}) + method("bluetoothEnabledChanged", {"b"})
        + method("wwanEnabledChanged", {"b"}) + method("virtualKeyboardEnabledChanged", {"b"}) + method("powerManagementInhibitedChanged", {"b"})
        + method("powerProfileChanged", {"s"}) + method("showText", {"s", "s"}) + method("hide", {}) + QStringLiteral("  </interface>\n");
}

bool OsdCalls::handleMessage(const QDBusMessage &message, const QDBusConnection &bus)
{
    if (message.type() != QDBusMessage::MethodCallMessage || (!message.interface().isEmpty() && message.interface() != IFACE)) {
        return false;
    }
    QVariantList values;
    const QVariantList brought = message.arguments();
    for (const QVariant &v : brought) {
        values << plain(v);
    }
    if (!m_osd->take(message.member(), values)) {
        return false;
    }
    if (message.isReplyRequired()) {
        bus.send(message.createReply());
    }
    return true;
}
