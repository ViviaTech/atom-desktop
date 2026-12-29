/*
    Draws the glass: liquid_glass.frag over a copy of what lies behind a window. Before it, only what a glass needs is
    made of that copy, and only where it changed: the mip levels it reads, and a big glass's frost, drawn ahead smaller
    (frost.h). The frost is drawn again for each glass, for the part of it this frame repaints: nothing kept between
    frames can go stale.

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include "frost.h"
#include "screen.h"

#include "core/rect.h"
#include "core/region.h"

#include <QRect>
#include <QSize>
#include <QVector2D>
#include <QVector4D>

#include <algorithm>
#include <memory>
#include <vector>

namespace KWin
{
class EglContext;
class GLFramebuffer;
class GLShader;
class GLTexture;
class RenderViewport;
}

namespace AtomGlass
{

// What lies behind a window's glass on one output, copied from the frame.
struct Behind
{
    Behind() = default;
    Behind(Behind &&) = default;
    Behind &operator=(Behind &&) = default;
    ~Behind();              // (in the context its texture is of, whichever is current)

    std::shared_ptr<KWin::EglContext> context;
    std::unique_ptr<KWin::GLTexture> texture;
    std::unique_ptr<KWin::GLFramebuffer> framebuffer;
    KWin::Rect logical;     // what it holds (logical px, global)
    KWin::Rect device;      // the same scaled to the output (device px)
    double scale = 0;
    KWin::Region valid;     // copied since it was made (logical)
    KWin::Region asked;     // repaints asked for, to fill it (once each)
    int mips = 0;           // how many mip levels are made from it ...
    QRect stale;            // ... and what was copied since (device px, from its top left)
};

// One glass to draw: where it lies on the screen (logical px), its opacity and its uniforms (kFields).
struct Draw
{
    KWin::RectF item;
    float opacity = 1;
    const float *uniforms = nullptr;
    float unitScale = 1;    // x `unit` (a scaled window scales its shapes' units)
};

// Tracks per-frame peak frost texture demand so ping-pong RGBA16F frost buffers reclaim VRAM
// conservatively after large glass windows close, without allocation thrashing.
struct FrostShrink
{
    static constexpr int kQuantum = 128;
    static constexpr int kHoldFrames = 120;
    static constexpr qint64 kAreaRatio = 4;

    QSize frameMax;
    QSize windowMax;
    int smallFrames = 0;

    static QSize quantize(const QSize &size)
    {
        const int w = std::max(1, size.width());
        const int h = std::max(1, size.height());
        return QSize(((w + kQuantum - 1) / kQuantum) * kQuantum,
                     ((h + kQuantum - 1) / kQuantum) * kQuantum);
    }

    void reset()
    {
        frameMax = QSize();
        windowMax = QSize();
        smallFrames = 0;
    }

    // Returns empty QSize to keep `current`, or the new quantized size to allocate (grow or shrink).
    QSize decide(const QSize &current, const QSize &need)
    {
        frameMax = frameMax.expandedTo(need);
        const bool fits = !current.isEmpty() && current.width() >= need.width() && current.height() >= need.height();
        if (fits) {
            if (smallFrames >= kHoldFrames) {
                const QSize target = quantize(windowMax.expandedTo(need));
                smallFrames = 0;
                windowMax = QSize();
                if (qint64(target.width()) * target.height() < qint64(current.width()) * current.height()) {
                    return target;
                }
            }
            return {};
        }
        QSize room = need;
        if (!current.isEmpty()) {
            room = room.expandedTo(current);
        }
        smallFrames = 0;
        windowMax = QSize();
        return quantize(room);
    }

    void endFrame(const QSize &current)
    {
        if (current.isEmpty() || frameMax.isEmpty()) {
            frameMax = QSize();
            return;
        }
        const qint64 curArea = qint64(current.width()) * current.height();
        const qint64 reqArea = qint64(frameMax.width()) * frameMax.height();
        if (curArea > kAreaRatio * reqArea) {
            windowMax = windowMax.expandedTo(frameMax);
            if (smallFrames < kHoldFrames) {
                ++smallFrames;
            }
        } else {
            smallFrames = 0;
            windowMax = QSize();
        }
        frameMax = QSize();
    }
};

class Painter
{
public:
    // Builds the shaders. (Needs its GPU's context current, here and in all of the rest.)
    Painter();
    ~Painter();
    bool valid() const
    {
        return m_glass.shader && m_frost.shader && m_mips.shader;
    }

    // Draws glasses from a picture, cut to this frame's repaint region.
    void draw(const KWin::RenderViewport &viewport, const ScreenColours &colours, Behind &behind,
              const std::vector<Draw> &draws, const KWin::Region &deviceRegion);
    // Called once per painted frame (no GL calls): advances frost shrink accounting.
    void endFrame();
    // Lets go of the frost's textures (no glass is left).
    void release();

private:
    // A shader with the glass's inputs: the glass itself, or its frost. Where each input is (-1: it doesn't read it).
    struct Program
    {
        std::unique_ptr<KWin::GLShader> shader;
        int mvp = -1;
        int opacity = -1;
        int itemSize = -1;
        int itemPos = -1;
        int dpr = -1;
        int backRect = -1;
        int aroundRect = -1;
        int backTex = -1;
        int aroundTex = -1;
        int page = -1;
        ScreenUniforms screen;
        std::vector<int> fields;    // kFields'
        int frostTex = -1;          // frost.glsl's own
        int frost = -1;
        int frostSize = -1;
        int stage = -1;
        int points = -1;
        int lod = -1;
        int sigma = -1;
        int reach = -1;

        void build(const char *vertex, const char *fragment);
        void set(const Draw &draw, const Behind &behind, const ScreenColours &colours) const;
    };
    struct
    {
        std::unique_ptr<KWin::GLShader> shader;
        int backTex = -1;
        int size = -1;
        int from = -1;
    } m_mips;

    // Where a glass's frost lies in its texture (frost.glsl's atomFrost).
    struct Frost
    {
        FrostPlan plan;
        QVector4D place;
    };

    void makeMips(Behind &behind, int depth);
    // Draws the frost of the part of a glass (device px, from its top left) that is about to be drawn.
    bool drawFrost(const Draw &draw, const Behind &behind, const ScreenColours &colours, const QRectF &part, Frost *frost);
    bool frostTextures(const QSize &size);
    // A pass over part of a texture's level, by the shader that's set.
    void pass(KWin::GLTexture *into, int level, const QRect &part);

    Program m_glass;
    Program m_frost;
    std::unique_ptr<KWin::GLTexture> m_frostTextures[2];
    FrostShrink m_frostShrink;
    GLuint m_passHandle = 0;
    std::unique_ptr<KWin::GLFramebuffer> m_pass;
};

} // namespace AtomGlass
