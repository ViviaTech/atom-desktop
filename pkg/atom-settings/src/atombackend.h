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

    Q_PROPERTY(QVariantMap values READ values NOTIFY valuesChanged)
    Q_PROPERTY(QVariantList features READ features NOTIFY valuesChanged)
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

    QVariantMap values() const;         // every setting of Atom's by its name ("pad.speed"), as it is with what's changed here
    QVariantList features() const;
    QVariantMap keeper() const { return m_keeper; }     // what Game Keeper knows: steam, nvidia, driver, lastCheck, proton, games
    QVariantMap tuning() const { return m_tuning; }
    QVariantMap place() const;          // the weather's city and the holidays' region (staged), and what they come to
    QVariantList calendars() const { return m_stagedCalendars; }       // {id, name, server, ok, error, events; fresh, gone: to apply}
    QVariantMap calendarLook() const { return m_calendarLook; }         // the address typed last: {looking, error, text}
    QVariantMap modules() const { return m_modules; }       // the optional modules' pages: {id: {name, sections [{name, options}], looks}}
    QVariantMap doors() const { return m_doors; }
    bool dirty() const { return m_dirty; }
    bool busy() const { return m_busy; }

    Q_INVOKABLE void reload();
    Q_INVOKABLE void set(const QString &path, const QVariant &value);
    Q_INVOKABLE void tuneGame(const QString &appid, bool on);
    Q_INVOKABLE void setCity(const QString &text);          // looked up first; "" is the time zone's
    Q_INVOKABLE void setHolidays(const QString &text);      // a country or region by name or code; "" the system's, "none"
    Q_INVOKABLE void connectCalendar(const QString &address);           // looked at first; what isn't a calendar isn't kept
    Q_INVOKABLE void removeCalendar(const QString &id, bool remove);
    Q_INVOKABLE void applyChanges();
    Q_INVOKABLE void discardChanges();
    Q_INVOKABLE void openCustomize(const QString &place = QString());      // "wall", "addons/ID"; "": the desktop taken apart
    Q_INVOKABLE void openManagerDoor(const QString &section = QStringLiteral("updates"));

Q_SIGNALS:
    void valuesChanged();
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
        QString settingsPage;
        bool isModule = false;          // an optional or drop-in module, not one of Atom's native ones
    };

    struct ProbeData {
        QString version;
        QString channel;
        QVariantMap values;             // every setting's, by its name (atom/options)
        QJsonArray nativeModules;
        QJsonArray optionalModules;
        QJsonObject padStatus;
        QJsonObject keeperStatus;
        QJsonObject managerStatus;
        QJsonArray calendars;           // the connected ones (atom/calendars.py), without their addresses
        QJsonObject place;              // where the system says this is (atom/place.py)
    };

    static ProbeData probeSync(const QString &repoRoot);
    static FeatureSpec featureOf(const QJsonObject &mod, bool isModule);
    static QVariantMap modulePageOf(const QJsonObject &mod);       // {name, sections, looks (it has options on the Customize page too)}
    void applyProbe(const ProbeData &data);
    void rebuildDoors(const ProbeData &data);
    QVariant valueOf(const QString &path) const { return m_edits.value(path, m_live.value(path)); }
    void dropSameEdits();           // an edit that's what is there already is none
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

    QVariantMap m_live;            // the settings as they are: name -> value (none until they've been read)
    QVariantMap m_edits;           // ... and what will be another from the next Apply on
    QVariantMap m_keeper;
    QVariantMap m_tuning;
    QVariantMap m_placeInfo;       // what the page says about the city and the holidays
    QVariantList m_liveCalendars;
    QVariantList m_stagedCalendars;
    QVariantMap m_calendarLook;
    QMap<QString, QString> m_calendarAddresses;     // those of the fresh ones: id -> address, until they're saved
    int m_calendarAsked = 0;       // the newest look: an older answer is dropped
    int m_cityLookup = 0;          // the newest one: an older answer is dropped
    QVariantMap m_modules;
    QVariantMap m_doors;
    bool m_dirty = false;
    bool m_busy = false;
    int m_probe = 0;               // the newest reload(): an older answer is dropped
};
