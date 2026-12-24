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

QString normalizeFeatureMode(const QString &raw)
{
    const QString s = raw.trimmed().toLower();
    if (s == QLatin1String("on") || s == QLatin1String("1") || s == QLatin1String("true")) {
        return QStringLiteral("on");
    }
    if (s == QLatin1String("off") || s == QLatin1String("2") || s == QLatin1String("false")) {
        return QStringLiteral("off");
    }
    return QStringLiteral("auto");
}

int modeToIndex(const QString &mode)
{
    if (mode == QLatin1String("on")) return 1;
    if (mode == QLatin1String("off")) return 2;
    return 0;
}

// Game Keeper's options: QML key, settings.json "gamekeeper" key, default. atom/gamekeeper/options.py has the
// same keys and defaults (keep them in step); what is specific to a setup is opt-in (false).
struct KeeperOpt {
    const char *qml;
    const char *key;
    bool def;
};
const KeeperOpt kKeeperOpts[] = {
    {"notify", "notify", true},
    {"driverNotice", "driver_notice", true},
    {"cacheWatch", "cache_watch", true},
    {"protonAutoupdate", "proton_autoupdate", false},
    {"nvidiaCacheEnv", "nvidia_cache_env", false},
    {"performance", "performance", true},
    {"sessionLog", "session_log", true},
    {"fpsLog", "fps_log", false},
};

QString normalizePadMode(const QString &raw)
{
    const QString s = raw.trimmed().toLower();
    if (s == QLatin1String("desktop") || s == QLatin1String("1")) {
        return QStringLiteral("desktop");
    }
    if (s == QLatin1String("game") || s == QLatin1String("2")) {
        return QStringLiteral("game");
    }
    return QStringLiteral("auto");
}

QString padModeLabel(const QString &mode)
{
    if (mode == QLatin1String("desktop")) return QStringLiteral("Desktop");
    if (mode == QLatin1String("game")) return QStringLiteral("Game");
    return QStringLiteral("Automatic");
}

} // namespace

AtomBackend::AtomBackend(const QString &repoRoot, QObject *parent)
    : QObject(parent)
    , m_repoRoot(repoRoot)
{
    // Populate sensible defaults immediately so QML never renders empty on frame 1
    m_liveBattery = QVariantMap{
        {QStringLiteral("powerProfile"), true},
        {QStringLiteral("keyboardLights"), true},
        {QStringLiteral("laptopScreen"), true},
        {QStringLiteral("autoStart"), false},
        {QStringLiteral("autoOnUnplug"), false},
        {QStringLiteral("startMode"), QStringLiteral("manual")},
        {QStringLiteral("onNow"), false},
        {QStringLiteral("onBattery"), false},
        {QStringLiteral("hasBattery"), false},
        {QStringLiteral("summary"), QStringLiteral("On battery only · off now")},
    };
    m_stagedBattery = m_liveBattery;

    m_livePad = QVariantMap{
        {QStringLiteral("mode"), QStringLiteral("auto")},
        {QStringLiteral("speed"), 1700},
        {QStringLiteral("scroll"), 18},
        {QStringLiteral("deadzone"), 0.14},
        {QStringLiteral("oskAuto"), true},
        {QStringLiteral("oskPosition"), QStringLiteral("bottom")},
        {QStringLiteral("running"), false},
        {QStringLiteral("liveMode"), QStringLiteral("desktop")},
        {QStringLiteral("pads"), QVariantList{}},
        {QStringLiteral("padName"), QString()},
        {QStringLiteral("summary"), QStringLiteral("Automatic")},
    };
    m_stagedPad = m_livePad;

    for (const KeeperOpt &o : kKeeperOpts) {
        m_liveKeeper.insert(QString::fromLatin1(o.qml), o.def);
    }
    m_stagedKeeper = m_liveKeeper;

    m_livePlace = QVariantMap{{QStringLiteral("city"), QString()}, {QStringLiteral("holidays"), QString()}};
    m_stagedPlace = m_livePlace;

    ProbeData empty;
    empty.version = QStringLiteral("…");
    rebuildDoors(empty);

    reload();
}

AtomBackend::ProbeData AtomBackend::probeSync(const QString &repoRoot)
{
    ProbeData data;

    // 1. The settings as Atom reads them, the tiered module registry, capabilities and version
    const QString pyCode = QStringLiteral(
        "import json, sys; sys.path.insert(0, sys.argv[1]); "
        "import atom; from atom import calendars, caps, modules, place, util; "
        "print(json.dumps({"
        "'settings': util.settings(), "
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
        data.mergedSettings = obj.value(QStringLiteral("settings")).toObject();
        data.version = obj.value(QStringLiteral("version")).toString();
        data.capsFound = obj.value(QStringLiteral("found")).toObject().toVariantMap();
        data.place = obj.value(QStringLiteral("place")).toObject();
        data.calendars = obj.value(QStringLiteral("calendars")).toArray();
        data.nativeModules = obj.value(QStringLiteral("native")).toArray();
        data.optionalModules = obj.value(QStringLiteral("optional")).toArray();
    }

    // 2. Battery saver status
    const QString battScript = QDir(repoRoot).filePath(QStringLiteral("bin/battery-saver.py"));
    if (QFileInfo::exists(battScript)) {
        const QString out = runPython({battScript, QStringLiteral("status")}, 2000);
        if (!out.isEmpty()) {
            data.batteryStatus = QJsonDocument::fromJson(out.toUtf8()).object();
        }
    }

    // 3. Pad daemon status
    const QString padScript = QDir(repoRoot).filePath(QStringLiteral("bin/pad.py"));
    if (QFileInfo::exists(padScript)) {
        const QString out = runPython({padScript, QStringLiteral("status")}, 1500);
        if (!out.isEmpty()) {
            data.padStatus = QJsonDocument::fromJson(out.toUtf8()).object();
        }
    }

    // 4. Game Keeper's status (Proton builds, the games and whether it tunes them, last sessions)
    const QString keeperBin = QDir(repoRoot).filePath(QStringLiteral("bin/gamekeeper"));
    if (QFileInfo::exists(keeperBin)) {
        const QString out = runPython({keeperBin, QStringLiteral("status"), QStringLiteral("--json")}, 4000);
        if (!out.isEmpty()) {
            data.keeperStatus = QJsonDocument::fromJson(out.toUtf8()).object();
        }
    }

    // 5. Manager status cache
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
        if (probe == m_probe && !m_busy && !m_dirty) {      // (edits made meanwhile aren't thrown away)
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
    fs.liveMode = normalizeFeatureMode(mod.value(QStringLiteral("mode")).toString());
    fs.stagedMode = fs.liveMode;
    fs.settingsPage = mod.value(QStringLiteral("ui")).toObject().value(QStringLiteral("settings_page")).toString();
    fs.isModule = isModule;
    return fs;
}

// The options that change what you see (`look`) are the Theme page's: the page here has the others, by section.
AtomBackend::ModuleOptions AtomBackend::moduleOptionsOf(const QJsonObject &mod)
{
    ModuleOptions out;
    out.live = mod.value(QStringLiteral("config")).toObject().toVariantMap();
    out.staged = out.live;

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
    out.info = QVariantMap{
        {QStringLiteral("name"), mod.value(QStringLiteral("name")).toString()},
        {QStringLiteral("sections"), sections},
        {QStringLiteral("looks"), looks},
    };
    return out;
}

QVariantMap AtomBackend::modules() const
{
    QVariantMap out;
    for (auto it = m_modules.cbegin(); it != m_modules.cend(); ++it) {
        QVariantMap m = it->info;
        m.insert(QStringLiteral("config"), it->staged);
        out.insert(it.key(), m);
    }
    return out;
}

void AtomBackend::setModuleOption(const QString &id, const QString &key, const QVariant &value)
{
    const auto it = m_modules.find(id);
    if (it == m_modules.end() || !it->staged.contains(key) || it->staged.value(key) == value) {
        return;
    }
    it->staged.insert(key, value);
    recomputeDirty();
    Q_EMIT modulesChanged();
}

void AtomBackend::applyProbe(const ProbeData &data)
{
    const auto has = [&](const QString &cap) {
        return data.capsFound.value(cap, false).toBool();
    };

    // What can be on or off: Atom's native modules, then the optional ones and the user's own (atom/modules.py)
    m_features.clear();
    m_modules.clear();
    for (const QJsonValue &mv : data.nativeModules) {
        m_features.append(featureOf(mv.toObject(), false));
    }
    for (const QJsonValue &mv : data.optionalModules) {
        const QJsonObject mo = mv.toObject();
        const ModuleOptions opts = moduleOptionsOf(mo);
        FeatureSpec fs = featureOf(mo, true);
        if (!opts.info.value(QStringLiteral("sections")).toList().isEmpty()) {
            fs.settingsPage = QStringLiteral("module_") + fs.id;
        }
        m_features.append(fs);
        m_modules.insert(fs.id, opts);
    }

    // Battery saver staged/live options
    const QJsonObject battCfg = data.mergedSettings.value(QStringLiteral("battery_saver")).toObject();
    const bool autoStart = battCfg.value(QStringLiteral("auto_start")).toBool(false);
    const bool onNow = data.batteryStatus.value(QStringLiteral("on")).toBool(false);
    const bool onBatt = data.batteryStatus.value(QStringLiteral("battery")).toBool(false);
    m_liveBattery = QVariantMap{
        {QStringLiteral("powerProfile"), battCfg.value(QStringLiteral("power_profile")).toBool(true)},
        {QStringLiteral("keyboardLights"), battCfg.value(QStringLiteral("keyboard_lights")).toBool(true)},
        {QStringLiteral("laptopScreen"), battCfg.value(QStringLiteral("laptop_screen")).toBool(true)},
        {QStringLiteral("autoStart"), autoStart},
        {QStringLiteral("autoOnUnplug"), autoStart},
        {QStringLiteral("startMode"), autoStart ? QStringLiteral("unplug") : QStringLiteral("manual")},
        {QStringLiteral("onNow"), onNow},
        {QStringLiteral("onBattery"), onBatt},
        {QStringLiteral("hasBattery"), has(QStringLiteral("battery"))},
        {QStringLiteral("summary"), onNow ? QStringLiteral("On now")
                                          : (onBatt ? QStringLiteral("On battery · off now")
                                                    : QStringLiteral("On battery only · off now"))},
    };
    m_stagedBattery = m_liveBattery;

    // Controller (pad) staged/live options
    const QJsonObject padCfg = data.mergedSettings.value(QStringLiteral("pad")).toObject();
    QString mode = normalizePadMode(padCfg.value(QStringLiteral("mode")).toString(QStringLiteral("auto")));
    const bool padRunning = !data.padStatus.isEmpty();
    if (padRunning) {
        const QString forced = data.padStatus.value(QStringLiteral("forced")).toString();
        mode = forced.isEmpty() ? QStringLiteral("auto") : normalizePadMode(forced);
    }
    QVariantList padList;
    QString padName;
    for (const auto values = data.padStatus.value(QStringLiteral("pads")).toArray(); const QJsonValue &pv : values) {
        const QJsonObject po = pv.toObject();
        const QString nm = po.value(QStringLiteral("name")).toString();
        if (padName.isEmpty()) {
            padName = nm;
        }
        padList.append(QVariantMap{
            {QStringLiteral("name"), nm},
            {QStringLiteral("path"), po.value(QStringLiteral("path")).toString()},
            {QStringLiteral("grabbed"), po.value(QStringLiteral("grabbed")).toBool()},
        });
    }
    const QString oskPos = (padCfg.value(QStringLiteral("osk_position")).toString() == QLatin1String("top"))
        ? QStringLiteral("top")
        : QStringLiteral("bottom");
    const QString padSummary = padName.isEmpty()
        ? QStringLiteral("%1 · no controller").arg(padModeLabel(mode))
        : QStringLiteral("%1 · %2").arg(padModeLabel(mode), padName);

    m_livePad = QVariantMap{
        {QStringLiteral("mode"), mode},
        {QStringLiteral("speed"), qBound(600, padCfg.value(QStringLiteral("speed")).toInt(1700), 3000)},
        {QStringLiteral("scroll"), qBound(6, padCfg.value(QStringLiteral("scroll")).toInt(18), 40)},
        {QStringLiteral("deadzone"), qBound(0.05, padCfg.value(QStringLiteral("deadzone")).toDouble(0.14), 0.30)},
        {QStringLiteral("oskAuto"), padCfg.value(QStringLiteral("osk_auto")).toBool(true)},
        {QStringLiteral("oskPosition"), oskPos},
        {QStringLiteral("running"), padRunning},
        {QStringLiteral("liveMode"), data.padStatus.value(QStringLiteral("mode")).toString(QStringLiteral("desktop"))},
        {QStringLiteral("pads"), padList},
        {QStringLiteral("padName"), padName},
        {QStringLiteral("summary"), padSummary},
    };
    m_stagedPad = m_livePad;

    // Game Keeper: options + status
    const QJsonObject keeperCfg = data.mergedSettings.value(QStringLiteral("gamekeeper")).toObject();
    m_liveKeeper.clear();
    for (const KeeperOpt &o : kKeeperOpts) {
        m_liveKeeper.insert(QString::fromLatin1(o.qml), keeperCfg.value(QString::fromLatin1(o.key)).toBool(o.def));
    }
    const QJsonObject ks = data.keeperStatus;
    m_liveKeeper.insert(QStringLiteral("steam"), ks.value(QStringLiteral("steam")).toBool(false));
    m_liveKeeper.insert(QStringLiteral("nvidia"), ks.value(QStringLiteral("nvidia")).toBool(false));
    m_liveKeeper.insert(QStringLiteral("driver"), ks.value(QStringLiteral("driver")).toString());
    m_liveKeeper.insert(QStringLiteral("lastCheck"), ks.value(QStringLiteral("lastCheck")).toString());
    m_liveKeeper.insert(QStringLiteral("proton"), ks.value(QStringLiteral("proton")).toArray().toVariantList());
    m_liveKeeper.insert(QStringLiteral("games"), ks.value(QStringLiteral("games")).toArray().toVariantList());
    m_liveKeeper.insert(QStringLiteral("nearLimit"), ks.value(QStringLiteral("nearLimit")).toArray().toVariantList());
    m_stagedKeeper = m_liveKeeper;

    // The weather's city and whose holidays
    QString holidays = data.mergedSettings.value(QStringLiteral("calendar")).toObject().value(QStringLiteral("holidays")).toString().toLower();
    if (holidays == QLatin1String("auto")) {
        holidays.clear();
    } else if (holidays != QLatin1String("none")) {
        holidays = Holidays::regionOf(holidays);
    }
    m_livePlace = QVariantMap{
        {QStringLiteral("city"), data.mergedSettings.value(QStringLiteral("weather")).toObject().value(QStringLiteral("city")).toString()},
        {QStringLiteral("holidays"), holidays},
    };
    m_stagedPlace = m_livePlace;
    m_placeInfo = QVariantMap{
        {QStringLiteral("systemCity"), data.place.value(QStringLiteral("city")).toString()},
        {QStringLiteral("systemRegion"), Holidays::nameOf(Holidays::regionOf(data.place.value(QStringLiteral("country")).toString()))},
    };

    m_liveCalendars = data.calendars.toVariantList();
    m_stagedCalendars = m_liveCalendars;
    m_calendarAddresses.clear();
    m_calendarLook.clear();
    ++m_calendarAsked;

    rebuildDoors(data);
    recomputeDirty();

    Q_EMIT calendarsChanged();
    Q_EMIT featuresChanged();
    Q_EMIT batteryChanged();
    Q_EMIT padChanged();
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
    const QString channel = data.mergedSettings.value(QStringLiteral("updates")).toObject()
        .value(QStringLiteral("channel")).toString(QStringLiteral("alpha"));   // (atom/version.py default_channel())
    // checked, and nothing at all on the channel (a closed one, while Atom is alpha-only)
    const bool emptyChannel = data.managerStatus.value(QStringLiteral("checked")).toDouble(0) > 0
        && data.managerStatus.value(QStringLiteral("latest")).toString().isEmpty()
        && data.managerStatus.value(QStringLiteral("mode")).toString() != QLatin1String("developer");
    QString chanLabel = channel;
    if (!chanLabel.isEmpty()) chanLabel[0] = chanLabel[0].toUpper();

    const QString updateDesc = crit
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
        const bool effective = (f.stagedMode == QLatin1String("on"))
            || (f.stagedMode == QLatin1String("auto") && f.autoOn);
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
            {QStringLiteral("mode"), f.stagedMode},
            {QStringLiteral("modeIndex"), modeToIndex(f.stagedMode)},
            {QStringLiteral("active"), effective},
            {QStringLiteral("effective"), effective},
            {QStringLiteral("settingsPage"), f.settingsPage},
            {QStringLiteral("isModule"), f.isModule},
        });
    }
    return list;
}

void AtomBackend::setFeatureMode(const QString &id, const QString &mode)
{
    const QString norm = normalizeFeatureMode(mode);
    for (FeatureSpec &f : m_features) {
        if (f.id == id) {
            if (f.stagedMode == norm) {
                return;
            }
            f.stagedMode = norm;
            recomputeDirty();
            Q_EMIT featuresChanged();
            return;
        }
    }
}

void AtomBackend::setBatteryOption(const QString &key, const QVariant &value)
{
    if (key == QLatin1String("powerProfile")
        || key == QLatin1String("keyboardLights")
        || key == QLatin1String("laptopScreen")) {
        const bool b = value.toBool();
        if (m_stagedBattery.value(key).toBool() == b) {
            return;
        }
        m_stagedBattery.insert(key, b);
    } else if (key == QLatin1String("autoStart") || key == QLatin1String("autoOnUnplug")) {
        const bool b = value.toBool();
        if (m_stagedBattery.value(QStringLiteral("autoStart")).toBool() == b) {
            return;
        }
        m_stagedBattery.insert(QStringLiteral("autoStart"), b);
        m_stagedBattery.insert(QStringLiteral("autoOnUnplug"), b);
        m_stagedBattery.insert(QStringLiteral("startMode"), b ? QStringLiteral("unplug") : QStringLiteral("manual"));
    } else if (key == QLatin1String("startMode")) {
        const QString s = value.toString().trimmed().toLower();
        const bool b = (s == QLatin1String("unplug") || s == QLatin1String("1") || s == QLatin1String("true"));
        if (m_stagedBattery.value(QStringLiteral("autoStart")).toBool() == b) {
            return;
        }
        m_stagedBattery.insert(QStringLiteral("autoStart"), b);
        m_stagedBattery.insert(QStringLiteral("autoOnUnplug"), b);
        m_stagedBattery.insert(QStringLiteral("startMode"), b ? QStringLiteral("unplug") : QStringLiteral("manual"));
    } else {
        return;
    }

    recomputeDirty();
    Q_EMIT batteryChanged();
}

void AtomBackend::setPadOption(const QString &key, const QVariant &value)
{
    if (key == QLatin1String("mode")) {
        const QString m = normalizePadMode(value.toString());
        if (m_stagedPad.value(QStringLiteral("mode")).toString() == m) {
            return;
        }
        m_stagedPad.insert(QStringLiteral("mode"), m);
    } else if (key == QLatin1String("speed")) {
        const int v = qBound(600, static_cast<int>(std::lround(value.toDouble())), 3000);
        if (m_stagedPad.value(QStringLiteral("speed")).toInt() == v) {
            return;
        }
        m_stagedPad.insert(QStringLiteral("speed"), v);
    } else if (key == QLatin1String("scroll")) {
        const int v = qBound(6, static_cast<int>(std::lround(value.toDouble())), 40);
        if (m_stagedPad.value(QStringLiteral("scroll")).toInt() == v) {
            return;
        }
        m_stagedPad.insert(QStringLiteral("scroll"), v);
    } else if (key == QLatin1String("deadzone")) {
        const double v = qBound(0.05, std::round(value.toDouble() * 100.0) / 100.0, 0.30);
        if (std::abs(m_stagedPad.value(QStringLiteral("deadzone")).toDouble() - v) < 0.001) {
            return;
        }
        m_stagedPad.insert(QStringLiteral("deadzone"), v);
    } else if (key == QLatin1String("oskAuto")) {
        const bool b = value.toBool();
        if (m_stagedPad.value(QStringLiteral("oskAuto")).toBool() == b) {
            return;
        }
        m_stagedPad.insert(QStringLiteral("oskAuto"), b);
    } else if (key == QLatin1String("oskPosition")) {
        const QString s = value.toString().trimmed().toLower();
        const QString pos = (s == QLatin1String("top") || s == QLatin1String("1"))
            ? QStringLiteral("top")
            : QStringLiteral("bottom");
        if (m_stagedPad.value(QStringLiteral("oskPosition")).toString() == pos) {
            return;
        }
        m_stagedPad.insert(QStringLiteral("oskPosition"), pos);
    } else {
        return;
    }

    recomputeDirty();
    Q_EMIT padChanged();
}

void AtomBackend::setKeeperOption(const QString &key, bool value)
{
    if (!m_stagedKeeper.contains(key) || m_stagedKeeper.value(key).toBool() == value) {
        return;
    }
    m_stagedKeeper.insert(key, value);
    recomputeDirty();
    Q_EMIT keeperChanged();
}

// Let Game Keeper tune a game, or not (`gamekeeper tune`, when the changes are applied: it waits for Steam to close)
void AtomBackend::tuneGame(const QString &appid, bool on)
{
    const QVariantList games = m_liveKeeper.value(QStringLiteral("games")).toList();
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
    const QVariant city = m_stagedPlace.value(QStringLiteral("city"));
    const QString holidays = m_stagedPlace.value(QStringLiteral("holidays")).toString();
    const bool show = holidays != QLatin1String("none");
    const QString state = m_placeInfo.value(QStringLiteral("cityState")).toString();
    const bool open = state == QLatin1String("looking") || state == QLatin1String("unknown");
    out.insert(QStringLiteral("city"), city);
    out.insert(QStringLiteral("cityField"), open ? m_placeInfo.value(QStringLiteral("cityText")) : city);
    out.insert(QStringLiteral("showHolidays"), show);
    out.insert(QStringLiteral("regionField"), m_placeInfo.value(QStringLiteral("regionUnknown"), show ? Holidays::nameOf(holidays) : QString()));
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
        m_stagedPlace.insert(QStringLiteral("city"), city);
        recomputeDirty();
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
        m_stagedPlace.insert(QStringLiteral("holidays"), region);
        recomputeDirty();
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
    bool isDirty = m_stagedCalendars != m_liveCalendars;
    for (const FeatureSpec &f : std::as_const(m_features)) {
        if (f.stagedMode != f.liveMode) {
            isDirty = true;
            break;
        }
    }
    if (!isDirty) {
        for (const QString &k : {QStringLiteral("powerProfile"), QStringLiteral("keyboardLights"),
                                 QStringLiteral("laptopScreen"), QStringLiteral("autoStart")}) {
            if (m_stagedBattery.value(k) != m_liveBattery.value(k)) {
                isDirty = true;
                break;
            }
        }
    }
    if (!isDirty) {
        for (const QString &k : {QStringLiteral("mode"), QStringLiteral("speed"), QStringLiteral("scroll"),
                                 QStringLiteral("oskAuto"), QStringLiteral("oskPosition")}) {
            if (m_stagedPad.value(k) != m_livePad.value(k)) {
                isDirty = true;
                break;
            }
        }
        if (std::abs(m_stagedPad.value(QStringLiteral("deadzone")).toDouble()
                     - m_livePad.value(QStringLiteral("deadzone")).toDouble()) >= 0.001) {
            isDirty = true;
        }
    }
    if (!isDirty) {
        for (const KeeperOpt &o : kKeeperOpts) {
            const QString k = QString::fromLatin1(o.qml);
            if (m_stagedKeeper.value(k).toBool() != m_liveKeeper.value(k).toBool()) {
                isDirty = true;
                break;
            }
        }
    }

    if (!isDirty) {
        isDirty = !m_tuning.isEmpty();
    }
    if (!isDirty) {
        isDirty = m_stagedPlace != m_livePlace;
    }
    if (!isDirty) {
        isDirty = std::any_of(m_modules.cbegin(), m_modules.cend(), [](const ModuleOptions &m) { return m.staged != m.live; });
    }

    if (m_dirty != isDirty) {
        m_dirty = isDirty;
        Q_EMIT dirtyChanged();
    }
}

// Saved by rice.py, the one place that writes settings.json: under its lock, over the file as it is at that moment, and
// only the keys that changed here. The others are not this page's business (what is shown may not even be the saved
// value: the controller's mode held for now, for one). One command after the other; the first that fails ends it.
void AtomBackend::applyChanges()
{
    if (!m_dirty || m_busy) {
        return;
    }

    const auto keep = [](const QVariant &v) { return QJsonValue::fromVariant(v); };
    const auto changed = [&keep](const QVariantMap &live, const QVariantMap &staged,
                                 std::initializer_list<std::pair<const char *, const char *>> keys) {
        QJsonObject out;
        for (const auto &[qml, key] : keys) {
            const QString k = QString::fromLatin1(qml);
            if (staged.value(k) != live.value(k)) {
                out.insert(QString::fromLatin1(key), keep(staged.value(k)));
            }
        }
        return out;
    };

    QJsonObject patch;
    const auto section = [&patch](const char *name, const QJsonObject &o) {
        if (!o.isEmpty()) {
            patch.insert(QString::fromLatin1(name), o);
        }
    };
    section("battery_saver", changed(m_liveBattery, m_stagedBattery,
                                     {{"powerProfile", "power_profile"}, {"keyboardLights", "keyboard_lights"},
                                      {"laptopScreen", "laptop_screen"}, {"autoStart", "auto_start"}}));
    const QJsonObject pad = changed(m_livePad, m_stagedPad,
                                    {{"mode", "mode"}, {"speed", "speed"}, {"scroll", "scroll"}, {"deadzone", "deadzone"},
                                     {"oskAuto", "osk_auto"}, {"oskPosition", "osk_position"}});
    section("pad", pad);
    // Game Keeper: an option back at its default leaves the file (null), so a default changed later reaches everyone
    // who never touched it
    QJsonObject keeper;
    for (const KeeperOpt &o : kKeeperOpts) {
        const QString k = QString::fromLatin1(o.qml);
        const bool v = m_stagedKeeper.value(k, o.def).toBool();
        if (v != m_liveKeeper.value(k, o.def).toBool()) {
            keeper.insert(QString::fromLatin1(o.key), v == o.def ? QJsonValue(QJsonValue::Null) : QJsonValue(v));
        }
    }
    section("gamekeeper", keeper);
    // The place: nothing of one's own leaves the file too (null), so it follows the system
    const auto placeSection = [&](const char *name, const QString &key) {
        const QString v = m_stagedPlace.value(key).toString();
        if (v != m_livePlace.value(key).toString()) {
            section(name, {{key, v.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(v)}});
        }
    };
    placeSection("weather", QStringLiteral("city"));
    placeSection("calendar", QStringLiteral("holidays"));

    QList<Step> steps;
    if (!patch.isEmpty()) {
        const QVariantMap battery = m_stagedBattery, padNow = m_stagedPad, keeperNow = m_stagedKeeper, placeNow = m_stagedPlace;
        const QString mode = pad.value(QStringLiteral("mode")).toString();
        const bool runKeeper = !keeper.isEmpty() && m_stagedKeeper.value(QStringLiteral("steam")).toBool();
        steps.append({{QStringLiteral("settings"), QStringLiteral("patch")},
                      QJsonDocument(patch).toJson(QJsonDocument::Compact),
                      [this, battery, padNow, keeperNow, placeNow, mode, runKeeper]() {
            // (the desk and the calendar show what these write, as soon as it's there)
            const bool moved = placeNow.value(QStringLiteral("city")) != m_livePlace.value(QStringLiteral("city"));
            if (moved) {
                refresh(QStringLiteral("bin/weather.py"));
            }
            if (placeNow != m_livePlace) {      // (the city counts too: Lisbon has a holiday of its own)
                refresh(QStringLiteral("bin/agenda.py"));
            }
            m_livePlace = placeNow;
            m_liveBattery = battery;
            m_livePad = padNow;
            m_liveKeeper = keeperNow;
            if (!mode.isEmpty()) {      // (the daemon reads the file too: this ends a mode held for now)
                QDBusMessage msg = QDBusMessage::createMethodCall(
                    QStringLiteral("org.viviatech.AtomPad"), QStringLiteral("/Pad"),
                    QStringLiteral("org.viviatech.AtomPad"), QStringLiteral("Mode"));
                msg << mode;
                QDBusConnection::sessionBus().asyncCall(msg);
            }
            if (runKeeper) {            // (it acts on its options when its watcher runs: run it now)
                QProcess::startDetached(QStringLiteral("systemctl"),
                                        {QStringLiteral("--user"), QStringLiteral("start"), QStringLiteral("--no-block"),
                                         QStringLiteral("atom-plasma-gamekeeper.service")});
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
    // a module's options before its mode: one that starts here starts with them
    for (auto it = m_modules.cbegin(); it != m_modules.cend(); ++it) {
        QStringList values;
        for (auto v = it->staged.cbegin(); v != it->staged.cend(); ++v) {
            if (v.value() != it->live.value(v.key())) {
                values << v.key() << v.value().toString();
            }
        }
        if (!values.isEmpty()) {
            const QString id = it.key();
            const QVariantMap now = it->staged;
            steps.append({QStringList{QStringLiteral("modules"), QStringLiteral("set"), id} + values, {}, [this, id, now]() {
                if (m_modules.contains(id)) {
                    m_modules[id].live = now;
                }
            }});
        }
    }
    for (const FeatureSpec &f : std::as_const(m_features)) {
        if (f.stagedMode == f.liveMode) {
            continue;
        }
        const QString id = f.id, mode = f.stagedMode;
        steps.append({{QStringLiteral("modules"), QStringLiteral("mode"), id, mode}, {}, [this, id, mode]() {
            for (FeatureSpec &g : m_features) {
                if (g.id == id) {
                    g.liveMode = mode;
                }
            }
        }});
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
        if (status != QProcess::NormalExit || code != 0) {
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
    Q_EMIT featuresChanged();
    Q_EMIT batteryChanged();
    Q_EMIT padChanged();
    Q_EMIT keeperChanged();
    Q_EMIT placeChanged();
    Q_EMIT calendarsChanged();
    Q_EMIT modulesChanged();
    if (error.isEmpty()) {
        Q_EMIT applied();
    } else {
        Q_EMIT applyFailed(error);
    }
}

void AtomBackend::discardChanges()
{
    for (FeatureSpec &f : m_features) {
        f.stagedMode = f.liveMode;
    }
    m_stagedBattery = m_liveBattery;
    m_stagedPad = m_livePad;
    m_stagedKeeper = m_liveKeeper;
    m_tuning.clear();
    ++m_cityLookup;
    m_stagedPlace = m_livePlace;
    for (const QString &k : {QStringLiteral("cityState"), QStringLiteral("cityText"), QStringLiteral("regionUnknown")}) {
        m_placeInfo.remove(k);
    }
    ++m_calendarAsked;
    m_stagedCalendars = m_liveCalendars;
    m_calendarAddresses.clear();
    m_calendarLook.clear();
    for (ModuleOptions &m : m_modules) {
        m.staged = m.live;
    }
    recomputeDirty();
    Q_EMIT calendarsChanged();
    Q_EMIT featuresChanged();
    Q_EMIT batteryChanged();
    Q_EMIT padChanged();
    Q_EMIT keeperChanged();
    Q_EMIT placeChanged();
    Q_EMIT modulesChanged();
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
