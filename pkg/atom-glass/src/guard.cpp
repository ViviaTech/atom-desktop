/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#include "guard.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QSaveFile>

#include <dlfcn.h>

Q_DECLARE_LOGGING_CATEGORY(ATOM_GLASS)

namespace AtomGlass::Guard
{

namespace
{

constexpr int s_most = 3;
constexpr qint64 s_window = 300;

bool s_running = false; // (made in this KWin: what's noted are its own start and the ones before it)

QString path()
{
    const QString env = qEnvironmentVariable("ATOM_GLASS_GUARD");
    if (!env.isEmpty()) {
        return env;
    }
    QString state = qEnvironmentVariable("XDG_STATE_HOME");
    if (state.isEmpty()) {
        state = QDir::homePath() + QStringLiteral("/.local/state");
    }
    return state + QStringLiteral("/rice/glass-guard.json");
}

// Which build this is: the time of the file it was loaded from (seconds: atom/glass.py reads the same).
qint64 build()
{
    Dl_info info;
    if (!dladdr(reinterpret_cast<const void *>(&allows), &info) || !info.dli_fname) {
        return 0;
    }
    return QFileInfo(QFile::decodeName(info.dli_fname)).lastModified().toSecsSinceEpoch();
}

struct Notes
{
    QList<qint64> starts; // the recent ones that didn't end (seconds since the epoch)
    qint64 off = 0;       // since when this build is kept off; 0: it isn't
};

Notes read()
{
    QFile file(path());
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    const QJsonObject o = QJsonDocument::fromJson(file.readAll()).object();
    if (o.value(QLatin1String("build")).toInteger() != build()) {
        return {};
    }
    Notes notes;
    notes.off = o.value(QLatin1String("off")).toInteger();
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    for (const auto values = o.value(QLatin1String("starts")).toArray(); const QJsonValue &v : values) {
        if (const qint64 at = v.toInteger(); at <= now && now - at < s_window) {
            notes.starts << at;
        }
    }
    return notes;
}

void write(const Notes &notes)
{
    const QString to = path();
    QDir().mkpath(QFileInfo(to).absolutePath());
    QJsonArray starts;
    for (qint64 at : notes.starts) {
        starts << at;
    }
    QSaveFile file(to);
    if (!file.open(QIODevice::WriteOnly)
        || file.write(QJsonDocument(QJsonObject{{QStringLiteral("build"), build()},
                                                {QStringLiteral("starts"), starts},
                                                {QStringLiteral("off"), notes.off}})
                          .toJson(QJsonDocument::Compact))
            < 0
        || !file.commit()) {
        qCWarning(ATOM_GLASS) << "can't note the glass's starts in" << to << file.errorString();
    }
}

} // namespace

bool allows()
{
    if (s_running) {
        return true;
    }
    Notes notes = read();
    if (!notes.off && notes.starts.size() >= s_most) {
        notes.off = QDateTime::currentSecsSinceEpoch();
        write(notes);
        qCWarning(ATOM_GLASS) << "KWin went down" << notes.starts.size() << "times in a row with the glass on: it stays off";
    }
    return !notes.off;
}

void started()
{
    s_running = true;
    Notes notes = read();
    notes.starts << QDateTime::currentSecsSinceEpoch();
    write(notes);
}

void ended()
{
    s_running = false;
    write({});
}

} // namespace AtomGlass::Guard
