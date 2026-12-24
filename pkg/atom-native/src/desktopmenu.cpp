#include "desktopmenu.h"

#include <QAction>
#include <QActionEvent>
#include <QApplication>
#include <QIcon>
#include <QJSEngine>
#include <QRectF>
#include <QScreen>

namespace
{
QAction *actionOf(QObject *o, const char *method, const QString &name)
{
    QAction *a = nullptr;
    if (o) {
        QMetaObject::invokeMethod(o, method, Qt::DirectConnection, Q_RETURN_ARG(QAction *, a), Q_ARG(QString, name));
    }
    return a;
}
bool isDesktop(QObject *c)
{
    const QVariant form = c->property("formFactor");        // Plasma::Types::Planar: a desktop, no panel
    return c->inherits("Plasma::Containment") && form.isValid() && form.toInt() == 0;
}
}

DesktopMenu::DesktopMenu(QObject *parent)
    : QObject(parent)
{
    // the menu comes up in the same click; past this it isn't coming
    m_window.setSingleShot(true);
    m_window.setInterval(250);
    connect(&m_window, &QTimer::timeout, this, &DesktopMenu::stop);
}

DesktopMenu *DesktopMenu::create(QQmlEngine *, QJSEngine *)
{
    static DesktopMenu *m = new DesktopMenu;    // one per process, like Bus
    QJSEngine::setObjectOwnership(m, QJSEngine::CppOwnership);
    return m;
}

void DesktopMenu::follow(QObject *corona)
{
    if (!corona || corona == m_corona || !corona->inherits("Plasma::Corona")) {
        return;
    }
    m_corona = corona;
    connect(corona, SIGNAL(containmentAdded(Plasma::Containment*)), this, SLOT(desktops()));
    desktops();
}

void DesktopMenu::desktops()
{
    if (!m_corona) {
        return;
    }
    for (QObject *c : m_corona->children()) {
        if (c->inherits("Plasma::Containment")) {
            connect(c, SIGNAL(contextualActionsAboutToShow()), this, SLOT(aboutToOpen()), Qt::UniqueConnection);
        }
    }
}

void DesktopMenu::aboutToOpen()
{
    if (!sender() || !isDesktop(sender()) || m_entries.isEmpty()) {
        return;
    }
    stop();
    m_desktop = sender();
    qApp->installEventFilter(this);
    m_window.start();
}

void DesktopMenu::stop()
{
    m_window.stop();
    qApp->removeEventFilter(this);
    for (const QPointer<QMenu> &m : std::as_const(m_menus)) {
        if (m) {
            disconnect(m, &QMenu::aboutToShow, this, nullptr);
        }
    }
    m_menus.clear();
}

bool DesktopMenu::eventFilter(QObject *o, QEvent *e)
{
    if (e->type() == QEvent::ActionAdded) {
        if (auto *menu = qobject_cast<QMenu *>(o); menu && !m_menus.contains(menu)) {
            m_menus.append(menu);
            // (before it's measured and shown: it opens at its final size)
            connect(menu, &QMenu::aboutToShow, this, [this, menu] { rewrite(menu); });
        }
    }
    return false;
}

void DesktopMenu::rewrite(QMenu *menu)
{
    if (!m_desktop) {
        return;
    }
    QList<QAction *> theirs;
    for (const char *name : {"add widgets", "configure", "edit mode", "desktop edit mode"}) {      // (its own or everybody's)
        for (QAction *a : {actionOf(m_desktop, "internalAction", QLatin1String(name)), actionOf(m_corona, "action", QLatin1String(name))}) {
            if (a && menu->actions().contains(a) && !theirs.contains(a)) {
                theirs.append(a);
            }
        }
    }
    if (theirs.isEmpty()) {
        return;
    }
    // the screen, and the Atom bar on it
    const QVariant at = m_desktop->property("screen");
    int bar = 0;
    for (QObject *c : m_corona ? m_corona->children() : QObjectList()) {
        if (c->property("pluginName").toString() == QLatin1String("com.viviatech.bar") && c->property("screen") == at && !c->property("immutable").toBool()) {
            bar = c->property("id").toInt();
            break;
        }
    }
    QString screen;
    const QPoint middle = m_desktop->property("screenGeometry").toRectF().center().toPoint();
    if (QScreen *s = QGuiApplication::screenAt(middle)) {
        screen = s->name();
    }

    QAction *first = nullptr;       // where KDE's own started
    const QList<QAction *> before = menu->actions();
    for (QAction *a : before) {
        if (theirs.contains(a)) {
            first = a;
            break;
        }
    }
    menu->insertSeparator(first);
    for (const QVariant &v : std::as_const(m_entries)) {
        const QVariantMap entry = v.toMap();
        const QString id = entry.value(QStringLiteral("id")).toString();
        if (id == QLatin1String("taskbar") && !bar) {
            continue;
        }
        auto *a = new QAction(QIcon::fromTheme(entry.value(QStringLiteral("icon")).toString()), entry.value(QStringLiteral("text")).toString(), menu);
        connect(a, &QAction::triggered, this, [this, id, screen, bar] { Q_EMIT chosen(id, screen, bar); });
        menu->insertAction(first, a);
    }
    auto *more = new QMenu(m_plasmaText, menu);
    more->setIcon(QIcon::fromTheme(QStringLiteral("plasma")));
    const QList<QAction *> all = menu->actions();
    for (QAction *a : all) {
        if (theirs.contains(a)) {
            menu->removeAction(a);
            more->addAction(a);
        }
    }
    menu->addSeparator();
    menu->addMenu(more);

    QStringList texts;
    const QList<QAction *> now = menu->actions();
    for (QAction *a : now) {
        if (a->isVisible()) {
            texts.append(a->isSeparator() ? QString() : a->text());
        }
    }
    Q_EMIT opened(texts);
}
