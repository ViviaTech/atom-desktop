#pragma once

#include <QString>
#include <QStringList>

// Every country's public holidays, from the plan files KDE's calendar uses (KHolidays): offline, no account.
// Regions have codes like "de_de" (Germany) and "de-by_de" (Bavaria).
namespace Holidays {

// A region's code from one, or from a country's two letters ("de"); empty when there's none.
QString regionOf(const QString &code);

// What a person reads: "Germany, Bavaria"; the language too where a country has one plan for each.
QString nameOf(const QString &region);

// The region somebody typed: its code or its name, or a part of the name ("bavaria"); empty when there's none.
QString find(const QString &text);

// `atom-settings --holidays CODE FROM TO` (years): the days off as JSON, {"2026-10-03": "Tag der Deutschen Einheit"},
// for bin/agenda.py. No window and no display. Returns the exit status.
int print(const QStringList &args);

} // namespace Holidays
