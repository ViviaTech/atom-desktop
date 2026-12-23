#pragma once
// Marks a window's Wayland surface as allowed above the lock screen through KWin's
// kde_lockscreen_overlay_v1 protocol (which org.kde.plasmashell.desktop already authorizes).
// Used exclusively by the dedicated on-screen keyboard window (KeyboardWindow.qml) — never by
// SheetWindow or any surface that shows user data, panels, or notifications.
//
// KWin requires allow(wl_surface) to be sent AFTER the shell window exists (LayerShell configure)
// and BEFORE the first buffer commit (while unmapped; calling it on a mapped surface is a fatal
// protocol error). QEvent::Expose with isExposed() == true lands in that exact window on QtWayland.
//
//   LockScreenOverlay { window: win }
#include <QObject>
#include <QPointer>
#include <QQuickWindow>
#include <QtQml/qqmlregistration.h>

struct wl_surface;

class LockScreenOverlay : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickWindow *window READ window WRITE setWindow NOTIFY windowChanged)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)

public:
    explicit LockScreenOverlay(QObject *parent = nullptr);
    ~LockScreenOverlay() override;

    QQuickWindow *window() const { return m_window; }
    void setWindow(QQuickWindow *window);
    bool available() const;

    bool eventFilter(QObject *watched, QEvent *event) override;

Q_SIGNALS:
    void windowChanged();
    void availableChanged();

private:
    struct ::wl_surface *currentSurface() const;
    void allowIfUnseen();

    QPointer<QQuickWindow> m_window;
    struct ::wl_surface *m_seenSurface = nullptr;
};
