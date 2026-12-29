#include "kconfigbatch.h"

#include <KConfig>
#include <KConfigGroup>
#include <kconfig_version.h>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QString>
#include <QStringList>

#include <cmath>
#include <cstdio>

namespace KConfigBatch {

namespace {

bool formatScalar(const QJsonValue &val, QString *out)
{
    if (val.isString()) {
        *out = val.toString();
        return true;
    }
    if (val.isBool()) {
        *out = val.toBool() ? QStringLiteral("true") : QStringLiteral("false");
        return true;
    }
    if (val.isDouble()) {
        const double d = val.toDouble();
        if (!std::isfinite(d)) {
            return false;
        }
        const double tr = std::trunc(d);
        if (d == tr && d >= -9007199254740992.0 && d <= 9007199254740992.0) {
            *out = QString::number(static_cast<qint64>(tr));
        } else {
            *out = QString::number(d, 'g', 15);
        }
        return true;
    }
    return false;
}

} // namespace

int run()
{
    QFile in;
    if (!in.open(stdin, QIODevice::ReadOnly)) {
        std::fprintf(stderr, "atom-settings --kconfig-batch: failed to open stdin\n");
        return 1;
    }
    const QByteArray raw = in.readAll();
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        std::fprintf(stderr, "atom-settings --kconfig-batch: invalid JSON: %s\n",
                     qPrintable(err.errorString()));
        return 1;
    }

    const QJsonObject root = doc.object();
    const QJsonValue fileVal = root.value(QStringLiteral("file"));
    if (!fileVal.isString() || fileVal.toString().isEmpty()) {
        std::fprintf(stderr, "atom-settings --kconfig-batch: missing string 'file'\n");
        return 1;
    }
    const QString filePath = fileVal.toString();
    const bool notify = root.value(QStringLiteral("notify")).toBool(false);

    const QJsonValue groupsVal = root.value(QStringLiteral("groups"));
    if (!groupsVal.isArray()) {
        std::fprintf(stderr, "atom-settings --kconfig-batch: missing array 'groups'\n");
        return 1;
    }
    const QJsonArray groups = groupsVal.toArray();
    if (groups.isEmpty()) {
        return 0;
    }

    const QString parentDir = QFileInfo(filePath).absolutePath();
    if (!parentDir.isEmpty() && !QDir().mkpath(parentDir)) {
        std::fprintf(stderr, "atom-settings --kconfig-batch: cannot create directory %s\n",
                     qPrintable(parentDir));
        return 1;
    }

    KConfig config(filePath, KConfig::SimpleConfig);
    const KConfigBase::WriteConfigFlags flags = notify ? (KConfig::Normal | KConfig::Notify) : KConfig::Normal;

    for (const QJsonValue &item : groups) {
        if (!item.isArray()) {
            std::fprintf(stderr, "atom-settings --kconfig-batch: group entry must be [path, keys]\n");
            return 1;
        }
        const QJsonArray pair = item.toArray();
        if (pair.size() != 2 || !pair.at(0).isArray() || !pair.at(1).isObject()) {
            std::fprintf(stderr, "atom-settings --kconfig-batch: group entry must be [[group...], {key: val}]\n");
            return 1;
        }
        const QJsonArray pathArr = pair.at(0).toArray();
        if (pathArr.isEmpty()) {
            std::fprintf(stderr, "atom-settings --kconfig-batch: empty group path\n");
            return 1;
        }
        QStringList parts;
        parts.reserve(pathArr.size());
        for (const QJsonValue &p : pathArr) {
            if (!p.isString() || p.toString().isEmpty()) {
                std::fprintf(stderr, "atom-settings --kconfig-batch: group name must be a non-empty string\n");
                return 1;
            }
            parts.append(p.toString());
        }

        KConfigGroup grp = config.group(parts.first());
        for (qsizetype i = 1; i < parts.size(); ++i) {
            grp = grp.group(parts.at(i));
        }

        const QJsonObject entries = pair.at(1).toObject();
        for (auto it = entries.constBegin(); it != entries.constEnd(); ++it) {
            const QString key = it.key();
            const QJsonValue val = it.value();
            if (val.isNull()) {
                grp.deleteEntry(key, flags);
            } else {
                QString text;
                if (!formatScalar(val, &text)) {
                    std::fprintf(stderr, "atom-settings --kconfig-batch: unsupported value for key '%s'\n",
                                 qPrintable(key));
                    return 1;
                }
                grp.writeEntry(key, text, flags);
            }
        }
    }

#if KCONFIG_VERSION >= QT_VERSION_CHECK(6, 33, 0)
    const bool synced = config.syncNow();
#else
    const bool synced = config.sync();
#endif
    if (!synced) {
        std::fprintf(stderr, "atom-settings --kconfig-batch: sync failed for %s\n", qPrintable(filePath));
        return 1;
    }
    return 0;
}

} // namespace KConfigBatch
