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
#include <QVector2D>
#include <QVector4D>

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
    GLuint m_passHandle = 0;
    std::unique_ptr<KWin::GLFramebuffer> m_pass;
};

} // namespace AtomGlass
