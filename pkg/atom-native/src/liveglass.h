#pragma once
// Live glass: KWin draws Atom's liquid glass over what lies behind a window, other windows included, through
// Atom's own atom_glass_v1 protocol (pkg/atom-glass: the KWin effect, the protocol, and the glass shader it
// makes from qml/Atom/liquid_glass.frag).
//
//   LiveGlass.available                 KWin draws glass (the atom_glass effect is loaded)
//   GlassShape { glass: aLiquidGlass }  the glass of that LiquidGlass, drawn by KWin (LiquidGlassLive.qml)
//
// A GlassShape reads its LiquidGlass's place on the window and every input of the shader, by name (the names
// come from liquid_glass.frag through glass_shader.py, so they can't drift), and sends them for the frame that
// draws it: in that frame's sync (render thread, GUI thread blocked: Qt's ShaderEffect reads its own uniforms
// there too), ahead of the frame's commit, which applies both together (as BlurBehind does). A window's shapes
// go out together, and only when they changed. LiquidGlass draws nothing itself meanwhile, and the window must
// draw nothing under it (KWin draws the glass first, then the window over it).
#include <QByteArray>
#include <QList>
#include <QMetaProperty>
#include <QMutex>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QtQml/qqmlregistration.h>
#include <vector>

class LiveGlass : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(bool lockScreen READ lockScreen NOTIFY availableChanged)

public:
    explicit LiveGlass(QObject *parent = nullptr);
    bool available() const;
    bool lockScreen() const;

Q_SIGNALS:
    void availableChanged();
};

class GlassShape : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickItem *glass READ glass WRITE setGlass NOTIFY glassChanged)

public:
    explicit GlassShape(QQuickItem *parent = nullptr);
    ~GlassShape() override;

    QQuickItem *glass() const { return m_glass; }
    void setGlass(QQuickItem *glass);

    // Appends this shape's record (atom_glass_v1 layout 1) to `out`: false when it shows nothing now.
    // The sync only (GUI thread blocked).
    bool record(std::vector<float> &out) const;

Q_SIGNALS:
    void glassChanged();

protected:
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private Q_SLOTS:
    void touched();

private:
    void attach(QQuickWindow *window);

    QPointer<QQuickItem> m_glass;
    std::vector<QMetaProperty> m_props;     // the shader's inputs on m_glass, in the record's order
    QPointer<QQuickWindow> m_window;        // the window it is registered with
};
