/*
    What one KWin calls differently from the next, in one place: 6.8 as people have it, and its git master (6.8.80,
    Plasma 6.9 to be). ATOM_KWIN is the version it's built against (60804, 60880: CMakeLists.txt).

    Through 6.8 KWin draws every screen on one GPU, in one OpenGL context. The next one draws each screen on the GPU
    it's plugged into, each in a context of its own, and there is no "KWin's context" to ask for: shaders and
    textures belong to the GPU that made them. The effect is written for that (GlassEffect::Gpu); on 6.8 it's the
    same with one GPU.

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include "core/rect.h"
#include "core/region.h"
#include "effect/effect.h"
#include "effect/effecthandler.h"
#include "opengl/eglcontext.h"
#include "scene/backgroundeffectitem.h"
#include "scene/scene.h"

#if ATOM_KWIN >= 60880
#include "compositor.h"
#include "core/renderdevice.h"
#endif

#include <memory>

namespace AtomGlass
{

// The context of the GPU KWin itself runs on, and of the one that draws `view` (nullptr: no OpenGL).
inline std::shared_ptr<KWin::EglContext> mainContext()
{
#if ATOM_KWIN >= 60880
    KWin::RenderDevice *device = KWin::Compositor::self()->primaryDevice();
    return device ? device->eglContext() : nullptr;
#else
    KWin::EglContext *context = KWin::effects->isOpenGLCompositing() ? KWin::effects->openglContext() : nullptr;
    return context ? context->shared_from_this() : nullptr;
#endif
}

inline std::shared_ptr<KWin::EglContext> contextOf(KWin::RenderView *view)
{
#if ATOM_KWIN >= 60880
    if (view && view->renderDevice()) {
        return view->renderDevice()->eglContext();
    }
#else
    Q_UNUSED(view)
#endif
    return mainContext();
}

// What KWin repaints whole when anything changes under it (window-local).
inline void setReach(KWin::BackgroundEffectItem *item, const KWin::RectF &reach)
{
#if ATOM_KWIN >= 60880
    item->setEffectRegion(KWin::RegionF(reach));
#else
    item->setEffectBoundingRect(reach);
#endif
}

// An effect that draws under windows, whatever KWin's drawWindow takes.
class UnderEffect : public KWin::Effect
{
protected:
    // Draws what goes under w; KWin draws w itself right after.
    virtual void drawUnder(const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport, KWin::EffectWindow *w,
                           const KWin::Region &deviceRegion, const KWin::WindowPaintData &data) = 0;

private:
#if ATOM_KWIN >= 60880
    bool drawWindow(KWin::RenderDevice *device, const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport,
                    KWin::EffectWindow *w, int mask, const KWin::Region &deviceRegion, KWin::WindowPaintData &data) final
    {
        drawUnder(renderTarget, viewport, w, deviceRegion, data);
        return KWin::effects->drawWindow(device, renderTarget, viewport, w, mask, deviceRegion, data);
    }
#else
    bool drawWindow(const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport, KWin::EffectWindow *w,
                    int mask, const KWin::Region &deviceRegion, KWin::WindowPaintData &data) final
    {
        drawUnder(renderTarget, viewport, w, deviceRegion, data);
        return KWin::effects->drawWindow(renderTarget, viewport, w, mask, deviceRegion, data);
    }
#endif
};

} // namespace AtomGlass
