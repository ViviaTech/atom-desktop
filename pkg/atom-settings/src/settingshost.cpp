#include "settingshost.h"

#include "skintheme.h"
#include "urlinterceptor.h"
#include "valuereaders.h"

#include <KConfig>
#include <KConfigGroup>
#include <KQuickConfigModuleLoader>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QMetaObject>
#include <QProcess>
#include <QQmlListReference>
#include <QQmlProperty>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QTimer>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>

namespace {

struct CategoryMeta {
    QString id;
    QString name;
    QString parent;
    QString icon;
    int weight = 100;
};

QString groupGlyphFor(const QString &categoryId)
{
    static const QHash<QString, QString> map{
        {QStringLiteral("input-devices"), QStringLiteral("keyboard")},
        {QStringLiteral("hardware"), QStringLiteral("devices")},
        {QStringLiteral("network"), QStringLiteral("wifi")},
        {QStringLiteral("appearance"), QStringLiteral("palette")},
        {QStringLiteral("applications"), QStringLiteral("select_window")},
        {QStringLiteral("workspace"), QStringLiteral("space_dashboard")},
        {QStringLiteral("personalization"), QStringLiteral("person")},
        {QStringLiteral("security-privacy"), QStringLiteral("shield_lock")},
        {QStringLiteral("regionalsettings"), QStringLiteral("language")},
        {QStringLiteral("system-administration"), QStringLiteral("settings")},
    };
    return map.value(categoryId, QStringLiteral("tune"));
}

bool isHiddenKcm(const QString &id)
{
    static const QSet<QString> hidden{
        QStringLiteral("kcm_lookandfeel"),
        QStringLiteral("kcm_colors"),
        QStringLiteral("kcm_desktoptheme"),
        QStringLiteral("kcm_wallpaper"),
        QStringLiteral("kcm_splashscreen"),
        QStringLiteral("kcm_plymouth"),
        QStringLiteral("kcm_landingpage"),
        QStringLiteral("kcm_mobile_power"),
        QStringLiteral("kcm_cellular_network"),
        QStringLiteral("kcm_mobile_wired"),
        QStringLiteral("kcm_mobile_hotspot"),
        QStringLiteral("kcm_mobile_wifi"),
    };
    return hidden.contains(id) || id.startsWith(QLatin1String("kcm_mobile_"));
}

// What most people open Settings for: first in their group, before KDE's own order (one a Plasma release renames or drops
// only loses its place)
const QStringList &firstPages()
{
    static const QStringList first{
        QStringLiteral("kcm_kscreen"), QStringLiteral("kcm_pulseaudio"), QStringLiteral("kcm_mouse"), QStringLiteral("kcm_keyboard"),
        QStringLiteral("kcm_bluetooth"), QStringLiteral("kcm_networkmanagement"), QStringLiteral("kcm_fonts"), QStringLiteral("kcm_cursortheme"),
        QStringLiteral("kcm_notifications"), QStringLiteral("kcm_componentchooser"), QStringLiteral("kcm_screenlocker"),
        QStringLiteral("kcm_regionandlang"), QStringLiteral("kcm_powerdevilprofilesconfig"), QStringLiteral("kcm_users"),
        QStringLiteral("kcm_autostart"),
    };
    return first;
}

int firstRank(const QString &id)
{
    const int i = firstPages().indexOf(id);
    return i < 0 ? int(firstPages().size()) : i;
}

// The pages opened last, newest first, for the start page
QString recentFile()
{
    return QDir(QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation)).filePath(QStringLiteral("atom-settings/recent.json"));
}

QVariantMap makeAtomPage(const QString &id, const QString &name, const QString &glyph, const QString &desc, bool door,
                         bool custom, int weight, const QString &keys)
{
    return QVariantMap{
        {QStringLiteral("id"), id},
        {QStringLiteral("name"), name},
        {QStringLiteral("desc"), desc},
        {QStringLiteral("icon"), QString()},
        {QStringLiteral("glyph"), glyph},
        {QStringLiteral("cat"), QStringLiteral("atom")},
        {QStringLiteral("catName"), QString()},
        {QStringLiteral("subCat"), QStringLiteral("atom")},
        {QStringLiteral("subCatName"), QString()},
        {QStringLiteral("catWeight"), 0},
        {QStringLiteral("weight"), weight},
        {QStringLiteral("keys"), keys},
        {QStringLiteral("group"), QStringLiteral("atom")},
        {QStringLiteral("groupName"), QStringLiteral("Atom")},
        {QStringLiteral("ext"), false},
        {QStringLiteral("custom"), custom},
        {QStringLiteral("door"), door},
        {QStringLiteral("kind"), door ? QStringLiteral("door") : QStringLiteral("custom")},
    };
}

// The module.json files Atom reads (atom/modules.py discover(): the repo's, then the user's own, which can't take the place
// of one with the same id). One that can't be used is left out here as there, and `rice.py doctor` says why.
QList<QJsonObject> moduleManifests(const QString &repoRoot)
{
    QMap<QString, QJsonObject> byId;
    for (const QString &dir : {QDir(repoRoot).filePath(QStringLiteral("modules")),
                               QDir::home().filePath(QStringLiteral(".config/atom-plasma/modules"))}) {
        const auto folders = QDir(dir).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const QFileInfo &folder : folders) {
            QFile f(QDir(folder.filePath()).filePath(QStringLiteral("module.json")));
            if (!f.open(QIODevice::ReadOnly)) {
                continue;
            }
            QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
            if (o.isEmpty()) {
                continue;
            }
            const QString id = o.value(QStringLiteral("id")).toString(folder.fileName()).trimmed().toLower();
            if (byId.contains(id)) {
                continue;
            }
            o.insert(QStringLiteral("id"), id);
            byId.insert(id, o);
        }
    }
    QList<QJsonObject> out = byId.values();
    std::stable_sort(out.begin(), out.end(), [](const QJsonObject &a, const QJsonObject &b) {
        return a.value(QStringLiteral("order")).toInt(100) < b.value(QStringLiteral("order")).toInt(100);
    });
    return out;
}

QString extractIconName(QObject *actionObj)
{
    if (!actionObj) {
        return {};
    }
    const QVariant iconVar = actionObj->property("icon");
    if (iconVar.isValid()) {
        // Qt Quick Controls Action.icon is a QQuickIcon gadget; read its name via metaobject or QVariantMap
        if (iconVar.canConvert<QVariantMap>()) {
            const QString n = iconVar.toMap().value(QStringLiteral("name")).toString();
            if (!n.isEmpty()) {
                return n;
            }
        }
        const QMetaType mt = iconVar.metaType();
        if (const QMetaObject *mo = mt.metaObject()) {
            const int idx = mo->indexOfProperty("name");
            if (idx >= 0) {
                const QVariant n = mo->property(idx).readOnGadget(iconVar.constData());
                if (!n.toString().isEmpty()) {
                    return n.toString();
                }
            }
        }
    }
    const QString iconName = actionObj->property("iconName").toString();
    return iconName;
}

} // namespace

SettingsHost::SettingsHost(std::shared_ptr<QQmlEngine> engine,
                           UrlInterceptor *interceptor,
                           SkinTheme *skinTheme,
                           const Options &opts,
                           QObject *parent)
    : QObject(parent)
    , m_engine(std::move(engine))
    , m_interceptor(interceptor)
    , m_skinTheme(skinTheme)
    , m_repoRoot(opts.repoRoot)
    , m_initialPage(opts.initialPage)
    , m_initialGroup(opts.initialGroup)
    , m_initialSearch(opts.initialSearch)
    , m_argsPage(opts.initialArgs.isEmpty() ? QString() : opts.initialPage)
    , m_args(opts.initialArgs)
    , m_grabMode(opts.grabMode)
    , m_noSkin(opts.noSkin)
{
    discoverMetadata();
    buildSearchIndex();
    refreshValues();
}

SettingsHost::~SettingsHost()
{
    prepareQuit();
}

QStringList SettingsHost::recentPages() const
{
    if (!m_recentRead) {
        m_recentRead = true;
        QFile f(recentFile());
        if (f.open(QIODevice::ReadOnly)) {
            for (const QJsonArray list = QJsonDocument::fromJson(f.readAll()).array(); const QJsonValue &v : list) {
                m_recent.append(v.toString());
            }
        }
    }
    return m_recent;
}

void SettingsHost::pageOpened(const QString &pageId)
{
    QStringList now = recentPages();
    if (m_grabMode || pageId.isEmpty() || (!now.isEmpty() && now.first() == pageId)) {
        return;
    }
    now.removeAll(pageId);
    now.prepend(pageId);
    m_recent = now.mid(0, 16);
    QDir().mkpath(QFileInfo(recentFile()).path());
    QSaveFile f(recentFile());
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(QJsonArray::fromStringList(m_recent)).toJson(QJsonDocument::Compact));
        f.commit();
    }
    Q_EMIT recentPagesChanged();
}

void SettingsHost::discoverMetadata()
{
    m_groups.clear();
    m_pagesById.clear();
    m_qmlPlugins.clear();

    // 1. Discover KDE System Settings category tree from /usr/share/systemsettings/categories/*.desktop
    QHash<QString, CategoryMeta> categories;
    const QDir catDir(QStringLiteral("/usr/share/systemsettings/categories"));
    if (catDir.exists()) {
        for (const auto entries = catDir.entryInfoList({QStringLiteral("*.desktop")}, QDir::Files); const QFileInfo &fi : entries) {
            KConfig cfg(fi.absoluteFilePath(), KConfig::SimpleConfig);
            const KConfigGroup de(&cfg, QStringLiteral("Desktop Entry"));
            const QString catId = de.readEntry(QStringLiteral("X-KDE-System-Settings-Category"), QString());
            if (catId.isEmpty() || catId == QLatin1String("rootcategory")) {
                continue;
            }
            CategoryMeta cm;
            cm.id = catId;
            cm.name = de.readEntry(QStringLiteral("Name"), catId);
            cm.parent = de.readEntry(QStringLiteral("X-KDE-System-Settings-Parent-Category"), QString());
            cm.icon = de.readEntry(QStringLiteral("Icon"), QString());
            cm.weight = de.readEntry(QStringLiteral("X-KDE-Weight"), 100);
            categories.insert(catId, cm);
        }
    }

    auto rootCategoryOf = [&categories](const QString &catId) -> QString {
        QString cur = catId;
        QSet<QString> seen;
        while (!cur.isEmpty() && categories.contains(cur) && !seen.contains(cur)) {
            seen.insert(cur);
            const QString parent = categories.value(cur).parent;
            if (parent.isEmpty() || parent == QLatin1String("rootcategory")) {
                return cur;
            }
            cur = parent;
        }
        return cur;
    };

    // 2. Discover QML and Widgets KCM plugins at runtime
    struct RawModule {
        QString id;
        QString name;
        QString desc;
        QString icon;
        QString cat;
        QString keys;
        int weight = 100;
        bool isWidgets = false;
        KPluginMetaData meta;
    };

    QList<RawModule> modules;
    QSet<QString> seenIds;

    auto scanDir = [&](const QString &pluginDir, bool isWidgets) {
        const auto found = KPluginMetaData::findPlugins(pluginDir);
        for (const KPluginMetaData &md : found) {
            const QString id = md.pluginId();
            if (id.isEmpty() || isHiddenKcm(id) || seenIds.contains(id)) {
                continue;
            }
            seenIds.insert(id);

            RawModule rm;
            rm.id = id;
            rm.name = md.name().isEmpty() ? id : md.name();
            rm.desc = md.description();
            rm.icon = md.iconName();
            rm.cat = md.value(QStringLiteral("X-KDE-System-Settings-Parent-Category"));
            rm.weight = md.value(QStringLiteral("X-KDE-Weight"), 100);
            rm.keys = md.value(QStringLiteral("X-KDE-Keywords"));
            rm.isWidgets = isWidgets;
            rm.meta = md;

            if (!isWidgets) {
                m_qmlPlugins.insert(id, md);
            }
            modules.append(rm);
        }
    };

    scanDir(QStringLiteral("plasma/kcms/systemsettings"), false);
    scanDir(QStringLiteral("plasma/kcms/systemsettings_qwidgets"), true);

    // 3. Build Atom's own group (always first)
    QVariantList atomPages{
        makeAtomPage(QStringLiteral("atom_theme"), QStringLiteral("Theme"), QStringLiteral("palette"),
                     QStringLiteral("Wallpapers, colours, the taskbar, the launcher, the desktop, lighting"),
                     true, false, 10, QStringLiteral("wallpaper,theme,colors,colours,launcher,bar,taskbar,panel,dock,backdrop,lighting,rgb,meters")),
        makeAtomPage(QStringLiteral("atom_manager"), QStringLiteral("Atom Manager"), QStringLiteral("deployed_code"),
                     QStringLiteral("Updates, health, credits, this machine"),
                     true, false, 20, QStringLiteral("updates,update,doctor,health,credits,system,version,channel,rollback")),
        makeAtomPage(QStringLiteral("atom_features"), QStringLiteral("Features"), QStringLiteral("toggle_on"),
                     QStringLiteral("The parts of Atom that can be on or off, each on its own"),
                     false, true, 30, QStringLiteral("features,native,modules,optional,extensions,addons,tiling,krohnkite,keyboard lights,boot,login,game keeper,gamekeeper,gamepad,tv focus,room,lights,capabilities")),
        makeAtomPage(QStringLiteral("atom_keys"), QStringLiteral("Atom's keys"), QStringLiteral("keyboard_command_key"),
                     QStringLiteral("The keys that work anywhere, and what they open"),
                     false, true, 35, QStringLiteral("keys,shortcuts,hotkeys,keyboard,meta,super,windows key,bindings,launcher,search,clipboard,control center")),
        makeAtomPage(QStringLiteral("atom_battery"), QStringLiteral("Battery saver"), QStringLiteral("battery_saver"),
                     QStringLiteral("What changes while the laptop saves its battery"),
                     false, true, 40, QStringLiteral("battery,saver,power,refresh rate,60hz,laptop,unplug")),
        makeAtomPage(QStringLiteral("atom_pad"), QStringLiteral("Game Keeper"), QStringLiteral("sports_esports"),
                     QStringLiteral("The controller, and Steam games kept tuned"),
                     false, true, 50, QStringLiteral("game keeper,gamekeeper,games,controller,gamepad,xbox,pad,pointer,scroll,deadzone,osk,keyboard,couch,steam,proton,shader,cache")),
        makeAtomPage(QStringLiteral("atom_place"), QStringLiteral("Weather & calendar"), QStringLiteral("partly_cloudy_day"),
                     QStringLiteral("Where you are, and your calendars"),
                     false, true, 60, QStringLiteral("weather,city,town,place,location,forecast,calendar,events,appointments,google calendar,outlook,icloud,ical,holidays,country,region,bank holiday")),
    };
    atomPages += modulePages();

    for (const QVariant &pv : std::as_const(atomPages)) {
        const QVariantMap pm = pv.toMap();
        m_pagesById.insert(pm.value(QStringLiteral("id")).toString(), pm);
    }

    m_groups.append(QVariantMap{
        {QStringLiteral("id"), QStringLiteral("atom")},
        {QStringLiteral("name"), QStringLiteral("Atom")},
        {QStringLiteral("glyph"), QStringLiteral("auto_awesome")},
        {QStringLiteral("jewel"), true},
        {QStringLiteral("icon"), QStringLiteral("preferences-desktop-theme")},
        {QStringLiteral("weight"), 0},
        {QStringLiteral("pages"), atomPages},
        {QStringLiteral("subCategories"), QVariantMap{}},
    });

    // 4. Collect top-level KDE categories ordered by weight
    QList<CategoryMeta> topCats;
    for (auto it = categories.cbegin(); it != categories.cend(); ++it) {
        if (it->parent.isEmpty() || it->parent == QLatin1String("rootcategory")) {
            topCats.append(*it);
        }
    }
    std::sort(topCats.begin(), topCats.end(), [](const CategoryMeta &a, const CategoryMeta &b) {
        if (a.weight != b.weight) {
            return a.weight < b.weight;
        }
        return a.name.compare(b.name, Qt::CaseInsensitive) < 0;
    });

    for (const CategoryMeta &top : topCats) {
        QList<RawModule> groupMods;
        for (const RawModule &rm : modules) {
            if (rootCategoryOf(rm.cat) == top.id) {
                groupMods.append(rm);
            }
        }
        if (groupMods.isEmpty()) {
            continue;
        }

        std::sort(groupMods.begin(), groupMods.end(), [&](const RawModule &a, const RawModule &b) {
            if (firstRank(a.id) != firstRank(b.id)) {
                return firstRank(a.id) < firstRank(b.id);
            }
            const int aw = (a.cat != top.id && categories.contains(a.cat)) ? categories.value(a.cat).weight : 0;
            const int bw = (b.cat != top.id && categories.contains(b.cat)) ? categories.value(b.cat).weight : 0;
            if (aw != bw) {
                return aw < bw;
            }
            if (a.weight != b.weight) {
                return a.weight < b.weight;
            }
            return a.name.compare(b.name, Qt::CaseInsensitive) < 0;
        });

        QVariantList pagesList;
        QVariantMap subCats;
        for (const RawModule &rm : groupMods) {
            QString subName;
            int subWeight = 0;
            if (!rm.cat.isEmpty() && rm.cat != top.id && categories.contains(rm.cat)) {
                const CategoryMeta sub = categories.value(rm.cat);
                subName = sub.name;
                subWeight = sub.weight;
                subCats.insert(sub.id, QVariantMap{
                    {QStringLiteral("id"), sub.id},
                    {QStringLiteral("name"), sub.name},
                    {QStringLiteral("weight"), sub.weight},
                    {QStringLiteral("icon"), sub.icon},
                });
            }

            const bool isCustom = (rm.id == QLatin1String("kcm_kscreen"));
            const QVariantMap pm{
                {QStringLiteral("id"), rm.id},
                {QStringLiteral("name"), rm.name},
                {QStringLiteral("desc"), rm.desc},
                {QStringLiteral("icon"), rm.icon},
                {QStringLiteral("glyph"), QString()},
                {QStringLiteral("cat"), rm.cat},
                {QStringLiteral("catName"), subName},
                {QStringLiteral("subCat"), rm.cat},
                {QStringLiteral("subCatName"), subName},
                {QStringLiteral("catWeight"), subWeight},
                {QStringLiteral("weight"), rm.weight},
                {QStringLiteral("keys"), rm.keys},
                {QStringLiteral("first"), firstRank(rm.id) < firstPages().size()},
                {QStringLiteral("group"), top.id},
                {QStringLiteral("groupName"), top.name},
                {QStringLiteral("ext"), rm.isWidgets},
                {QStringLiteral("custom"), isCustom},
                {QStringLiteral("door"), false},
                {QStringLiteral("kind"), isCustom ? QStringLiteral("custom")
                                                  : (rm.isWidgets ? QStringLiteral("widgets") : QStringLiteral("qml"))},
            };
            pagesList.append(pm);
            m_pagesById.insert(rm.id, pm);
        }

        m_groups.append(QVariantMap{
            {QStringLiteral("id"), top.id},
            {QStringLiteral("name"), top.name},
            {QStringLiteral("glyph"), groupGlyphFor(top.id)},
            {QStringLiteral("jewel"), false},
            {QStringLiteral("icon"), top.icon},
            {QStringLiteral("weight"), top.weight},
            {QStringLiteral("pages"), pagesList},
            {QStringLiteral("subCategories"), subCats},
        });
    }

    // Pages with no category KDE files under a group (KDE opened them with kcmshell6: Background Services,
    // window rules from a window's menu...): not on the rail, but bin/settings-route sends them here by id
    for (const RawModule &rm : std::as_const(modules)) {
        if (m_pagesById.contains(rm.id) || rm.isWidgets) {
            continue;
        }
        m_pagesById.insert(rm.id, QVariantMap{
            {QStringLiteral("id"), rm.id},
            {QStringLiteral("name"), rm.name},
            {QStringLiteral("desc"), rm.desc},
            {QStringLiteral("icon"), rm.icon},
            {QStringLiteral("glyph"), QString()},
            {QStringLiteral("cat"), QString()},
            {QStringLiteral("catName"), QString()},
            {QStringLiteral("subCat"), QString()},
            {QStringLiteral("subCatName"), QString()},
            {QStringLiteral("catWeight"), 0},
            {QStringLiteral("weight"), rm.weight},
            {QStringLiteral("keys"), rm.keys},
            {QStringLiteral("group"), QString()},
            {QStringLiteral("groupName"), QString()},
            {QStringLiteral("ext"), false},
            {QStringLiteral("custom"), false},
            {QStringLiteral("door"), false},
            {QStringLiteral("kind"), QStringLiteral("qml")},
        });
    }

    Q_EMIT groupsChanged();
}

// A page per module with options of its own beside its look (`look: true` ones are the Theme page's); the page itself is
// ModulePage.qml, drawn from what atom/modules.py says about the module.
QVariantList SettingsHost::modulePages()
{
    QVariantList pages;
    m_moduleOptions.clear();
    const auto manifests = moduleManifests(m_repoRoot);
    for (const QJsonObject &m : manifests) {
        const QString id = m.value(QStringLiteral("id")).toString();
        const QString pageId = QStringLiteral("atom_module_") + id;
        const QString name = m.value(QStringLiteral("name")).toString(id);
        QStringList labels;
        const QJsonArray options = m.value(QStringLiteral("config")).toArray();
        for (const QJsonValue &ov : options) {
            const QJsonObject o = ov.toObject();
            const QString key = o.value(QStringLiteral("key")).toString();
            if (key.isEmpty() || o.value(QStringLiteral("look")).toBool()) {
                continue;
            }
            const QString label = o.value(QStringLiteral("label")).toString(key);
            labels << label;
            m_moduleOptions.append({pageId, o.value(QStringLiteral("section")).toString(), label,
                                    o.value(QStringLiteral("desc")).toString(),
                                    QStringLiteral("mod:%1:%2").arg(id, key)});
        }
        if (!labels.isEmpty()) {
            pages.append(makeAtomPage(pageId, name, m.value(QStringLiteral("icon")).toString(QStringLiteral("extension")),
                                      m.value(QStringLiteral("subtitle")).toString(), false, true,
                                      60 + m.value(QStringLiteral("order")).toInt(100),
                                      QStringLiteral("module,") + labels.join(QLatin1Char(','))));
        }
    }
    return pages;
}

void SettingsHost::buildSearchIndex()
{
    m_settingIndex.clear();
    QSet<QString> dedupe;

    auto addEntry = [&](const QString &pageId, const QString &section, const QString &label, const QString &extraTerms,
                        const QString &settingKey = {}) {
        if (!m_pagesById.contains(pageId)) {
            return;
        }
        const QString key = pageId + QLatin1Char('|') + label.toLower();
        if (dedupe.contains(key)) {
            return;
        }
        dedupe.insert(key);
        const QVariantMap pm = m_pagesById.value(pageId);
        const QString pageName = pm.value(QStringLiteral("name")).toString();
        SettingIndexEntry e;
        e.pageId = pageId;
        e.pageName = pageName;
        e.section = section;
        e.label = label;
        e.crumb = section.isEmpty() ? pageName : QStringLiteral("%1 › %2").arg(pageName, section);
        e.searchBlob = QStringLiteral("%1 %2 %3 %4").arg(label, section, pageName, extraTerms).toLower();
        e.group = pm.value(QStringLiteral("group")).toString();
        e.groupName = pm.value(QStringLiteral("groupName")).toString();
        e.icon = pm.value(QStringLiteral("icon")).toString();
        e.glyph = pm.value(QStringLiteral("glyph")).toString();
        e.settingKey = settingKey;
        m_settingIndex.append(e);
    };

    // Curated single-setting entries for key pages (matching settings-final.html)
    // Display Configuration
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("Display"), QStringLiteral("Resolution"), QStringLiteral("pixels 4k 1440p 1080p size"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("Display"), QStringLiteral("Refresh rate"), QStringLiteral("hz fps 144 160 120 60 framerate"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("Display"), QStringLiteral("Scale"), QStringLiteral("scaling dpi fractional zoom size"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("Display"), QStringLiteral("Brightness"), QStringLiteral("dim backlight luminance"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("Display"), QStringLiteral("Adaptive sync"), QStringLiteral("vrr freesync g-sync variable refresh"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("Display"), QStringLiteral("HDR"), QStringLiteral("high dynamic range highlights"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("Display"), QStringLiteral("Colour profile"), QStringLiteral("color srgb icc edid accuracy"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("Display"), QStringLiteral("Rotation"), QStringLiteral("orientation portrait landscape inverted"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("All screens"), QStringLiteral("Older X11 apps"), QStringLiteral("xwayland scaling legacy blurry steam"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("All screens"), QStringLiteral("Screen tearing"), QStringLiteral("latency fullscreen games tearing"));
    addEntry(QStringLiteral("kcm_kscreen"), QStringLiteral("All screens"), QStringLiteral("Arrangement"), QStringLiteral("desk map drag position monitor layout"));

    // Sound
    addEntry(QStringLiteral("kcm_pulseaudio"), QStringLiteral("Playback"), QStringLiteral("Output device"), QStringLiteral("headphones speakers hdmi audio sink"));
    addEntry(QStringLiteral("kcm_pulseaudio"), QStringLiteral("Playback"), QStringLiteral("Volume"), QStringLiteral("loudness mute sound level"));
    addEntry(QStringLiteral("kcm_pulseaudio"), QStringLiteral("Recording"), QStringLiteral("Microphone"), QStringLiteral("input mic recording level"));
    addEntry(QStringLiteral("kcm_pulseaudio"), QStringLiteral("Apps"), QStringLiteral("Application volumes"), QStringLiteral("streams playing now per app"));

    // Keyboard
    addEntry(QStringLiteral("kcm_keyboard"), QStringLiteral("Layouts"), QStringLiteral("Keyboard layouts"), QStringLiteral("language us pt switch"));
    addEntry(QStringLiteral("kcm_keyboard"), QStringLiteral("Typing"), QStringLiteral("Repeat delay"), QStringLiteral("typing held key ms"));
    addEntry(QStringLiteral("kcm_keyboard"), QStringLiteral("Typing"), QStringLiteral("Repeat rate"), QStringLiteral("typing speed keys per second"));
    addEntry(QStringLiteral("kcm_keyboard"), QStringLiteral("Typing"), QStringLiteral("NumLock at login"), QStringLiteral("numlock boot startup"));
    addEntry(QStringLiteral("kcm_keyboard"), QStringLiteral("Keys"), QStringLiteral("Caps Lock & Compose key"), QStringLiteral("remap ctrl escape compose"));

    // Mouse
    addEntry(QStringLiteral("kcm_mouse"), QStringLiteral("Pointer"), QStringLiteral("Pointer speed"), QStringLiteral("sensitivity cursor dpi"));
    addEntry(QStringLiteral("kcm_mouse"), QStringLiteral("Pointer"), QStringLiteral("Acceleration profile"), QStringLiteral("flat adaptive pointer"));
    addEntry(QStringLiteral("kcm_mouse"), QStringLiteral("Buttons"), QStringLiteral("Left-handed mode"), QStringLiteral("swap buttons middle click"));
    addEntry(QStringLiteral("kcm_mouse"), QStringLiteral("Scrolling"), QStringLiteral("Natural scrolling"), QStringLiteral("invert wheel scroll speed"));

    // Night Light
    addEntry(QStringLiteral("kcm_nightlight"), QStringLiteral("Mode"), QStringLiteral("Night Light mode"), QStringLiteral("sunset sunrise schedule blue light"));
    addEntry(QStringLiteral("kcm_nightlight"), QStringLiteral("Colour"), QStringLiteral("Night temperature"), QStringLiteral("warm kelvin 4500k 3000k eye strain"));
    addEntry(QStringLiteral("kcm_nightlight"), QStringLiteral("Colour"), QStringLiteral("Day temperature"), QStringLiteral("neutral kelvin 6500k"));

    // Notifications
    addEntry(QStringLiteral("kcm_notifications"), QStringLiteral("Do not disturb"), QStringLiteral("Do not disturb"), QStringLiteral("dnd mute silence fullscreen sharing"));
    addEntry(QStringLiteral("kcm_notifications"), QStringLiteral("Popups"), QStringLiteral("Notification popups"), QStringLiteral("position timeout critical"));
    addEntry(QStringLiteral("kcm_notifications"), QStringLiteral("Apps"), QStringLiteral("Per-app notifications"), QStringLiteral("discord steam sound badge"));

    // Default Applications
    addEntry(QStringLiteral("kcm_componentchooser"), QStringLiteral("Internet"), QStringLiteral("Web browser"), QStringLiteral("default links http url zen firefox"));
    addEntry(QStringLiteral("kcm_componentchooser"), QStringLiteral("Tools"), QStringLiteral("File manager"), QStringLiteral("dolphin default files"));
    addEntry(QStringLiteral("kcm_componentchooser"), QStringLiteral("Tools"), QStringLiteral("Terminal emulator"), QStringLiteral("konsole alacritty default shell"));

    // Screen Locking
    addEntry(QStringLiteral("kcm_screenlocker"), QStringLiteral("When"), QStringLiteral("Lock screen timeout"), QStringLiteral("autolock sleep wake idle password"));
    addEntry(QStringLiteral("kcm_screenlocker"), QStringLiteral("Shortcut"), QStringLiteral("Lock now shortcut"), QStringLiteral("meta+l lockscreen"));

    // Autostart
    addEntry(QStringLiteral("kcm_autostart"), QStringLiteral("Apps"), QStringLiteral("Login apps & scripts"), QStringLiteral("startup autostart login logout"));

    // Region & Language
    addEntry(QStringLiteral("kcm_regionandlang"), QStringLiteral("Language"), QStringLiteral("System language"), QStringLiteral("locale english translate"));
    addEntry(QStringLiteral("kcm_regionandlang"), QStringLiteral("Formats"), QStringLiteral("Numbers, time, date & currency"), QStringLiteral("metric imperial paper a4 region"));

    // Users
    addEntry(QStringLiteral("kcm_users"), QStringLiteral("Account"), QStringLiteral("User profile & password"), QStringLiteral("name email avatar administrator fingerprint"));
    addEntry(QStringLiteral("kcm_users"), QStringLiteral("Signing in"), QStringLiteral("Automatic login"), QStringLiteral("autologin sign in"));

    // Power Management
    addEntry(QStringLiteral("kcm_powerdevilprofilesconfig"), QStringLiteral("Power"), QStringLiteral("Power profile"), QStringLiteral("balanced performance power save cpu"));
    addEntry(QStringLiteral("kcm_powerdevilprofilesconfig"), QStringLiteral("Power"), QStringLiteral("Screen dim & sleep"), QStringLiteral("suspend lid close battery low critical"));

    // Atom pages
    addEntry(QStringLiteral("atom_theme"), QStringLiteral("Theme"), QStringLiteral("Wallpapers & colours"), QStringLiteral("wallhaven mood accent palette preset"));
    addEntry(QStringLiteral("atom_theme"), QStringLiteral("Theme"), QStringLiteral("Taskbar"), QStringLiteral("panel dock bar style islands bubbles drawer size widgets edit"));
    addEntry(QStringLiteral("atom_theme"), QStringLiteral("Theme"), QStringLiteral("Launcher & desktop look"), QStringLiteral("backdrop materials glass blur top bar clock"));
    addEntry(QStringLiteral("atom_theme"), QStringLiteral("Theme"), QStringLiteral("Lock screen look"), QStringLiteral("lockscreen style face clock depth password"));
    addEntry(QStringLiteral("atom_theme"), QStringLiteral("Theme"), QStringLiteral("Keyboard lighting"), QStringLiteral("rgb asus razer keyboard"));
    addEntry(QStringLiteral("atom_theme"), QStringLiteral("Theme"), QStringLiteral("How modules look"), QStringLiteral("optional modules extensions addons meters custom widgets"));
    addEntry(QStringLiteral("atom_manager"), QStringLiteral("Atom Manager"), QStringLiteral("Updates & release channel"), QStringLiteral("stable beta alpha rollback changelog"));
    addEntry(QStringLiteral("atom_manager"), QStringLiteral("Atom Manager"), QStringLiteral("System health (doctor)"), QStringLiteral("checks diagnostics bug report"));
    addEntry(QStringLiteral("atom_features"), QStringLiteral("This machine"), QStringLiteral("Tiling"), QStringLiteral("krohnkite side by side auto tiling window layout"));
    addEntry(QStringLiteral("atom_features"), QStringLiteral("This machine"), QStringLiteral("Boot & login theme"), QStringLiteral("limine plymouth splash plasmalogin"));
    addEntry(QStringLiteral("atom_features"), QStringLiteral("This machine"), QStringLiteral("TV Focus & Room lights"), QStringLiteral("tv display switch room smart lights connector"));
    addEntry(QStringLiteral("atom_battery"), QStringLiteral("While it's on"), QStringLiteral("Battery saver actions"), QStringLiteral("60hz keyboard lights power save unplug"));
    addEntry(QStringLiteral("atom_keys"), QStringLiteral("Everywhere"), QStringLiteral("Keys for the launcher, the search and the panels"), QStringLiteral("shortcut hotkey meta super windows key control center notifications calendar clipboard power"));
    addEntry(QStringLiteral("atom_keys"), QStringLiteral("The look"), QStringLiteral("Keys for the next wallpaper and the Theme page"), QStringLiteral("shortcut hotkey random previous background"));
    addEntry(QStringLiteral("atom_keys"), QStringLiteral("Windows and games"), QStringLiteral("Keys for tiling and the game menu"), QStringLiteral("shortcut hotkey arrange windows"));
    addEntry(QStringLiteral("atom_place"), QStringLiteral("Weather"), QStringLiteral("The weather's city"), QStringLiteral("place location town forecast temperature"));
    addEntry(QStringLiteral("atom_place"), QStringLiteral("Your calendars"), QStringLiteral("Connect a calendar"), QStringLiteral("google outlook icloud nextcloud proton ical ics webcal events appointments agenda account"));
    addEntry(QStringLiteral("atom_place"), QStringLiteral("Holidays"), QStringLiteral("Whose public holidays the calendar shows"), QStringLiteral("country region bank holiday day off"));
    addEntry(QStringLiteral("atom_pad"), QStringLiteral("Game and desktop"), QStringLiteral("Switch between the game and the desktop"), QStringLiteral("view menu hold game mode desktop pointer mouse launcher frozen stuck exit escape quit"));
    addEntry(QStringLiteral("atom_pad"), QStringLiteral("Mode"), QStringLiteral("Controller mode"), QStringLiteral("automatic desktop game mode xbox"));
    addEntry(QStringLiteral("atom_pad"), QStringLiteral("Buttons"), QStringLiteral("What each controller button does"), QStringLiteral("buttons help how guide share map xbox gamepad launcher shortcuts"));
    addEntry(QStringLiteral("atom_pad"), QStringLiteral("Sticks"), QStringLiteral("Stick speed & dead zone"), QStringLiteral("pointer scroll left right stick"));
    addEntry(QStringLiteral("atom_pad"), QStringLiteral("On-screen keyboard"), QStringLiteral("Controller keyboard"), QStringLiteral("osk virtual keyboard top bottom"));
    addEntry(QStringLiteral("atom_pad"), QStringLiteral("Steam games"), QStringLiteral("Proton and shader caches"), QStringLiteral("steam proton dw-proton update shader cache stutter nvidia driver 4 gib"));
    addEntry(QStringLiteral("atom_pad"), QStringLiteral("Steam games"), QStringLiteral("Games handed over to Game Keeper"), QStringLiteral("adopt launch options profile performance mangohud fps session log report"));

    addEntry(QStringLiteral("atom_features"), QStringLiteral("Optional modules"), QStringLiteral("Optional and custom modules"), QStringLiteral("extensions addons drop-in turn on off"));
    for (const ModuleOption &o : std::as_const(m_moduleOptions)) {
        addEntry(o.pageId, o.section, o.label, o.desc, o.settingKey);
    }

    // Also index clean top keywords ONLY for KCMs without curated setting entries above
    QSet<QString> curatedPages;
    for (const SettingIndexEntry &e : std::as_const(m_settingIndex)) {
        curatedPages.insert(e.pageId);
    }
    for (auto it = m_pagesById.cbegin(); it != m_pagesById.cend(); ++it) {
        const QString pageId = it.key();
        if (curatedPages.contains(pageId)) {
            continue;
        }
        const QVariantMap pm = it.value();
        const QString pageName = pm.value(QStringLiteral("name")).toString();
        const QString keysStr = pm.value(QStringLiteral("keys")).toString();
        if (keysStr.isEmpty()) {
            continue;
        }
        const QStringList rawKeys = keysStr.split(QLatin1Char(','), Qt::SkipEmptyParts);
        QSet<QString> seenKw;
        int addedForPage = 0;
        for (const QString &rk : rawKeys) {
            const QString kw = rk.trimmed();
            const QString lowKw = kw.toLower();
            if (kw.size() < 3 || kw.size() > 36 || seenKw.contains(lowKw)) {
                continue;
            }
            if (kw.compare(pageName, Qt::CaseInsensitive) == 0) {
                continue;
            }
            seenKw.insert(lowKw);
            QString nice = kw;
            nice[0] = nice[0].toUpper();
            addEntry(pageId, pm.value(QStringLiteral("catName")).toString(), nice, keysStr);
            if (++addedForPage >= 6) {
                break;
            }
        }
    }
}

void SettingsHost::setActiveScreenName(const QString &name)
{
    const QString trimmed = name.trimmed();
    if (m_activeScreenName == trimmed) {
        return;
    }
    m_activeScreenName = trimmed;
    if (m_skinTheme) {
        m_skinTheme->setScreenName(trimmed);
    }
    Q_EMIT activeScreenNameChanged();
}

QVariantMap SettingsHost::pageInfo(const QString &pageId) const
{
    return m_pagesById.value(pageId);
}

QVariantMap SettingsHost::search(const QString &query) const
{
    const QString q = query.trimmed().toLower();
    if (q.isEmpty()) {
        return QVariantMap{
            {QStringLiteral("pages"), QVariantList{}},
            {QStringLiteral("settings"), QVariantList{}},
            {QStringLiteral("total"), 0},
        };
    }

    struct ScoredPage {
        int score;
        QVariantMap map;
    };
    QList<ScoredPage> pageHits;

    for (auto it = m_pagesById.cbegin(); it != m_pagesById.cend(); ++it) {
        const QVariantMap pm = it.value();
        const QString name = pm.value(QStringLiteral("name")).toString().toLower();
        const QString desc = pm.value(QStringLiteral("desc")).toString().toLower();
        const QString keys = pm.value(QStringLiteral("keys")).toString().toLower();
        const QString id = it.key().toLower();

        int score = 99;
        if (name == q) {
            score = 0;
        } else if (name.startsWith(q)) {
            score = 1;
        } else if (name.contains(q)) {
            score = 2;
        } else if (desc.contains(q)) {
            score = 3;
        } else if (keys.contains(q) || id.contains(q)) {
            score = 4;
        }
        if (score < 99) {
            QVariantMap entry = pm;
            entry.insert(QStringLiteral("pageId"), it.key());
            entry.insert(QStringLiteral("kind"), QStringLiteral("page"));
            entry.insert(QStringLiteral("value"), m_values.value(it.key()).toString());
            pageHits.append({score, entry});
        }
    }

    std::sort(pageHits.begin(), pageHits.end(), [](const ScoredPage &a, const ScoredPage &b) {
        if (a.score != b.score) {
            return a.score < b.score;
        }
        return a.map.value(QStringLiteral("name")).toString().compare(
                   b.map.value(QStringLiteral("name")).toString(), Qt::CaseInsensitive)
            < 0;
    });

    QVariantList pagesOut;
    for (int i = 0; i < pageHits.size() && i < 10; ++i) {
        pagesOut.append(pageHits[i].map);
    }

    struct ScoredSetting {
        int score;
        const SettingIndexEntry *entry;
    };
    QList<ScoredSetting> settingHits;
    for (const SettingIndexEntry &e : m_settingIndex) {
        const QString lowLabel = e.label.toLower();
        int score = 99;
        if (lowLabel == q) {
            score = 0;
        } else if (lowLabel.startsWith(q)) {
            score = 1;
        } else if (lowLabel.contains(q)) {
            score = 2;
        } else if (e.searchBlob.contains(q)) {
            score = 3;
        }
        if (score < 99) {
            settingHits.append({score, &e});
        }
    }

    std::sort(settingHits.begin(), settingHits.end(), [](const ScoredSetting &a, const ScoredSetting &b) {
        if (a.score != b.score) {
            return a.score < b.score;
        }
        return a.entry->label.compare(b.entry->label, Qt::CaseInsensitive) < 0;
    });

    QVariantList settingsOut;
    for (int i = 0; i < settingHits.size() && i < 16; ++i) {
        const SettingIndexEntry *e = settingHits[i].entry;
        settingsOut.append(QVariantMap{
            {QStringLiteral("id"), e->pageId + QLatin1Char(':') + e->label.toLower()},
            {QStringLiteral("pageId"), e->pageId},
            {QStringLiteral("pageName"), e->pageName},
            {QStringLiteral("section"), e->section},
            {QStringLiteral("settingKey"), e->settingKey},
            {QStringLiteral("label"), e->label},
            {QStringLiteral("name"), e->label},
            {QStringLiteral("crumb"), e->crumb},
            {QStringLiteral("desc"), e->crumb},
            {QStringLiteral("group"), e->group},
            {QStringLiteral("groupName"), e->groupName},
            {QStringLiteral("icon"), e->icon},
            {QStringLiteral("glyph"), e->glyph},
            {QStringLiteral("value"), m_values.value(e->pageId).toString()},
            {QStringLiteral("kind"), QStringLiteral("setting")},
        });
    }

    return QVariantMap{
        {QStringLiteral("pages"), pagesOut},
        {QStringLiteral("settings"), settingsOut},
        {QStringLiteral("total"), static_cast<int>(pagesOut.size() + settingsOut.size())},
    };
}

bool SettingsHost::needsSave() const
{
    return m_kcm && m_kcm->needsSave();
}

bool SettingsHost::representsDefaults() const
{
    return !m_kcm || m_kcm->representsDefaults();
}

bool SettingsHost::canDefaults() const
{
    return m_kcm
        && m_kcm->buttons().testFlag(KAbstractConfigModule::Default)
        && !m_kcm->representsDefaults();
}

void SettingsHost::emitActivePageSignals()
{
    Q_EMIT activePageIdChanged();
    Q_EMIT activeMainUiChanged();
    Q_EMIT loadErrorChanged();
    Q_EMIT usedFallbackChanged();
    Q_EMIT activePageChanged();
}

void SettingsHost::emitSubPageSignals()
{
    Q_EMIT activeSubUiChanged();
    Q_EMIT subDepthChanged();
    Q_EMIT subTitleChanged();
    Q_EMIT subPageChanged();
}

void SettingsHost::emitStateSignals()
{
    Q_EMIT needsSaveChanged();
    Q_EMIT representsDefaultsChanged();
    Q_EMIT canDefaultsChanged();
    Q_EMIT stateChanged();
}

bool SettingsHost::tryLoadKcm(const KPluginMetaData &md, QString &errorOut, const QVariantList &args)
{
    auto res = KQuickConfigModuleLoader::loadModule(md, nullptr, args, m_engine);
    if (!res || !res.plugin) {
        errorOut = res.errorString.isEmpty() ? QStringLiteral("Failed to instantiate KCM plugin") : res.errorString;
        return false;
    }

    KQuickConfigModule *kcm = res.plugin;
    // CRITICAL INVARIANT: ALWAYS call mainUi() BEFORE load() (kcm_fonts crashes the other way round!)
    QQuickItem *ui = kcm->mainUi();
    if (!ui || !kcm->errorString().isEmpty()) {
        errorOut = kcm->errorString().isEmpty() ? QStringLiteral("KCM mainUi() returned null") : kcm->errorString();
        kcm->disconnect(this);
        if (ui) {
            ui->setVisible(false);
            ui->setParentItem(nullptr);
        }
        kcm->deleteLater();
        return false;
    }

    m_kcm = kcm;
    m_activeMainUi = ui;
    kcm->load();

    connect(kcm, &KAbstractConfigModule::needsSaveChanged, this, &SettingsHost::emitStateSignals);
    connect(kcm, &KAbstractConfigModule::representsDefaultsChanged, this, &SettingsHost::emitStateSignals);
    connect(kcm, &KAbstractConfigModule::buttonsChanged, this, &SettingsHost::emitStateSignals);
    connect(kcm, &KQuickConfigModule::depthChanged, this, &SettingsHost::updateSubPageState);
    connect(kcm, &KQuickConfigModule::currentIndexChanged, this, &SettingsHost::updateSubPageState);
    connect(kcm, &KQuickConfigModule::pagePushed, this, &SettingsHost::updateSubPageState);
    connect(kcm, &KQuickConfigModule::pageRemoved, this, &SettingsHost::updateSubPageState);

    extractPageActions();
    updateSubPageState();

    // Re-extract actions on the next tick in case QML Component.onCompleted populates actions lazily
    const QPointer<KQuickConfigModule> guard(kcm);
    QTimer::singleShot(0, this, [this, guard]() {
        if (guard && guard == m_kcm) {
            extractPageActions();
        }
    });

    return true;
}

void SettingsHost::loadPage(const QString &pageId)
{
    unloadPage();

    if (pageId.isEmpty()) {
        return;
    }

    m_activePageId = pageId;
    m_loadError.clear();
    m_usedFallback = false;

    const QVariantMap info = m_pagesById.value(pageId);
    // Doors, custom pages (Display, Atom pages), and Widgets pages do not load a KCM in-process
    if (info.value(QStringLiteral("door")).toBool()
        || info.value(QStringLiteral("custom")).toBool()
        || info.value(QStringLiteral("ext")).toBool()) {
        emitActivePageSignals();
        emitStateSignals();
        return;
    }

    KPluginMetaData md = m_qmlPlugins.value(pageId);
    if (!md.isValid()) {
        md = KPluginMetaData(QStringLiteral("plasma/kcms/systemsettings/") + pageId);
    }
    if (!md.isValid()) {
        m_loadError = QStringLiteral("Settings module '%1' was not found.").arg(pageId);
        emitActivePageSignals();
        emitStateSignals();
        return;
    }

    m_loading = true;
    Q_EMIT loadingChanged();

    // --args go to that page's next load only (KDE's System Settings does the same)
    QVariantList args;
    if (pageId == m_argsPage) {
        for (const QString &a : std::as_const(m_args)) {
            args << a;
        }
        qInfo("AtomSettings: loading %s with --args %s", qPrintable(pageId), qPrintable(m_args.join(QLatin1Char(' '))));
        m_argsPage.clear();
        m_args.clear();
    }

    QString err;
    bool ok = tryLoadKcm(md, err, args);

    // Unskinned safety fallback: if skinned load fails while URL swaps are enabled, retry once unskinned
    if (!ok && m_interceptor && m_interceptor->enabled && !m_noSkin) {
        qWarning("AtomSettings: skinned load of %s failed (%s); retrying without URL swaps",
                 qPrintable(pageId), qPrintable(err));
        const bool wasEnabled = m_interceptor->enabled;
        m_interceptor->enabled = false;
        QString fallbackErr;
        ok = tryLoadKcm(md, fallbackErr, args);
        m_interceptor->enabled = wasEnabled;
        if (ok) {
            m_usedFallback = true;
            m_loadError.clear();
        } else {
            m_loadError = fallbackErr.isEmpty() ? err : fallbackErr;
        }
    } else if (!ok) {
        m_loadError = err;
    }

    m_loading = false;
    Q_EMIT loadingChanged();
    emitActivePageSignals();
    emitStateSignals();
}

bool SettingsHost::hasArgsFor(const QString &pageId) const
{
    return !pageId.isEmpty() && pageId == m_argsPage;
}

void SettingsHost::requestPage(const QString &pageId, const QStringList &args, const QString &search)
{
    qInfo("AtomSettings: asked to open %s%s%s", pageId.isEmpty() ? "the start page" : qPrintable(pageId),
          args.isEmpty() ? "" : " with --args ", qPrintable(args.join(QLatin1Char(' '))));
    if (!pageId.isEmpty() && !args.isEmpty()) {
        m_argsPage = pageId;
        m_args = args;
    }
    Q_EMIT openRequested(pageId, search);
}

void SettingsHost::unloadPage()
{
    const bool hadAnything = !m_activePageId.isEmpty() || m_kcm || m_activeMainUi || m_activeSubUi
        || !m_loadError.isEmpty() || !m_pageActions.isEmpty() || m_subDepth > 0;

    KQuickConfigModule *oldKcm = m_kcm.data();
    if (oldKcm) {
        oldKcm->disconnect(this);
    }

    if (m_activeSubUi) {
        m_activeSubUi->setVisible(false);
        m_activeSubUi->setParentItem(nullptr);
    }
    if (m_activeMainUi) {
        m_activeMainUi->setVisible(false);
        m_activeMainUi->setParentItem(nullptr);
    }

    m_kcm = nullptr;
    m_activeMainUi = nullptr;
    m_activeSubUi = nullptr;
    m_activePageId.clear();
    m_loadError.clear();
    m_usedFallback = false;
    m_subDepth = 0;
    m_subTitle.clear();
    m_actionObjects.clear();
    m_pageActions.clear();

    if (hadAnything && !m_shuttingDown) {
        Q_EMIT pageActionsChanged();
        emitSubPageSignals();
        emitActivePageSignals();
        emitStateSignals();
    }

    if (oldKcm) {
        oldKcm->deleteLater();
    }
}

bool SettingsHost::waitsForApply() const
{
    return m_kcm && m_kcm->buttons().testFlag(KAbstractConfigModule::Apply);
}

bool SettingsHost::asksItself() const
{
    const QObject *page = m_activeSubUi ? m_activeSubUi.data() : m_activeMainUi.data();
    if (!page) {
        return false;
    }
    static const QRegularExpression named(QStringLiteral("^(Forget|Remove|Delete|Confirm)\\w*(Dialog|Prompt|Modal|Sheet)"));
    static const QRegularExpression removes(QStringLiteral("(^|-)(delete|remove)(-|$)"));
    for (const auto objects = page->findChildren<QObject *>(); const QObject *o : objects) {
        if (named.match(QString::fromLatin1(o->metaObject()->className())).hasMatch()) {
            return true;
        }
        const QQmlListReference actions(const_cast<QObject *>(o), "customFooterActions");
        for (qsizetype i = 0; actions.canAt() && i < actions.count(); ++i) {
            if (removes.match(QQmlProperty::read(actions.at(i), QStringLiteral("icon.name")).toString()).hasMatch()) {
                return true;
            }
        }
    }
    return false;
}

QString SettingsHost::atomsOwn(const QString &name) const
{
    if (name.isEmpty()) {
        return QString();
    }
    // Files of the session (Autostart): Atom marks its own
    const QString config = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    for (const char *sub : {"/plasma-workspace/env", "/plasma-workspace/shutdown", "/autostart"}) {
        for (const auto files = QDir(config + QLatin1String(sub)).entryInfoList(QDir::Files); const QFileInfo &fi : files) {
            QFile f(fi.filePath());
            if (!f.open(QIODevice::ReadOnly)) {
                continue;
            }
            const QByteArray text = f.read(8192);
            if (!text.contains("X-AtomPlasma")
                || (fi.fileName() != name && !text.contains("\nName=" + name.toUtf8() + '\n'))) {
                continue;
            }
            return fi.fileName() == QLatin1String("atom-shims.sh")
                ? QStringLiteral("This is Atom's own: with it, whatever opens KDE's settings opens Atom Settings.")
                : QStringLiteral("This is Atom's own, and Atom needs it.");
        }
    }
    // Its scripts and effects for the windows say what they do
    const QString data = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    for (const char *sub : {"/kwin/scripts", "/kwin/effects"}) {
        for (const auto dirs = QDir(data + QLatin1String(sub)).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot); const QFileInfo &d : dirs) {
            QFile f(d.filePath() + QStringLiteral("/metadata.json"));
            if (!f.open(QIODevice::ReadOnly)) {
                continue;
            }
            const QByteArray text = f.readAll();
            const QJsonObject plugin = QJsonDocument::fromJson(text).object().value(QLatin1String("KPlugin")).toObject();
            if (plugin.value(QLatin1String("Name")).toString() == name && text.contains("Atom Desktop")) {
                return QStringLiteral("This is Atom's own. ") + plugin.value(QLatin1String("Description")).toString()
                    + QLatin1Char('.');
            }
        }
    }
    return QString();
}

void SettingsHost::extractPageActions()
{
    m_actionObjects.clear();
    m_pageActions.clear();

    if (!m_activeMainUi) {
        Q_EMIT pageActionsChanged();
        return;
    }

    QList<QObject *> rawActions;
    const QQmlListReference listRef(m_activeMainUi.data(), "actions");
    if (listRef.isValid() && listRef.canCount() && listRef.canAt()) {
        for (int i = 0; i < listRef.count(); ++i) {
            if (QObject *obj = listRef.at(i)) {
                rawActions.append(obj);
            }
        }
    } else {
        const QVariant actsVar = m_activeMainUi->property("actions");
        if (actsVar.canConvert<QVariantList>()) {
            for (const auto values = actsVar.toList(); const QVariant &v : values) {
                if (QObject *obj = v.value<QObject *>()) {
                    rawActions.append(obj);
                }
            }
        } else if (QObject *single = actsVar.value<QObject *>()) {
            rawActions.append(single);
        }
    }

    const auto describe = [this](QObject *act) -> QVariantMap {
        const QVariant visVar = act->property("visible");
        if ((visVar.isValid() && !visVar.toBool()) || act->property("separator").toBool()) {
            return {};
        }
        QString text = act->property("text").toString().trimmed();
        text.remove(QLatin1Char('&'));
        if (text.isEmpty()) {
            return {};
        }
        const int idx = static_cast<int>(m_actionObjects.size());
        m_actionObjects.append(act);
        return QVariantMap{
            {QStringLiteral("index"), idx},
            {QStringLiteral("text"), text},
            {QStringLiteral("icon"), extractIconName(act)},
            {QStringLiteral("tooltip"), act->property("tooltip").toString()},
            {QStringLiteral("enabled"), !act->property("enabled").isValid() || act->property("enabled").toBool()},
            {QStringLiteral("checkable"), act->property("checkable").toBool()},
            {QStringLiteral("checked"), act->property("checked").toBool()},
        };
    };
    for (QObject *act : std::as_const(rawActions)) {
        QVariantMap action = act ? describe(act) : QVariantMap();
        if (action.isEmpty()) {
            continue;
        }
        QVariantList choices;               // an action with a menu ("Add New": an application, a script...)
        const QQmlListReference children(act, "children");
        for (qsizetype i = 0; children.canAt() && i < children.count(); ++i) {
            if (const QVariantMap c = describe(children.at(i)); !c.isEmpty()) {
                choices.append(c);
            }
        }
        action.insert(QStringLiteral("choices"), choices);
        m_pageActions.append(action);
    }

    Q_EMIT pageActionsChanged();
}

void SettingsHost::updateSubPageState()
{
    QQuickItem *newSub = nullptr;
    int newDepth = 0;
    QString newTitle;

    if (m_kcm) {
        const int depth = m_kcm->depth();
        if (depth > 1) {
            // KQuickConfigModule::subPage(index): depth 2 => subPage(0)
            newDepth = depth - 1;
            newSub = m_kcm->subPage(depth - 2);
            if (newSub) {
                newTitle = newSub->property("title").toString();
            }
        }
    }

    if (m_activeSubUi != newSub || m_subDepth != newDepth || m_subTitle != newTitle) {
        if (m_activeSubUi && m_activeSubUi != newSub) {
            m_activeSubUi->setVisible(false);
            m_activeSubUi->setParentItem(nullptr);
        }
        m_activeSubUi = newSub;
        m_subDepth = newDepth;
        m_subTitle = newTitle;
        emitSubPageSignals();
    }
}

void SettingsHost::applyPage()
{
    if (!m_kcm) {
        return;
    }
    m_kcm->save();
    if (m_activePageId == QLatin1String("kcm_icons")) {
        keepIconTheme();
    }
    emitStateSignals();
    refreshValues(m_activePageId);
}

// Atom makes its settings' icon_theme active with every new look (atom/icons.py): what was picked on KDE's page is that now
void SettingsHost::keepIconTheme()
{
    const KConfig globals(QStringLiteral("kdeglobals"));
    const QString theme = globals.group(QStringLiteral("Icons")).readEntry("Theme", QString());
    if (theme.isEmpty()) {
        return;
    }
    QProcess patch;
    patch.start(QStringLiteral("python3"), {QDir(m_repoRoot).filePath(QStringLiteral("rice.py")), QStringLiteral("settings"),
                                            QStringLiteral("patch")});
    patch.write(QJsonDocument(QJsonObject{{QStringLiteral("icon_theme"), theme}}).toJson(QJsonDocument::Compact));
    patch.closeWriteChannel();
    if (!patch.waitForFinished(5000) || patch.exitCode() != 0) {
        qWarning("AtomSettings: the icon theme isn't in Atom's settings, the next look puts the old one back: %s",
                 patch.readAllStandardError().constData());
    }
}

void SettingsHost::discardPage()
{
    if (!m_kcm) {
        return;
    }
    m_kcm->load();
    emitStateSignals();
    refreshValues(m_activePageId);
}

void SettingsHost::defaultsPage()
{
    if (!m_kcm) {
        return;
    }
    m_kcm->defaults();
    emitStateSignals();
}

void SettingsHost::popSubPage()
{
    if (!m_kcm || m_kcm->depth() <= 1) {
        return;
    }
    m_kcm->pop();
    updateSubPageState();
}

void SettingsHost::triggerPageAction(int index)
{
    if (index < 0 || index >= m_actionObjects.size()) {
        return;
    }
    QObject *act = m_actionObjects.at(index).data();
    if (!act) {
        return;
    }
    if (!QMetaObject::invokeMethod(act, "trigger", Qt::DirectConnection)) {
        QMetaObject::invokeMethod(act, "triggered", Qt::DirectConnection);
    }
    QTimer::singleShot(50, this, [this]() {
        extractPageActions();
    });
}

void SettingsHost::openWidgetsPage(const QString &pageId)
{
    if (pageId.isEmpty()) {
        return;
    }
    if (QProcess::startDetached(QStringLiteral("kcmshell6"), {pageId})) {
        const QString name = m_pagesById.value(pageId).value(QStringLiteral("name"), pageId).toString();
        Q_EMIT toastRequested(QStringLiteral("%1 opened in its own window").arg(name), QStringLiteral("open_in_new"));
    }
}

void SettingsHost::refreshValues(const QString &pageId)
{
    if (m_shuttingDown) {
        return;
    }

    auto *watcher = new QFutureWatcher<QVariantMap>(this);
    const QString root = m_repoRoot;
    const QString target = pageId;

    connect(watcher, &QFutureWatcher<QVariantMap>::finished, this, [this, watcher]() {
        const QVariantMap fresh = watcher->result();
        watcher->deleteLater();
        if (m_shuttingDown) {
            return;
        }
        bool changed = false;
        for (auto it = fresh.cbegin(); it != fresh.cend(); ++it) {      // (just what was asked for)
            if (m_values.value(it.key()) != it.value()) {
                m_values.insert(it.key(), it.value());
                changed = true;
            }
        }
        if (changed) {
            Q_EMIT valuesChanged();
        }
    });

    watcher->setFuture(QtConcurrent::run([root, target]() {
        return ValueReaders::readValues(root, target);
    }));
}

void SettingsHost::prepareQuit()
{
    m_shuttingDown = true;
    unloadPage();
}
