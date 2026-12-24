// Atom's keys for the page "Atom's keys": what `rice.py keys` says of them, and a new one as it's pressed (KDE's recorder:
// while it listens, KWin's own shortcuts rest).
#pragma once

#include <KKeySequenceRecorder>
#include <QObject>
#include <QPointer>
#include <QStringList>
#include <QVariantList>
#include <QWindow>
#include <functional>

class QJsonObject;

class AtomKeys : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QVariantList rows READ rows NOTIFY rowsChanged)
    Q_PROPERTY(bool loaded READ loaded NOTIFY rowsChanged)
    Q_PROPERTY(QString error READ error NOTIFY rowsChanged)
    Q_PROPERTY(QString catching READ catching NOTIFY catchingChanged)      // the row listening for its new keys ("": none)
    Q_PROPERTY(QStringList held READ held NOTIFY heldChanged)              // what is held down so far

public:
    explicit AtomKeys(const QString &repoRoot, QObject *parent = nullptr);

    QVariantList rows() const { return m_rows; }
    bool loaded() const { return m_loaded; }
    QString error() const { return m_error; }
    QString catching() const { return m_catching; }
    QStringList held() const { return m_held; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void listen(const QString &id, QWindow *window);
    Q_INVOKABLE void stop();
    Q_INVOKABLE void give(const QString &id, int code, bool take);         // 0: none
    Q_INVOKABLE void reset(const QString &id);                              // "": all of them
    Q_INVOKABLE void run(const QString &id);
    Q_INVOKABLE QStringList words(int code) const;                          // ["Meta", "Shift", "W"], in the system's language

Q_SIGNALS:
    void rowsChanged();
    void catchingChanged();
    void heldChanged();
    void given(const QString &id, int code);
    void inUse(const QString &id, int code, const QStringList &holders);
    void refused(const QString &id, const QString &why);
    void keptBack(const QVariantList &kept);        // after a reset: [name, key, who has it]

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void ask(const QStringList &args, std::function<void(const QJsonObject &)> then);
    void hold(const QStringList &held);

    QString m_repoRoot;
    QVariantList m_rows;
    QString m_error;
    bool m_loaded = false;
    int m_asked = 0;                // the newest refresh(): an older answer is dropped
    KKeySequenceRecorder m_recorder;
    QPointer<QWindow> m_window;
    QString m_catching;
    QStringList m_held;
};
