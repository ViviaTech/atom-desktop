#include "holidays.h"

#include <KHolidays/HolidayRegion>

#include <QDate>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QMap>

#include <algorithm>
#include <cstdio>

using KHolidays::HolidayRegion;

namespace Holidays {

// Every region's name by its code, read once: KHolidays opens the region's file each time it's asked
static const QMap<QString, QString> &names()
{
    static const QMap<QString, QString> all = [] {
        QMap<QString, QString> read;
        const QStringList codes = HolidayRegion::regionCodes();
        for (const QString &code : codes) {
            read.insert(code, HolidayRegion::name(code));
        }
        return read;
    }();
    return all;
}

QString regionOf(const QString &code)
{
    const QString c = code.trimmed().toLower();
    if (c.isEmpty()) {
        return {};
    }
    return names().contains(c) ? c : HolidayRegion::defaultRegionCode(c);
}

QString nameOf(const QString &region)
{
    if (region.isEmpty()) {
        return {};
    }
    const QString name = names().value(region);
    if (names().keys(name).size() < 2) {
        return name;
    }
    const QLocale::Language lang = QLocale(HolidayRegion::languageCode(region)).language();
    return QStringLiteral("%1 (%2)").arg(name, QLocale::languageToString(lang));
}

QString find(const QString &text)
{
    const QString t = text.simplified();
    if (const QString byCode = regionOf(t); !byCode.isEmpty() || t.isEmpty()) {
        return byCode;
    }
    // the whole name, then one of its parts ("Germany, Bavaria"), then its beginning. Among equals the shortest name
    // is the country's own, and for a country with one plan per language the one this computer speaks.
    QString best;
    int bestScore = 0;
    for (const auto &[code, name] : names().asKeyValueRange()) {
        const QStringList parts = name.split(QStringLiteral(", "));
        int score = 0;
        if (nameOf(code).compare(t, Qt::CaseInsensitive) == 0) {
            score = 4000;
        } else if (name.compare(t, Qt::CaseInsensitive) == 0) {
            score = 3000;
        } else if (parts.contains(t, Qt::CaseInsensitive)) {
            score = 2000;
        } else if (t.size() > 2 && std::any_of(parts.cbegin(), parts.cend(), [&](const QString &p) {
                       return p.startsWith(t, Qt::CaseInsensitive);
                   })) {
            score = 1000;
        }
        if (score == 0) {
            continue;
        }
        score -= name.size();
        const QString country = HolidayRegion::countryCode(code).section(QLatin1Char('-'), 0, 0);
        if (HolidayRegion::defaultRegionCode(country) == code) {
            score += 1;
        }
        if (score > bestScore) {
            bestScore = score;
            best = code;
        }
    }
    return best;
}

int print(const QStringList &args)
{
    const QString region = regionOf(args.value(0));
    const int from = args.value(1).toInt(), to = args.value(2).toInt();
    if (region.isEmpty() || from < 1900 || to < from) {
        std::fprintf(stderr, "atom-settings --holidays COUNTRY|REGION FROM-YEAR TO-YEAR: no plan for that\n");
        return 1;
    }
    QJsonObject out;
    const KHolidays::Holiday::List days = HolidayRegion(region).rawHolidays(QDate(from, 1, 1), QDate(to, 12, 31));
    for (const KHolidays::Holiday &h : days) {
        if (h.dayType() != KHolidays::Holiday::NonWorkday) {
            continue;
        }
        for (int i = 0; i < h.duration(); ++i) {
            const QString day = h.observedStartDate().addDays(i).toString(Qt::ISODate);
            const QString had = out.value(day).toString();
            out.insert(day, had.isEmpty() || had == h.name() ? h.name() : had + QStringLiteral(", ") + h.name());
        }
    }
    const QByteArray json = QJsonDocument(out).toJson(QJsonDocument::Compact) + '\n';
    std::fwrite(json.constData(), 1, json.size(), stdout);
    return 0;
}

} // namespace Holidays
