#include "lockscreenoverlay.h"

#include "qwayland-kde-lockscreen-overlay-v1.h"

#include <QEvent>
#include <QGuiApplication>
#include <QWaylandClientExtensionTemplate>
#include <qpa/qplatformnativeinterface.h>

namespace
{

// The global (one per process). Active on KWin Wayland when the process is authorized for
// kde_lockscreen_overlay_v1 (org.kde.plasmashell.desktop lists it in X-KDE-Wayland-Interfaces).
class Manager : public QWaylandClientExtensionTemplate<Manager, &QtWayland::kde_lockscreen_overlay_v1::destroy>,
                public QtWayland::kde_lockscreen_overlay_v1
{
public:
    Manager()
        : QWaylandClientExtensionTemplate(1)
    {
        initialize();
    }
    static Manager *instance()
    {
        static Manager *manager = QGuiApplication::platformName().startsWith(QLatin1String("wayland")) ? new Manager : nullptr;
        return manager;
    }
};

} // namespace

LockScreenOverlay::LockScreenOverlay(QObject *parent)
    : QObject(parent)
{
    if (Manager *manager = Manager::instance()) {
        connect(manager, &QWaylandClientExtension::activeChanged, this, &LockScreenOverlay::availableChanged);
    }
}

LockScreenOverlay::~LockScreenOverlay()
{
    if (m_window) {
        m_window->removeEventFilter(this);
        disconnect(m_window, nullptr, this, nullptr);
    }
}

bool LockScreenOverlay::available() const
{
    Manager *manager = Manager::instance();
    return manager && manager->isActive();
}

void LockScreenOverlay::setWindow(QQuickWindow *window)
{
    if (m_window == window) {
        return;
    }
    if (m_window) {
        m_window->removeEventFilter(this);
        disconnect(m_window, nullptr, this, nullptr);
    }
    m_window = window;
    m_seenSurface = nullptr;
    if (m_window) {
        m_window->installEventFilter(this);
        // On QtWayland, setVisible(false) resets and destroys the wl_surface without sending
        // QEvent::PlatformSurface, and the next show may reuse the same address. Clear our record
        // on hide so every new wl_surface gets allow() before its first buffer commits.
        connect(m_window, &QWindow::visibleChanged, this, [this](bool visible) {
            if (!visible) {
                m_seenSurface = nullptr;
            }
        });
        // Never call allow() on a window that is already mapped (fatal invalid_surface_state error).
        if (m_window->isExposed()) {
            m_seenSurface = currentSurface();
        }
    }
    Q_EMIT windowChanged();
}

struct ::wl_surface *LockScreenOverlay::currentSurface() const
{
    if (!m_window) {
        return nullptr;
    }
    auto *native = QGuiApplication::platformNativeInterface();
    return static_cast<struct ::wl_surface *>(native ? native->nativeResourceForWindow("surface", m_window) : nullptr);
}

void LockScreenOverlay::allowIfUnseen()
{
    struct ::wl_surface *surface = currentSurface();
    if (!surface || surface == m_seenSurface) {
        return;
    }
    // Record immediately so we never send allow() twice or after the first frame commits.
    m_seenSurface = surface;
    Manager *manager = Manager::instance();
    if (manager && manager->isActive() && manager->object()) {
        manager->allow(surface);
    }
}

bool LockScreenOverlay::eventFilter(QObject *watched, QEvent *event)
{
    if (watched != m_window) {
        return false;
    }
    if (event->type() == QEvent::PlatformSurface || event->type() == QEvent::Hide) {
        m_seenSurface = nullptr;
    } else if (event->type() == QEvent::Expose && m_window->isExposed()) {
        allowIfUnseen();
    }
    return false;
}
