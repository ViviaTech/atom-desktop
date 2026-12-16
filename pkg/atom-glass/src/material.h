/*
    Window material underlays: reads window-materials.json (atom/materials.py) and draws each
    output's material behind translucent app windows with qml/Atom/material.frag.

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include "core/rect.h"
#include "core/region.h"

#include <QByteArray>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QHashFunctions>
#include <QObject>
#include <QSet>
#include <QString>
#include <QTimer>
#include <QVector4D>

#include <memory>
#include <unordered_map>
#include <unordered_set>

namespace KWin
{
class EffectWindow;
class GLShader;
class GLTexture;
class LogicalOutput;
class RenderViewport;
class WindowPaintData;
}

namespace AtomGlass
{

class MaterialUnderlay : public QObject
{
    Q_OBJECT

public:
    explicit MaterialUnderlay(QObject *parent = nullptr);
    ~MaterialUnderlay() override;

    bool isActive() const
    {
        return m_shader && m_hasActive;
    }

    // Recomputes maximized/tiled corner states if windows or outputs changed since the last frame.
    void prepareFrame();

    // Window / screen lifecycle notifications (keep maximized/tiled corner state in sync).
    void watchWindow(KWin::EffectWindow *w);
    void forgetWindow(KWin::EffectWindow *w);
    void markCornersDirty();

    // Draws this output's material underlay behind w (before w itself is drawn).
    void paint(const KWin::RenderViewport &viewport, KWin::LogicalOutput *screen, KWin::EffectWindow *w,
               const KWin::Region &deviceRegion, const KWin::WindowPaintData &data);

    // Liquid glass windows: the output wears "Liquid glass" (`liquid` in the contract), and GlassEffect
    // draws a liquid glass card (card.h) under each translucent window there, over what lies behind it.
    struct LiquidLook
    {
        bool dark = true;
        float radius = 14.0f;   // logical px, as the window is drawn (< 0: square corners)
        float frost = 3.0f;     // the frost's deviation (logical px)
        float frostEdge = 1.0f; // x the frost at the rim
        float tint = -1.0f;     // the tint's share (< 0: the card's own)
    };
    // Whether w wears liquid glass on this output now, and how.
    bool liquidFor(KWin::LogicalOutput *screen, KWin::EffectWindow *w, double scale, LiquidLook *look) const;
    // Whether w could wear liquid glass on some output (for the repaint helper GlassEffect keeps).
    bool liquidCandidate(KWin::EffectWindow *w) const;
    bool hasLiquid() const
    {
        return m_shader && m_hasLiquid;
    }

Q_SIGNALS:
    // The contract was read again.
    void changed();

private:
    struct OutputMaterial
    {
        int mode = -1;
        bool liquid = false;
        float liquidFrost = 3.0f;
        float liquidFrostEdge = 1.0f;
        float liquidTint = -1.0f;
        bool light = false;
        float veil = 0.0f;
        float grain = 0.0f;
        QString picture;
        QVector4D baseColor{0.0f, 0.0f, 0.0f, 1.0f};
        QVector4D highColor{0.0f, 0.0f, 0.0f, 1.0f};
        QVector4D colA{0.0f, 0.0f, 0.0f, 1.0f};
        QVector4D colB{0.0f, 0.0f, 0.0f, 1.0f};
        QVector4D colC{0.0f, 0.0f, 0.0f, 1.0f};
    };

    struct CachedPicture
    {
        std::unique_ptr<KWin::GLTexture> texture;
        qint64 size = -1;
        QDateTime modified;
    };

    void updateWatches();
    void scheduleReload();
    void reload(bool initial = false);
    void clearContract();
    void recomputeCorners();
    bool shouldPaint(KWin::EffectWindow *w) const;
    bool canWear(KWin::EffectWindow *w) const;
    KWin::GLTexture *pictureFor(const QString &path);
    KWin::GLTexture *dummyTexture();

    QString m_contractPath;
    QFileSystemWatcher m_watcher;
    QTimer m_reloadTimer;
    bool m_hadFile = false;
    QByteArray m_lastRaw;

    float m_radius = 14.0f;
    QSet<QString> m_exclude;
    std::unordered_map<QString, OutputMaterial> m_outputs;
    bool m_hasActive = false;
    bool m_hasLiquid = false;

    std::unique_ptr<KWin::GLShader> m_shader;
    struct
    {
        int mvp = -1;
        int opacity = -1;
        int boxSize = -1;
        int screenPos = -1;
        int screenSize = -1;
        int dpr = -1;
        int mode = -1;
        int isLight = -1;
        int veil = -1;
        int grain = -1;
        int sheen = -1;
        int radius = -1;
        int rimAlpha = -1;
        int circle = -1;
        int origin = -1;
        int baseColor = -1;
        int highColor = -1;
        int colA = -1;
        int colB = -1;
        int colC = -1;
        int rimA = -1;
        int rimB = -1;
        int picTex = -1;
    } m_loc;

    std::unordered_map<QString, CachedPicture> m_pictures;
    QSet<QString> m_failedPictures;
    std::unique_ptr<KWin::GLTexture> m_dummy;

    bool m_cornersDirty = true;
    std::unordered_set<const KWin::EffectWindow *> m_squareCorners;
};

} // namespace AtomGlass
