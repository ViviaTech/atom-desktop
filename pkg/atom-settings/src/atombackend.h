#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QMap>
#include <QObject>
#include <QString>
#include <QVariant>
#include <QVariantList>
#include <QVariantMap>
#include <functional>

class AtomBackend : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QVariantList features READ features NOTIFY featuresChanged)
    Q_PROPERTY(QVariantMap battery READ battery NOTIFY batteryChanged)
    Q_PROPERTY(QVariantMap pad READ pad NOTIFY padChanged)
    Q_PROPERTY(QVariantMap keeper READ keeper NOTIFY keeperChanged)
    Q_PROPERTY(QVariantMap tuning READ tuning NOTIFY keeperChanged)      // games switched here, not applied yet: app id -> tuned
    Q_PROPERTY(QVariantMap place READ place NOTIFY placeChanged)
    Q_PROPERTY(QVariantList calendars READ calendars NOTIFY calendarsChanged)
    Q_PROPERTY(QVariantMap calendarLook READ calendarLook NOTIFY calendarsChanged)
    Q_PROPERTY(QVariantMap modules READ modules NOTIFY modulesChanged)
    Q_PROPERTY(QVariantMap doors READ doors NOTIFY doorsChanged)
    Q_PROPERTY(bool dirty READ dirty NOTIFY dirtyChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    AtomBackend(const QString &repoRoot, QObject *parent = nullptr);

    QVariantList features() const;
    QVariantMap battery() const { return m_stagedBattery; }
    QVariantMap pad() const { return m_stagedPad; }
    QVariantMap keeper() const { return m_stagedKeeper; }
    QVariantMap tuning() const { return m_tuning; }
    QVariantMap place() const;          // the weather's city and the holidays' region (staged), and what they come to
    QVariantList calendars() const { return m_stagedCalendars; }       // {id, name, server, ok, error, events; fresh, gone: to apply}
    QVariantMap calendarLook() const { return m_calendarLook; }         // the address typed last: {looking, error, text}
    QVariantMap modules() const;        // the optional modules' own options: {id: {name, sections, config (staged), ...}}
    QVariantMap doors() const { return m_doors; }
    bool dirty() const { return m_dirty; }
    bool busy() const { return m_busy; }

    Q_INVOKABLE void reload();
    Q_INVOKABLE void setFeatureMode(const QString &id, const QString &mode);
    Q_INVOKABLE void setBatteryOption(const QString &key, const QVariant &value);
    Q_INVOKABLE void setPadOption(const QString &key, const QVariant &value);
    Q_INVOKABLE void setKeeperOption(const QString &key, bool value);
    Q_INVOKABLE void tuneGame(const QString &appid, bool on);
    Q_INVOKABLE void setCity(const QString &text);          // looked up first; "" is the time zone's
    Q_INVOKABLE void setHolidays(const QString &text);      // a country or region by name or code; "" the system's, "none"
    Q_INVOKABLE void connectCalendar(const QString &address);           // looked at first; what isn't a calendar isn't kept
    Q_INVOKABLE void removeCalendar(const QString &id, bool remove);
    Q_INVOKABLE void setModuleOption(const QString &id, const QString &key, const QVariant &value);
    Q_INVOKABLE void applyChanges();
    Q_INVOKABLE void discardChanges();
    Q_INVOKABLE void openThemeDoor(const QString &tab = QStringLiteral("walls"));
    Q_INVOKABLE void openManagerDoor(const QString &section = QStringLiteral("updates"));

Q_SIGNALS:
    void featuresChanged();
    void batteryChanged();
    void padChanged();
    void keeperChanged();
    void placeChanged();
    void calendarsChanged();
    void modulesChanged();
    void doorsChanged();
    void dirtyChanged();
    void busyChanged();
    void applied();                             // everything asked for is saved
    void applyFailed(const QString &message);   // some of it isn't: that part stays staged

private:
    struct FeatureSpec {
        QString id;
        QString name;
        QString glyph;
        QString desc;
        bool found = false;
        bool autoOn = false;            // what Auto comes to (a module may ask to be turned on by hand)
        QString foundText;
        QString liveMode = QStringLiteral("auto");
        QString stagedMode = QStringLiteral("auto");
        QString settingsPage;
        bool isModule = false;          // an optional or drop-in module, not one of Atom's native ones
    };

    // An optional module's options as its page shows them, and their values (settings.json "modules.<id>.config")
    struct ModuleOptions {
        QVariantMap info;               // name, sections [{name, options}], looks (it has options on the Theme page too)
        QVariantMap live;
        QVariantMap staged;
    };

    struct ProbeData {
        QString version;
        QJsonObject mergedSettings;
        QVariantMap capsFound;
        QJsonArray nativeModules;
        QJsonArray optionalModules;
        QJsonObject batteryStatus;
        QJsonObject padStatus;
        QJsonObject keeperStatus;
        QJsonObject managerStatus;
        QJsonArray calendars;           // the connected ones (atom/calendars.py), without their addresses
        QJsonObject place;              // where the system says this is (atom/place.py)
    };

    static ProbeData probeSync(const QString &repoRoot);
    static FeatureSpec featureOf(const QJsonObject &mod, bool isModule);
    static ModuleOptions moduleOptionsOf(const QJsonObject &mod);
    void applyProbe(const ProbeData &data);
    void rebuildDoors(const ProbeData &data);
    void recomputeDirty();
    // One rice.py call of an Apply; `done` runs when it succeeded.
    struct Step {
        QStringList args;
        QByteArray input;
        std::function<void()> done;
        QString script = QStringLiteral("rice.py");
    };
    void lookAtCalendar(const QString &address);
    void refresh(const QString &script) const;      // one of bin/'s fetchers, now and in its own time
    void runSteps(QList<Step> steps);
    void endApply(const QString &error);

    QString m_repoRoot;
    QList<FeatureSpec> m_features;

    QVariantMap m_liveBattery;
    QVariantMap m_stagedBattery;
    QVariantMap m_livePad;
    QVariantMap m_stagedPad;
    QVariantMap m_liveKeeper;      // Game Keeper's options (settings.json "gamekeeper") + its status
    QVariantMap m_stagedKeeper;
    QVariantMap m_tuning;
    QVariantMap m_livePlace;       // {city, holidays} as settings.json has them, "" for none of one's own
    QVariantMap m_stagedPlace;
    QVariantMap m_placeInfo;       // what the page says about them
    QVariantList m_liveCalendars;
    QVariantList m_stagedCalendars;
    QVariantMap m_calendarLook;
    QMap<QString, QString> m_calendarAddresses;     // those of the fresh ones: id -> address, until they're saved
    int m_calendarAsked = 0;       // the newest look: an older answer is dropped
    int m_cityLookup = 0;          // the newest one: an older answer is dropped
    QMap<QString, ModuleOptions> m_modules;
    QVariantMap m_doors;
    bool m_dirty = false;
    bool m_busy = false;
    int m_probe = 0;               // the newest reload(): an older answer is dropped
};
