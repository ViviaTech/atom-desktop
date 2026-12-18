#pragma once
// KWin's blur behind part of a window: the rounded rects in `shapes` (window coordinates, logical px).
//
//   BlurBehind { window: sheetWindow; shapes: [{ x: s.x, y: s.y, width: s.width, height: s.height, radius: 24 }] }
//
// Bind `shapes` to an animated shape and the blur follows it, frame by frame: while the blur is on, a new
// shape goes out in the sync of the frame that draws it (render thread, GUI thread blocked), so KWin gets
// each region with its own frame. Sent from the event loop it went one frame EARLY: Qt advances the
// animations for the next frame while the render thread is still drawing this one, and the blur ran ahead
// of the glass. Switching it on or off goes through the event loop. An empty list (or enabled: false)
// removes the blur.
//
// keep: true, for a window whose owner also sets its blur: Plasma's panel window switches blur OFF whenever it
// re-masks itself (PanelView::updateMask() with NoBackground: resizes, theme changes, its own opacity flips).
// The blur is then put back at every frame the window draws (GUI thread, after its animations: KWindowEffects
// returns at once while its region is unchanged), so it is off for a frame at most.
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QQuickWindow>
#include <QRegion>
#include <QVariantList>
#include <atomic>
#include <QtQml/qqmlregistration.h>

class BlurBehind : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickWindow *window READ window WRITE setWindow NOTIFY windowChanged)
    Q_PROPERTY(QVariantList shapes READ shapes WRITE setShapes NOTIFY shapesChanged)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(bool keep READ keep WRITE setKeep NOTIFY keepChanged)

public:
    explicit BlurBehind(QObject *parent = nullptr);
    ~BlurBehind() override;

    QQuickWindow *window() const { return m_window; }
    void setWindow(QQuickWindow *window);
    QVariantList shapes() const { return m_shapes; }
    void setShapes(const QVariantList &shapes);
    bool enabled() const { return m_enabled; }
    void setEnabled(bool enabled);
    bool keep() const { return m_keep; }
    void setKeep(bool keep);

Q_SIGNALS:
    void windowChanged();
    void shapesChanged();
    void enabledChanged();
    void keepChanged();

private:
    void schedule();
    void apply();
    void sync();
    void reassert();

    QPointer<QQuickWindow> m_window;
    QVariantList m_shapes;
    QMutex m_mutex;                 // m_region / m_dirty, read in the render thread's sync
    QRegion m_region;               // made from m_shapes in the GUI thread (they may hold JS values)
    bool m_dirty = false;
    bool m_enabled = true;
    bool m_pending = false;
    bool m_keep = false;
    std::atomic<bool> m_live{false}; // the blur is on (set from the event loop): the sync may move it
};
