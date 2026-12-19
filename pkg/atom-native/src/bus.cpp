#include "bus.h"

#include <QDBusConnection>
#include <QJSEngine>
#include <QJSValue>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonValue>
#include <QQmlEngine>

// A JS object or array set from QML arrives as a QJSValue: keep it as plain maps and lists, so Peek can write it as
// JSON (QJsonDocument::fromVariant gives nothing for a QJSValue: every Peek of a value QML set read "") and an equal
// value compares equal (no stateChanged for nothing)
static QVariant plain(const QVariant &value)
{
    if (value.metaType() == QMetaType::fromType<QJSValue>()) {
        return value.value<QJSValue>().toVariant();
    }
    return value;
}

Bus::Bus(QObject *parent)
    : QObject(parent)
{
    // a second process importing Atom.Native has its own connection: the path never clashes
    QDBusConnection::sessionBus().registerObject(QStringLiteral("/Atom"), this, QDBusConnection::ExportScriptableSlots);
}

Bus *Bus::instance()
{
    static Bus *bus = new Bus;      // lives as long as the process; no engine owns it
    return bus;
}

Bus *Bus::create(QQmlEngine *, QJSEngine *)
{
    Bus *bus = instance();
    QJSEngine::setObjectOwnership(bus, QJSEngine::CppOwnership);
    return bus;
}

void Bus::send(const QString &topic, const QVariant &data)
{
    Q_EMIT message(topic, data);
}

void Bus::set(const QString &key, const QVariant &given)
{
    const QVariant value = plain(given);
    if (m_state.value(key) == value && m_state.contains(key)) {
        return;
    }
    m_state.insert(key, value);
    Q_EMIT stateChanged();
}

void Bus::Post(const QString &topic, const QString &json)
{
    const QVariant data = QJsonDocument::fromJson(json.toUtf8()).toVariant();
    set(topic, data);
    send(topic, data);
}

QString Bus::Peek(const QString &topic) const
{
    if (!m_state.contains(topic)) {
        return QStringLiteral("null");
    }
    // (a document holds only an object or an array: a string or a number goes out as the one item of an array)
    const QJsonValue v = QJsonValue::fromVariant(m_state.value(topic));
    if (v.isObject()) {
        return QString::fromUtf8(QJsonDocument(v.toObject()).toJson(QJsonDocument::Compact));
    }
    if (v.isArray()) {
        return QString::fromUtf8(QJsonDocument(v.toArray()).toJson(QJsonDocument::Compact));
    }
    const QByteArray one = QJsonDocument(QJsonArray{v}).toJson(QJsonDocument::Compact);
    return QString::fromUtf8(one.mid(1, one.size() - 2));
}
