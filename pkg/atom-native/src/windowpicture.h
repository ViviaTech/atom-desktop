#pragma once
// A window's live picture, with its transparency: what KWin streams of it over PipeWire, drawn as a texture that stays on the
// graphics card (KPipeWire's item asks for an opaque picture first, so glass and shadows come out black).
//
//   ScreencastingRequest { id: ask; uuid: "the window's internalId in KWin" }          (org.kde.taskmanager)
//   WindowPicture { nodeId: ask.nodeId; width: ...; height: ... }
//
// It fills the item. While the item isn't visible KWin doesn't draw it. `ready`: the first picture is there; `streamSize`: its
// size in pixels. A card that can't take KWin's buffers gets the picture through memory: slower, the same to look at.
#include <QImage>
#include <QQuickItem>
#include <QSize>
#include <QtQml/qqmlregistration.h>

#include <pipewire/pipewire.h>
#include <spa/param/video/raw.h>

class WindowPicture : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(uint nodeId READ nodeId WRITE setNodeId NOTIFY nodeIdChanged)
    Q_PROPERTY(int maxFps READ maxFps WRITE setMaxFps NOTIFY maxFpsChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(QSize streamSize READ streamSize NOTIFY readyChanged)

public:
    explicit WindowPicture(QQuickItem *parent = nullptr);
    ~WindowPicture() override;

    uint nodeId() const { return m_node; }
    void setNodeId(uint node);
    int maxFps() const { return m_maxFps; }
    void setMaxFps(int fps);
    bool ready() const { return m_ready; }
    QSize streamSize() const { return m_size; }

    // one picture as it came: its parts on the card (a compressed one has several), or its pixels
    struct Frame {
        struct Plane {
            int fd = -1;
            uint32_t offset = 0;
            uint32_t stride = 0;
        };
        QList<Plane> planes;
        uint64_t modifier = 0;
        QSize size;
        QImage image;
    };

Q_SIGNALS:
    void nodeIdChanged();
    void maxFpsChanged();
    void readyChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *data) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private:
    void begin();
    void end();
    void again();
    void negotiated(const spa_pod *format);
    void take();
    void dropFrame();
    static const pw_stream_events *events();

    uint m_node = 0;
    int m_maxFps = 60;
    bool m_ready = false;
    QSize m_size;
    bool m_asked = false;               // the card was asked what it takes (on the render thread, the only one that can)
    QList<uint64_t> m_modifiers;        // ... and this is it; none: pictures come through memory
    pw_stream *m_stream = nullptr;
    spa_hook m_hook{};
    spa_video_info_raw m_format{};
    Frame m_frame;                      // the newest, until it's drawn
    bool m_fresh = false;
};
