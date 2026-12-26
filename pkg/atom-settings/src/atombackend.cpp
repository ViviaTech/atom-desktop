#include "atombackend.h"
#include "holidays.h"

#include <QDateTime>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QJsonArray>
#include <QJsonDocument>
#include <QProcess>
#include <QTimer>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <cmath>
#include <utility>

namespace {

QJsonObject readJsonObj(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        return {};
    }
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    return doc.isObject() ? doc.object() : QJsonObject{};
}

QString runPython(const QStringList &args, int timeoutMs = 2000)
{
    QProcess proc;
    proc.start(QStringLiteral("python3"), args);
    if (!proc.waitForStarted(timeoutMs)) {
        return {};
    }
    if (!proc.waitForFinished(timeoutMs)) {
        proc.kill();
        proc.waitForFinished(200);
        return {};
    }
    if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) {
        return {};
    }
    return QString::fromUtf8(proc.readAllStandardOutput()).trimmed();
}

// where in a JSON object like settings.json the setting `path` ("pad.speed") is: `value` there
void putAt(QJsonObject &o, const QStringList &path, const QJsonValue &value)
{
    if (path.size() == 1) {
        o.insert(path.first(), value);
        return;
    }
    QJsonObject inner = o.value(path.first()).toObject();
    putAt(inner, path.mid(1), value);
    o.insert(path.first(), inner);
}

QString modePath(const QString &module)
{
    return QStringLiteral("modules.%1.mode").arg(module);
}

const int kSaved = 3;       // rice.py: what was asked for is saved, but not all of it could be applied
const QString kCity = QStringLiteral("weather.city");
const QString kHolidays = QStringLiteral("calendar.holidays");
const QString kPadMode = QStringLiteral("pad.mode");

} // namespace

AtomBackend::AtomBackend(const QString &repoRoot, QObject *parent)
    : QObject(parent)
    , m_repoRoot(repoRoot)
{
    ProbeData empty;
    empty.version = QStringLiteral("…");
    rebuildDoors(empty);

    reload();
}

AtomBackend::ProbeData AtomBackend::probeSync(const QString &repoRoot)
{
    ProbeData data;

    // 1. The settings as Atom reads them (atom/options), the tiered module registry, capabilities and version
    const QString pyCode = QStringLiteral(
        "import json, sys; sys.path.insert(0, sys.argv[1]); "
        "import atom; from atom import calendars, caps, modules, options, place, updater; "
        "print(json.dumps({"
        "'values': options.values(), "
        "'channel': updater.channel(), "
        "'version': getattr(atom, '__version__', ''), "
        "'found': caps.found(), "
        "'place': place.here(), "
        "'calendars': calendars.here(), "
        "'native': modules.state_list(tiers=('native',)), "
        "'optional': modules.state_list(tiers=modules.EXTERNAL_TIERS)"
        "}))");
    const QString capsOut = runPython({QStringLiteral("-c"), pyCode, repoRoot}, 4000);
    if (!capsOut.isEmpty()) {
        const QJsonObject obj = QJsonDocument::fromJson(capsOut.toUtf8()).object();
        data.values = obj.value(QStringLiteral("values")).toObject().toVariantMap();
        data.channel = obj.value(QStringLiteral("channel")).toString();
        data.version = obj.value(QStringLiteral("version")).toString();
        data.capsFound = obj.value(QStringLiteral("found")).toObject().toVariantMap();
        data.place = obj.value(QStringLiteral("place")).toObject();
        data.calendars = obj.value(QStringLiteral("calendars")).toArray();
        data.nativeModules = obj.value(QStringLiteral("native")).toArray();
        data.optionalModules = obj.value(QStringLiteral("optional")).toArray();
    }

    // 2. Pad daemon status
    const QString padScript = QDir(repoRoot).filePath(QStringLiteral("bin/pad.py"));
    if (QFileInfo::exists(padScript)) {
        const QString out = runPython({padScript, QStringLiteral("status")}, 1500);
        if (!out.isEmpty()) {
            data.padStatus = QJsonDocument::fromJson(out.toUtf8()).object();
        }
    }

    // 3. Game Keeper's status (Proton builds, the games and whether it tunes them, last sessions)
    const QString keeperBin = QDir(repoRoot).filePath(QStringLiteral("bin/gamekeeper"));
    if (QFileInfo::exists(keeperBin)) {
        const QString out = runPython({keeperBin, QStringLiteral("status"), QStringLiteral("--json")}, 4000);
        if (!out.isEmpty()) {
            data.keeperStatus = QJsonDocument::fromJson(out.toUtf8()).object();
        }
    }

    // 4. Manager status cache
    const QString xdgCache = qEnvironmentVariable("XDG_CACHE_HOME");
    const QString cacheBase = xdgCache.isEmpty() ? QDir::home().filePath(QStringLiteral(".cache")) : xdgCache;
    data.managerStatus = readJsonObj(QDir(cacheBase).filePath(QStringLiteral("rice/manager-status.json")));
    if (data.version.isEmpty()) {
        data.version = data.managerStatus.value(QStringLiteral("version")).toString(QStringLiteral("…"));
    }

    return data;
}

void AtomBackend::reload()
{
    const QString root = m_repoRoot;
    const int probe = ++m_probe;
    auto *watcher = new QFutureWatcher<ProbeData>(this);
    connect(watcher, &QFutureWatcher<ProbeData>::finished, this, [this, watcher, probe]() {
        const ProbeData res = watcher->result();
        watcher->deleteLater();
        if (probe == m_probe && !m_busy && (!m_dirty || m_live.isEmpty())) {        // (what was changed meanwhile stays)
            applyProbe(res);
        }
    });
    watcher->setFuture(QtConcurrent::run([root]() {
        return probeSync(root);
    }));
}

AtomBackend::FeatureSpec AtomBackend::featureOf(const QJsonObject &mod, bool isModule)
{
    FeatureSpec fs;
    fs.id = mod.value(QStringLiteral("id")).toString();
    fs.name = mod.value(QStringLiteral("name")).toString(fs.id);
    fs.glyph = mod.value(QStringLiteral("icon")).toString(QStringLiteral("toggle_on"));
    fs.desc = mod.value(QStringLiteral("subtitle")).toString();
    fs.found = mod.value(QStringLiteral("detected")).toBool(true);
    fs.autoOn = mod.value(QStringLiteral("auto")).toBool(fs.found);
    fs.foundText = mod.value(QStringLiteral("foundText")).toString(fs.found ? QStringLiteral("Available") : QStringLiteral("Not detected"));
    fs.settingsPage = mod.value(QStringLiteral("ui")).toObject().value(QStringLiteral("settings_page")).toString();
    fs.isModule = isModule;
    return fs;
}

// The options that change what you see (`look`) are the Theme page's: the page here has the others, by section.
QVariantMap AtomBackend::modulePageOf(const QJsonObject &mod)
{
    QStringList names;
    QMap<QString, QVariantList> options;
    bool looks = false;
    const QJsonArray schema = mod.value(QStringLiteral("schema")).toArray();
    for (const QJsonValue &ov : schema) {
        const QJsonObject o = ov.toObject();
        if (o.value(QStringLiteral("look")).toBool()) {
            looks = true;
            continue;
        }
        const QString section = o.value(QStringLiteral("section")).toString();
        if (!names.contains(section)) {
            names << section;
        }
        options[section].append(o.toVariantMap());
    }
    QVariantList sections;
    for (const QString &name : std::as_const(names)) {
        sections.append(QVariantMap{{QStringLiteral("name"), name}, {QStringLiteral("options"), options.value(name)}});
    }
    return {
        {QStringLiteral("name"), mod.value(QStringLiteral("name")).toString()},
        {QStringLiteral("sections"), sections},
        {QStringLiteral("looks"), looks},
    };
}

QVariantMap AtomBackend::values() const
{
    QVariantMap out = m_live;
    out.insert(m_edits);
    return out;
}

// A setting as it should be from the next Apply on (atom/options checks it then). A page can be quicker than the first read.
void AtomBackend::set(const QString &path, const QVariant &value)
{
    m_edits.insert(path, value);
    dropSameEdits();
    recomputeDirty();
    Q_EMIT valuesChanged();
}

void AtomBackend::dropSameEdits()
{
    m_edits.removeIf([this](const std::pair<const QString &, QVariant &> &e) {
        return m_live.contains(e.first) && m_live.value(e.first) == e.second;
    });
}

void AtomBackend::applyProbe(const ProbeData &data)
{
    // What can be on or off: Atom's native modules, then the optional ones and the user's own (atom/modules.py)
    m_features.clear();
    m_modules.clear();
    for (const QJsonValue &mv : data.nativeModules) {
        m_features.append(featureOf(mv.toObject(), false));
    }
    for (const QJsonValue &mv : data.optionalModules) {
        const QJsonObject mo = mv.toObject();
        const QVariantMap page = modulePageOf(mo);
        FeatureSpec fs = featureOf(mo, true);
        if (!page.value(QStringLiteral("sections")).toList().isEmpty()) {
            fs.settingsPage = QStringLiteral("module_") + fs.id;
        }
        m_features.append(fs);
        m_modules.insert(fs.id, page);
    }

    const bool first = m_live.isEmpty();
    m_live = data.values;
    // (the controller's mode, where one is held for now: that's what it does)
    if (!data.padStatus.isEmpty()) {
        const QString held = data.padStatus.value(QStringLiteral("forced")).toString();
        m_live.insert(kPadMode, held.isEmpty() ? QStringLiteral("auto") : held);
    }
    dropSameEdits();

    m_keeper = data.keeperStatus.toVariantMap();
    m_placeInfo = QVariantMap{
        {QStringLiteral("systemCity"), data.place.value(QStringLiteral("city")).toString()},
        {QStringLiteral("systemRegion"), Holidays::nameOf(Holidays::regionOf(data.place.value(QStringLiteral("country")).toString()))},
    };

    m_liveCalendars = data.calendars.toVariantList();
    QVariantList calendars = m_liveCalendars;
    if (first) {            // (what was connected here before it stays)
        std::copy_if(m_stagedCalendars.cbegin(), m_stagedCalendars.cend(), std::back_inserter(calendars), [](const QVariant &c) {
            return c.toMap().contains(QStringLiteral("fresh"));
        });
    } else {
        m_calendarAddresses.clear();
        m_calendarLook.clear();
        ++m_calendarAsked;
    }
    m_stagedCalendars = calendars;

    rebuildDoors(data);
    recomputeDirty();

    Q_EMIT calendarsChanged();
    Q_EMIT valuesChanged();
    Q_EMIT keeperChanged();
    Q_EMIT placeChanged();
    Q_EMIT modulesChanged();
    Q_EMIT doorsChanged();
}

void AtomBackend::rebuildDoors(const ProbeData &data)
{
    const QString ver = data.version.isEmpty() ? QStringLiteral("…") : data.version;
    const bool avail = data.managerStatus.value(QStringLiteral("available")).toBool(false);
    const bool crit = data.managerStatus.value(QStringLiteral("critical")).toBool(false);
    const QString latest = data.managerStatus.value(QStringLiteral("latest")).toString(ver);
    const QString channel = data.channel;
    // checked, and nothing at all on the channel (a closed one, while Atom is alpha-only)
    const bool emptyChannel = data.managerStatus.value(QStringLiteral("checked")).toDouble(0) > 0
        && data.managerStatus.value(QStringLiteral("latest")).toString().isEmpty()
        && data.managerStatus.value(QStringLiteral("mode")).toString() != QLatin1String("developer");
    QString chanLabel = channel;
    if (!chanLabel.isEmpty()) chanLabel[0] = chanLabel[0].toUpper();

    const QString updateDesc = channel.isEmpty() ? QStringLiteral("…") : crit
        ? QStringLiteral("%1 channel · %2 · critical update %3 waiting").arg(chanLabel, ver, latest)
        : (avail ? QStringLiteral("%1 channel · %2 · update %3 available").arg(chanLabel, ver, latest)
                 : emptyChannel ? QStringLiteral("%1 channel · %2 · nothing released on it yet").arg(chanLabel, ver)
                 : QStringLiteral("%1 channel · %2 · up to date").arg(chanLabel, ver));

    const QVariantList managerCards{
        QVariantMap{{QStringLiteral("id"), QStringLiteral("updates")}, {QStringLiteral("glyph"), QStringLiteral("update")},
                    {QStringLiteral("name"), QStringLiteral("Updates")}, {QStringLiteral("desc"), updateDesc}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("health")}, {QStringLiteral("glyph"), QStringLiteral("health_and_safety")},
                    {QStringLiteral("name"), QStringLiteral("Health")}, {QStringLiteral("desc"), QStringLiteral("Run doctor health checks")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("credits")}, {QStringLiteral("glyph"), QStringLiteral("favorite")},
                    {QStringLiteral("name"), QStringLiteral("Credits")}, {QStringLiteral("desc"), QStringLiteral("Who made Atom, what it stands on")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("system")}, {QStringLiteral("glyph"), QStringLiteral("memory")},
                    {QStringLiteral("name"), QStringLiteral("System")}, {QStringLiteral("desc"), QStringLiteral("This machine, ready for a bug report")}},
    };

    m_doors = QVariantMap{
        // Flat top-level keys consumed by AtomDoorPage.qml & AtomFeaturesPage.qml
        {QStringLiteral("version"), ver},
        {QStringLiteral("updateState"), updateDesc},
        {QStringLiteral("healthState"), QStringLiteral("Run doctor health checks")},
        {QStringLiteral("manager"), QVariantMap{
            {QStringLiteral("id"), QStringLiteral("atom_manager")},
            {QStringLiteral("title"), QStringLiteral("Atom Manager")},
            {QStringLiteral("openLabel"), QStringLiteral("Open Atom Manager")},
            {QStringLiteral("shortcut"), QStringList{QStringLiteral("F1")}},
            {QStringLiteral("where"), QStringLiteral("the launcher")},
            {QStringLiteral("version"), ver},
            {QStringLiteral("available"), avail},
            {QStringLiteral("critical"), crit},
            {QStringLiteral("latest"), latest},
            {QStringLiteral("channel"), channel},
            {QStringLiteral("cards"), managerCards},
        }},
    };
}

QVariantList AtomBackend::features() const
{
    QVariantList list;
    for (const FeatureSpec &f : m_features) {
        const QString mode = m_edits.value(modePath(f.id), m_live.value(modePath(f.id), QStringLiteral("auto"))).toString();
        const bool effective = mode == QLatin1String("on") || (mode != QLatin1String("off") && f.autoOn);
        list.append(QVariantMap{
            {QStringLiteral("id"), f.id},
            {QStringLiteral("name"), f.name},
            {QStringLiteral("glyph"), f.glyph},
            {QStringLiteral("desc"), f.desc},
            {QStringLiteral("what"), f.desc},
            {QStringLiteral("found"), f.foundText},
            {QStringLiteral("detected"), f.found},
            {QStringLiteral("autoOn"), f.autoOn},
            {QStringLiteral("foundText"), f.foundText},
            {QStringLiteral("mode"), mode},
            {QStringLiteral("active"), effective},
            {QStringLiteral("effective"), effective},
            {QStringLiteral("settingsPage"), f.settingsPage},
            {QStringLiteral("isModule"), f.isModule},
        });
    }
    return list;
}

// Let Game Keeper tune a game, or not (`gamekeeper tune`, when the changes are applied: it waits for Steam to close)
void AtomBackend::tuneGame(const QString &appid, bool on)
{
    const QVariantList games = m_keeper.value(QStringLiteral("games")).toList();
    const bool now = std::any_of(games.cbegin(), games.cend(), [&appid](const QVariant &g) {
        const QVariantMap m = g.toMap();
        return m.value(QStringLiteral("appid")).toString() == appid && m.value(QStringLiteral("tuned")).toBool();
    });
    if (now == on) {
        m_tuning.remove(appid);
    } else {
        m_tuning.insert(appid, on);
    }
    recomputeDirty();
    Q_EMIT keeperChanged();
}

// {city (staged), showHolidays, systemCity, systemRegion}, what the two fields hold (cityField, regionField), and about the
// last text typed: cityState ("looking", "found", "unknown", "offline") with cityText (what was found, or asked for), and
// regionUnknown (the text no region goes by).
QVariantMap AtomBackend::place() const
{
    QVariantMap out = m_placeInfo;
    const QVariant city = valueOf(kCity);
    const QString holidays = valueOf(kHolidays).toString().toLower();
    const bool show = holidays != QLatin1String("none"), own = show && holidays != QLatin1String("auto");
    const QString state = m_placeInfo.value(QStringLiteral("cityState")).toString();
    const bool open = state == QLatin1String("looking") || state == QLatin1String("unknown");
    out.insert(QStringLiteral("city"), city);
    out.insert(QStringLiteral("cityField"), open ? m_placeInfo.value(QStringLiteral("cityText")) : city);
    out.insert(QStringLiteral("showHolidays"), show);
    out.insert(QStringLiteral("regionField"), m_placeInfo.value(QStringLiteral("regionUnknown"), own ? Holidays::nameOf(Holidays::regionOf(holidays)) : QString()));
    return out;
}

void AtomBackend::setCity(const QString &text)
{
    const int lookup = ++m_cityLookup;
    const auto say = [this](const QString &state, const QString &about) {
        m_placeInfo.insert(QStringLiteral("cityState"), state);
        m_placeInfo.insert(QStringLiteral("cityText"), about);
        Q_EMIT placeChanged();
    };
    const auto stage = [this, say](const QString &city, const QString &state, const QString &about) {
        set(kCity, city);
        say(state, about);
    };
    if (text.isEmpty()) {
        stage({}, {}, {});
        return;
    }
    say(QStringLiteral("looking"), text);
    auto *proc = new QProcess(this);
    const auto offline = [stage, text]() { stage(text, QStringLiteral("offline"), text); };
    connect(proc, &QProcess::errorOccurred, this, [this, proc, lookup, offline](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            proc->deleteLater();
            if (lookup == m_cityLookup) {
                offline();
            }
        }
    });
    connect(proc, &QProcess::finished, this, [this, proc, lookup, text, say, stage, offline](int code, QProcess::ExitStatus status) {
        proc->deleteLater();
        if (lookup != m_cityLookup) {
            return;
        }
        if (status != QProcess::NormalExit || code != 0) {
            offline();
            return;
        }
        const QJsonObject hit = QJsonDocument::fromJson(proc->readAllStandardOutput()).object();
        if (hit.isEmpty()) {
            say(QStringLiteral("unknown"), text);
        } else {
            stage(text, QStringLiteral("found"), hit.value(QStringLiteral("label")).toString());
        }
    });
    proc->start(QStringLiteral("python3"), {QDir(m_repoRoot).filePath(QStringLiteral("bin/weather.py")), QStringLiteral("find"), text});
}

void AtomBackend::setHolidays(const QString &text)
{
    const bool none = text == QLatin1String("none");
    const QString region = none ? text : Holidays::find(text);
    if (region.isEmpty() && !text.isEmpty()) {
        m_placeInfo.insert(QStringLiteral("regionUnknown"), text);
    } else {
        m_placeInfo.remove(QStringLiteral("regionUnknown"));
        set(kHolidays, text.isEmpty() ? QStringLiteral("auto") : region);
    }
    Q_EMIT placeChanged();
}

// What's at an address, before anything is kept: bin/agenda.py reads the calendar there and says its name, or what is wrong.
// The address goes in by standard input (it's a password to the calendar: every program sees an argument).
void AtomBackend::connectCalendar(const QString &address)
{
    const int asked = ++m_calendarAsked;
    if (address.trimmed().isEmpty()) {
        m_calendarLook.clear();
        Q_EMIT calendarsChanged();
        return;
    }
    m_calendarLook = {{QStringLiteral("looking"), true}, {QStringLiteral("text"), address}};
    Q_EMIT calendarsChanged();
    const auto wrong = [this, asked, address](const QString &why) {
        if (asked == m_calendarAsked) {
            m_calendarLook = {{QStringLiteral("error"), why}, {QStringLiteral("text"), address}};
            Q_EMIT calendarsChanged();
        }
    };
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [proc, wrong](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            proc->deleteLater();
            wrong(QStringLiteral("Python can't be started."));
        }
    });
    connect(proc, &QProcess::finished, this, [this, proc, asked, wrong]() {
        proc->deleteLater();
        const QVariantMap found = QJsonDocument::fromJson(proc->readAllStandardOutput()).object().toVariantMap();
        const QString id = found.value(QStringLiteral("id")).toString();
        if (id.isEmpty()) {
            wrong(found.value(QStringLiteral("error"), QStringLiteral("It can't be looked at right now.")).toString());
            return;
        }
        if (asked != m_calendarAsked) {
            return;
        }
        const bool have = std::any_of(m_stagedCalendars.cbegin(), m_stagedCalendars.cend(), [&id](const QVariant &c) {
            return c.toMap().value(QStringLiteral("id")).toString() == id;
        });
        if (have) {
            wrong(QStringLiteral("That one is on the list already."));
            return;
        }
        m_calendarAddresses.insert(id, found.value(QStringLiteral("url")).toString());
        m_calendarLook.clear();
        m_stagedCalendars.append(QVariantMap{
            {QStringLiteral("id"), id},
            {QStringLiteral("name"), found.value(QStringLiteral("name"))},
            {QStringLiteral("server"), found.value(QStringLiteral("server"))},
            {QStringLiteral("events"), found.value(QStringLiteral("events"))},
            {QStringLiteral("ok"), true},
            {QStringLiteral("fresh"), true},
        });
        recomputeDirty();
        Q_EMIT calendarsChanged();
    });
    proc->start(QStringLiteral("python3"), {QDir(m_repoRoot).filePath(QStringLiteral("bin/agenda.py")), QStringLiteral("look")});
    proc->write(address.toUtf8());
    proc->closeWriteChannel();
}

// A saved one is only marked, so it can be taken back until Apply (its address is hard to come by a second time).
void AtomBackend::removeCalendar(const QString &id, bool remove)
{
    for (qsizetype i = 0; i < m_stagedCalendars.size(); ++i) {
        QVariantMap c = m_stagedCalendars.at(i).toMap();
        if (c.value(QStringLiteral("id")).toString() != id) {
            continue;
        }
        if (m_calendarAddresses.remove(id)) {
            m_stagedCalendars.removeAt(i);
        } else {
            if (remove) {
                c.insert(QStringLiteral("gone"), true);
            } else {
                c.remove(QStringLiteral("gone"));
            }
            m_stagedCalendars[i] = c;
        }
        break;
    }
    recomputeDirty();
    Q_EMIT calendarsChanged();
}

void AtomBackend::recomputeDirty()
{
    const bool isDirty = !m_edits.isEmpty() || m_stagedCalendars != m_liveCalendars || !m_tuning.isEmpty();
    if (m_dirty != isDirty) {
        m_dirty = isDirty;
        Q_EMIT dirtyChanged();
    }
}

// Saved by rice.py, the one place that writes settings.json: under its lock, over the file as it is at that moment, and
// only what changed here. The rest is not this page's business (what is shown may not even be the saved value: the
// controller's mode held for now, for one). It does what the changes take, too. One command after the other; the first
// that fails ends it.
void AtomBackend::applyChanges()
{
    if (!m_dirty || m_busy) {
        return;
    }

    QList<Step> steps;
    if (!m_edits.isEmpty()) {
        QJsonObject patch;
        const QVariantMap edits = m_edits;
        for (auto it = edits.cbegin(); it != edits.cend(); ++it) {
            putAt(patch, it.key().split(QLatin1Char('.')), QJsonValue::fromVariant(it.value()));
        }
        const QString mode = edits.value(kPadMode).toString();
        steps.append({{QStringLiteral("settings"), QStringLiteral("patch")},
                      QJsonDocument(patch).toJson(QJsonDocument::Compact),
                      [this, edits, mode]() {
            m_live.insert(edits);
            dropSameEdits();            // (one changed again meanwhile is another still)
            if (!mode.isEmpty()) {      // (the daemon reads the file too: this ends a mode held for now)
                QDBusMessage msg = QDBusMessage::createMethodCall(
                    QStringLiteral("org.viviatech.AtomPad"), QStringLiteral("/Pad"),
                    QStringLiteral("org.viviatech.AtomPad"), QStringLiteral("Mode"));
                msg << mode;
                QDBusConnection::sessionBus().asyncCall(msg);
            }
        }});
    }
    if (m_stagedCalendars != m_liveCalendars) {
        QJsonArray add, remove;
        QVariantList left;
        for (const QVariant &v : std::as_const(m_stagedCalendars)) {
            QVariantMap c = v.toMap();
            const QString id = c.value(QStringLiteral("id")).toString();
            if (c.contains(QStringLiteral("gone"))) {
                remove.append(id);
                continue;
            }
            if (c.remove(QStringLiteral("fresh"))) {
                add.append(QJsonObject{{QStringLiteral("url"), m_calendarAddresses.value(id)},
                                       {QStringLiteral("name"), c.value(QStringLiteral("name")).toString()}});
            }
            left.append(c);
        }
        steps.append({{QStringLiteral("connect")},
                      QJsonDocument(QJsonObject{{QStringLiteral("add"), add}, {QStringLiteral("remove"), remove}}).toJson(QJsonDocument::Compact),
                      [this, left]() {
            m_liveCalendars = m_stagedCalendars = left;
            m_calendarAddresses.clear();
            refresh(QStringLiteral("bin/agenda.py"));
        }, QStringLiteral("bin/agenda.py")});
    }
    for (auto it = m_tuning.cbegin(); it != m_tuning.cend(); ++it) {
        const QString id = it.key();
        const bool last = std::next(it) == m_tuning.cend();
        steps.append({{QStringLiteral("tune"), id, it.value().toBool() ? QStringLiteral("on") : QStringLiteral("off")}, {}, [this, id, last]() {
            m_tuning.remove(id);
            if (last) {                 // (whether it's done or waits for Steam to close: its status says)
                QTimer::singleShot(0, this, &AtomBackend::reload);
            }
        }, QStringLiteral("bin/gamekeeper")});
    }
    ++m_probe;                          // (what a reload read before this is old now)
    m_busy = true;
    Q_EMIT busyChanged();
    runSteps(steps);
}

void AtomBackend::refresh(const QString &script) const
{
    QProcess proc;
    proc.setProgram(QStringLiteral("python3"));
    proc.setArguments({QDir(m_repoRoot).filePath(script), QStringLiteral("--force")});
    proc.setStandardOutputFile(QProcess::nullDevice());
    proc.startDetached();
}

void AtomBackend::runSteps(QList<Step> steps)
{
    if (steps.isEmpty()) {
        endApply({});
        return;
    }
    const Step step = steps.takeFirst();
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {     // (every other error also ends in finished())
            proc->deleteLater();
            endApply(proc->errorString());
        }
    });
    connect(proc, &QProcess::finished, this, [this, proc, step, steps](int code, QProcess::ExitStatus status) {
        proc->deleteLater();
        const bool ended = status == QProcess::NormalExit;
        if (ended && code == kSaved) {          // (saved, but something it takes couldn't be done: that's said)
            step.done();
        }
        if (!ended || code != 0) {
            const QStringList said = QString::fromUtf8(proc->readAllStandardError()).trimmed().split(QLatin1Char('\n'));
            endApply(said.last().isEmpty() ? QStringLiteral("%1 %2 failed").arg(step.script, step.args.join(QLatin1Char(' ')))
                                           : said.last());
            return;
        }
        step.done();
        runSteps(steps);
    });
    proc->start(QStringLiteral("python3"),
                QStringList{QDir(m_repoRoot).filePath(step.script)} + step.args);
    proc->write(step.input);
    proc->closeWriteChannel();
}

void AtomBackend::endApply(const QString &error)
{
    m_busy = false;
    recomputeDirty();
    Q_EMIT busyChanged();
    Q_EMIT valuesChanged();
    Q_EMIT keeperChanged();
    Q_EMIT placeChanged();
    Q_EMIT calendarsChanged();
    if (error.isEmpty()) {
        Q_EMIT applied();
    } else {
        Q_EMIT applyFailed(error);
    }
}

void AtomBackend::discardChanges()
{
    m_edits.clear();
    m_tuning.clear();
    ++m_cityLookup;
    for (const QString &k : {QStringLiteral("cityState"), QStringLiteral("cityText"), QStringLiteral("regionUnknown")}) {
        m_placeInfo.remove(k);
    }
    ++m_calendarAsked;
    m_stagedCalendars = m_liveCalendars;
    m_calendarAddresses.clear();
    m_calendarLook.clear();
    recomputeDirty();
    Q_EMIT valuesChanged();
    Q_EMIT calendarsChanged();
    Q_EMIT keeperChanged();
    Q_EMIT placeChanged();
}

void AtomBackend::openThemeDoor(const QString &tab)
{
    const QString target = tab.isEmpty() ? QStringLiteral("walls") : tab;
    const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
    const QString payload = QString::fromUtf8(QJsonDocument(QJsonObject{
        {QStringLiteral("tab"), target},
        {QStringLiteral("at"), nowSec},
    }).toJson(QJsonDocument::Compact));

    QDBusMessage post = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.plasmashell"),
        QStringLiteral("/Atom"),
        QStringLiteral("org.viviatech.Atom"),
        QStringLiteral("Post"));
    post << QStringLiteral("themeOpen") << payload;
    QDBusConnection::sessionBus().call(post, QDBus::NoBlock);

    QDBusMessage invoke = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/component/plasmashell"),
        QStringLiteral("org.kde.kglobalaccel.Component"),
        QStringLiteral("invokeShortcut"));
    invoke << QStringLiteral("activate application launcher");
    QDBusConnection::sessionBus().call(invoke, QDBus::NoBlock);
}

void AtomBackend::openManagerDoor(const QString &section)
{
    const QString target = section.isEmpty() ? QStringLiteral("updates") : section;
    const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
    const QString payload = QString::fromUtf8(QJsonDocument(QJsonObject{
        {QStringLiteral("sec"), target},
        {QStringLiteral("section"), target},
        {QStringLiteral("at"), nowSec},
    }).toJson(QJsonDocument::Compact));

    QDBusMessage post = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.plasmashell"),
        QStringLiteral("/Atom"),
        QStringLiteral("org.viviatech.Atom"),
        QStringLiteral("Post"));
    post << QStringLiteral("managerOpen") << payload;
    QDBusConnection::sessionBus().call(post, QDBus::NoBlock);

    QDBusMessage invoke = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/component/plasmashell"),
        QStringLiteral("org.kde.kglobalaccel.Component"),
        QStringLiteral("invokeShortcut"));
    invoke << QStringLiteral("activate application launcher");
    QDBusConnection::sessionBus().call(invoke, QDBus::NoBlock);
}
