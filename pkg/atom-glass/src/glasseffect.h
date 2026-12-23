/*
    Atom's liquid glass, drawn by KWin over what lies behind a window: other windows included.

    A client (Atom's shell, through Atom.Native's GlassShape) lists a surface's glass shapes with the
    atom_glass_v1 protocol: where each is and every input of qml/Atom/liquid_glass.frag. When KWin
    draws that window, this effect first copies what it has composited behind the shapes into a
    mipmapped texture, then draws each shape with the same shader Qt draws LiquidGlass with (made
    from the .frag at build time: glass_shader.py; painter.h), then lets the window draw over it.
    The client leaves those parts of its own buffer clear.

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

#include "compat.h"
#include "painter.h"

#include "core/rect.h"
#include "core/region.h"

#include <QLoggingCategory>

#include <memory>
#include <unordered_map>
#include <vector>

Q_DECLARE_LOGGING_CATEGORY(ATOM_GLASS)

namespace KWin
{
class LogicalOutput;
class SurfaceInterface;
}

namespace AtomGlass
{

class Manager;
class MaterialUnderlay;

class GlassEffect : public UnderEffect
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
    void drawUnder(const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport, KWin::EffectWindow *w,
                   const KWin::Region &deviceRegion, const KWin::WindowPaintData &data) override;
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
    // What draws the screens of one GPU: its shaders and textures live in that GPU's context.
    struct Gpu
    {
        ~Gpu();

        std::shared_ptr<KWin::EglContext> context;
        std::unique_ptr<Painter> painter;           // (none: the glass's shaders didn't build)
        std::unique_ptr<MaterialUnderlay> material;
    };
    Gpu *gpuOf(const std::shared_ptr<KWin::EglContext> &context);

    struct WindowData
    {
        std::unique_ptr<KWin::BackgroundEffectItem> item;
        std::unordered_map<KWin::RenderView *, Behind> views;
    };

    void update(KWin::EffectWindow *w);
    void forget(KWin::EffectWindow *w);
    void releaseUnused();
    void paint(const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport, KWin::EffectWindow *w,
               const KWin::Region &deviceRegion, const KWin::WindowPaintData &data);
    // Copies what KWin has drawn so far under `need` (logical px, within `clip`) into the window's picture
    // for this view: only what this frame repaints. nullptr: no picture to draw from.
    Behind *capture(WindowData &window, const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport,
                    const KWin::Rect &need, const KWin::Rect &clip, const KWin::Region &deviceRegion);

    // Liquid glass windows (see above).
    KWin::LogicalOutput *currentScreen() const;
    // The window's frame on the screen as it is drawn (logical px).
    static KWin::RectF liquidRect(KWin::EffectWindow *w, const KWin::WindowPaintData &data);
    void scheduleLiquid();
    void refreshLiquid();
    void forgetLiquid(KWin::EffectWindow *w);

    std::unique_ptr<Manager> m_manager;
    std::vector<std::unique_ptr<Gpu>> m_gpus;       // the main one first; another when a screen of its is first drawn
    // The one that draws now (between frames the main one: every GPU's materials know the same contract).
    Gpu *m_gpu = nullptr;
    KWin::RenderView *m_currentView = nullptr;
    KWin::LogicalOutput *m_currentScreen = nullptr;
    std::unordered_map<KWin::EffectWindow *, WindowData> m_windows;
    std::unordered_map<KWin::EffectWindow *, WindowData> m_liquid;   // windows wearing liquid glass
    bool m_liquidQueued = false;
};

} // namespace AtomGlass
