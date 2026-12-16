#include "singleinstance.h"

#include <KWindowSystem>

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDir>
#include <QFile>
#include <QStandardPaths>
#include <QTimer>
#include <QWindow>

namespace {
const QString kService = QStringLiteral("org.viviatech.AtomSettings");
const QString kPath = QStringLiteral("/Settings");
const QString kIface = QStringLiteral("org.viviatech.AtomSettings");
} // namespace

SingleInstance::SingleInstance(QObject *parent)
    : QObject(parent)
{
}

bool SingleInstance::claim()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return true;                    // no session bus: nothing to share, just run
    }
    // DontQueueService: either we own it now or someone else already does
    const auto reply = bus.interface()->registerService(kService, QDBusConnectionInterface::DontQueueService,
                                                        QDBusConnectionInterface::DontAllowReplacement);
    if (!reply.isValid() || reply.value() != QDBusConnectionInterface::ServiceRegistered) {
        return false;
    }
    bus.registerObject(kPath, this, QDBusConnection::ExportScriptableSlots);
    return true;
}

bool SingleInstance::forward(const QStringList &args) const
{
    QDBusMessage msg = QDBusMessage::createMethodCall(kService, kPath, kIface, QStringLiteral("Open"));
    msg << args << qEnvironmentVariable("XDG_ACTIVATION_TOKEN");
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 3000);
    return reply.type() == QDBusMessage::ReplyMessage;
}

void SingleInstance::Open(const QStringList &args, const QString &token)
{
    // after the D-Bus reply: the caller quits at once, and the page switch may open a confirm sheet
    QTimer::singleShot(0, this, [this, args, token]() {
        Q_EMIT openRequested(args);
        raise(token);
    });
}

void SingleInstance::raise(const QString &token)
{
    if (!m_window) {
        return;
    }
    m_window->show();
    if (!token.isEmpty()) {
        KWindowSystem::setCurrentXdgActivationToken(token);
        KWindowSystem::activateWindow(m_window);
        return;
    }
    if (KWindowSystem::isPlatformWayland()) {
        raiseThroughKWin();
    } else {
        m_window->raise();
        m_window->requestActivate();
    }
}

void SingleInstance::raiseThroughKWin()
{
    // KWin activates (and unminimizes) whatever a script asks for: our own window, found by pid
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    const QString tag = QStringLiteral("AtomSettingsRaise%1").arg(QCoreApplication::applicationPid());
    const QString path = QDir(dir.isEmpty() ? QDir::tempPath() : dir).filePath(tag + QStringLiteral(".js"));
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        return;
    }
    f.write(QStringLiteral("for (const w of workspace.windowList()) {\n"
                           "    if (w.pid === %1 && w.normalWindow) { workspace.activeWindow = w; break; }\n"
                           "}\n").arg(QCoreApplication::applicationPid()).toUtf8());
    f.close();

    QDBusConnection bus = QDBusConnection::sessionBus();
    const QString kwin = QStringLiteral("org.kde.KWin");
    QDBusMessage unload = QDBusMessage::createMethodCall(kwin, QStringLiteral("/Scripting"),
                                                         QStringLiteral("org.kde.kwin.Scripting"),
                                                         QStringLiteral("unloadScript"));
    unload << tag;
    bus.call(unload, QDBus::Block, 1000);           // a leftover from an earlier raise would block the name

    QDBusMessage load = QDBusMessage::createMethodCall(kwin, QStringLiteral("/Scripting"),
                                                       QStringLiteral("org.kde.kwin.Scripting"),
                                                       QStringLiteral("loadScript"));
    load << path << tag;
    const QDBusReply<int> id = bus.call(load, QDBus::Block, 1000);
    if (id.isValid() && id.value() >= 0) {
        QDBusMessage run = QDBusMessage::createMethodCall(kwin, QStringLiteral("/Scripting/Script%1").arg(id.value()),
                                                          QStringLiteral("org.kde.kwin.Script"),
                                                          QStringLiteral("run"));
        bus.call(run, QDBus::Block, 1000);
    }
    // KWin reads the file off its main thread after run(): unload and delete it a moment later
    QTimer::singleShot(1500, this, [unload, path]() {
        QDBusConnection::sessionBus().call(unload, QDBus::NoBlock);
        QFile::remove(path);
    });
}
