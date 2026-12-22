/*
    Atom's liquid glass, drawn by KWin over what lies behind a window: other windows included.

    A client (Atom's shell, through Atom.Native's GlassShape) lists a surface's glass shapes with the
    atom_glass_v1 protocol: where each is and every input of qml/Atom/liquid_glass.frag. When KWin
    draws that window, this effect first copies what it has composited behind the shapes into a
    mipmapped texture (the mips are the blur), then draws each shape with the same shader Qt draws
    LiquidGlass with (made from the .frag at build time: glass_shader.py), then lets the window draw
    over it. The client leaves those parts of its own buffer clear.

    The copy is kept per window and per output: only the parts KWin repaints are copied again, and a
    BackgroundEffectItem makes KWin repaint the whole of it whenever anything changes behind it (what
    lies outside a frame's repaint region is the previous frame's result, glass included: copying it
    would feed the glass into itself).

    App windows on a screen whose windows material is "Liquid glass" (window-materials.json, see
    material.h) wear a liquid glass card the size of their frame (card.h: LiquidGlass.qml's card),
    drawn the same way under the translucent window. Their copy is taken in paintWindow, before any
    blur effect (better-blur force-blurs some apps) draws under the window in drawWindow: the glass
    bends the sharp picture of what lies behind, then covers the blur.

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include "screen.h"

#include "core/rect.h"
#include "core/region.h"
#include "effect/effect.h"

#include <QLoggingCategory>

#include <memory>
#include <unordered_map>
#include <vector>

Q_DECLARE_LOGGING_CATEGORY(ATOM_GLASS)

namespace KWin
{
class BackgroundEffectItem;
class GLFramebuffer;
class GLShader;
class GLTexture;
class LogicalOutput;
class RenderView;
class SurfaceInterface;
}

namespace AtomGlass
{

class Manager;
class MaterialUnderlay;

class GlassEffect : public KWin::Effect
{
    Q_OBJECT

public:
    GlassEffect();
    ~GlassEffect() override;

    static bool supported();

    void prePaintScreen(KWin::ScreenPrePaintData &data) override;
    void postPaintScreen() override;
    bool paintScreen(const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport, int mask,
                     const KWin::Region &deviceRegion, KWin::LogicalOutput *screen) override;
    void prePaintWindow(KWin::RenderView *view, KWin::EffectWindow *w, KWin::WindowPrePaintData &data) override;
    bool paintWindow(const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport, KWin::EffectWindow *w,
                     int mask, const KWin::Region &deviceRegion, KWin::WindowPaintData &data) override;
    bool drawWindow(const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport, KWin::EffectWindow *w,
                    int mask, const KWin::Region &deviceRegion, KWin::WindowPaintData &data) override;
    bool isActive() const override;
    int requestedEffectChainPosition() const override
    {
        return 22; // after the blur (20): glass over any blur a window also asks for
    }
    bool blocksDirectScanout() const override
    {
        return false;
    }

private:
    // What lies behind a window's glass on one output.
    struct ViewData
    {
        std::unique_ptr<KWin::GLTexture> texture;
        std::unique_ptr<KWin::GLFramebuffer> framebuffer;
        KWin::Rect logical;     // what it holds (logical px, global)
        KWin::Rect device;      // the same scaled to the output (device px)
        double scale = 0;
        KWin::Region valid;     // copied since it was made (logical)
        KWin::Region asked;     // repaints asked for, to fill it (once each)
    };
    struct WindowData
    {
        std::unique_ptr<KWin::BackgroundEffectItem> item;
        std::unordered_map<KWin::RenderView *, ViewData> views;
    };

    // One glass to draw: where it lies on the screen (logical px), its opacity and its uniforms (kFields).
    struct Draw
    {
        KWin::RectF item;
        float opacity = 1;
        const float *uniforms = nullptr;
        float unitScale = 1;    // x `unit` (a scaled window scales its shapes' units)
    };

    void update(KWin::EffectWindow *w);
    void forget(KWin::EffectWindow *w);
    void paint(const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport, KWin::EffectWindow *w,
               const KWin::Region &deviceRegion, const KWin::WindowPaintData &data);
    // Copies what KWin has drawn so far under `need` (logical px, within `clip`) into the window's picture
    // for this view: only what this frame repaints. nullptr: no picture to draw from.
    ViewData *capture(WindowData &window, const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport,
                      const KWin::Rect &need, const KWin::Rect &clip, const KWin::Region &deviceRegion);
    // Draws glasses from a picture, cut to this frame's repaint region.
    void drawGlass(const KWin::RenderViewport &viewport, const ScreenColours &colours, const ViewData &view, const std::vector<Draw> &draws,
                   const KWin::Region &deviceRegion);

    // Liquid glass windows (see above).
    KWin::LogicalOutput *currentScreen() const;
    // The window's frame on the screen as it is drawn (logical px).
    static KWin::RectF liquidRect(KWin::EffectWindow *w, const KWin::WindowPaintData &data);
    void scheduleLiquid();
    void refreshLiquid();
    void forgetLiquid(KWin::EffectWindow *w);

    std::unique_ptr<Manager> m_manager;
    std::unique_ptr<MaterialUnderlay> m_material;
    std::unique_ptr<KWin::GLShader> m_shader;
    struct
    {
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
        std::vector<int> fields;  // kFields' locations
    } m_loc;
    int m_unitField = -1;       // where `unit` is in a shape's uniforms (a scaled window scales it)
    int m_tintField = -1;       // ... `tint`, and `surface`
    int m_surfaceField = -1;
    KWin::RenderView *m_currentView = nullptr;
    KWin::LogicalOutput *m_currentScreen = nullptr;
    std::unordered_map<KWin::EffectWindow *, WindowData> m_windows;
    std::unordered_map<KWin::EffectWindow *, WindowData> m_liquid;   // windows wearing liquid glass
    bool m_liquidQueued = false;
};

} // namespace AtomGlass
