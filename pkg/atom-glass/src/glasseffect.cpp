/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#include "glasseffect.h"
#include "atom-glass-shader.h"
#include "card.h"
#include "guard.h"
#include "material.h"
#include "protocol.h"

#include "core/rendertarget.h"
#include "core/renderviewport.h"
#include "effect/effecthandler.h"
#include "effect/effectwindow.h"
#include "opengl/eglcontext.h"
#include "opengl/glframebuffer.h"
#include "opengl/glshader.h"
#include "opengl/glshadermanager.h"
#include "opengl/gltexture.h"
#include "opengl/glvertexbuffer.h"
#include "scene/backgroundeffectitem.h"
#include "scene/scene.h"
#include "utils/version.h"
#include "wayland/surface.h"

#include <QLoggingCategory>
#include <QMatrix4x4>
#include <QVector2D>
#include <QVector4D>

#include <cmath>
#include <unordered_set>

Q_LOGGING_CATEGORY(ATOM_GLASS, "atom.glass", QtWarningMsg)

namespace AtomGlass
{

using namespace KWin;

// Room kept around what the glass reads (logical px): a shape that moves or grows a little reuses
// its texture instead of making a new one each frame.
static constexpr int s_slack = 48;

static Rect grown(const Rect &r, int by)
{
    return r.adjusted(-by, -by, by, by);
}

GlassEffect::GlassEffect()
{
    Guard::started();
#ifdef ATOM_GLASS_CRASH // (a build that takes KWin down: tools/nested/test-glass-guard.sh)
    abort();
#endif
    m_shader = ShaderManager::instance()->generateCustomShader(ShaderTrait::MapTexture,
                                                               QByteArray(kVertexSource), QByteArray(kFragmentSource));
    if (!m_shader) {
        qCWarning(ATOM_GLASS) << "the glass shader didn't build: no live glass";
    } else {
        m_loc.mvp = m_shader->uniformLocation("modelViewProjectionMatrix");
        m_loc.opacity = m_shader->uniformLocation("qt_Opacity");
        m_loc.itemSize = m_shader->uniformLocation("itemSize");
        m_loc.itemPos = m_shader->uniformLocation("itemPos");
        m_loc.dpr = m_shader->uniformLocation("dpr");
        m_loc.backRect = m_shader->uniformLocation("backRect");
        m_loc.aroundRect = m_shader->uniformLocation("aroundRect");
        m_loc.backTex = m_shader->uniformLocation("backTex");
        m_loc.aroundTex = m_shader->uniformLocation("aroundTex");
        m_loc.page = m_shader->uniformLocation("atomPage");
        m_loc.screen.find(m_shader.get());
        int at = 0;
        for (const Field &field : kFields) {
            m_loc.fields.push_back(m_shader->uniformLocation(field.name));
            if (qstrcmp(field.name, "unit") == 0) {
                m_unitField = at;
            } else if (qstrcmp(field.name, "tint") == 0) {
                m_tintField = at;
            } else if (qstrcmp(field.name, "surface") == 0) {
                m_surfaceField = at;
            }
            at += field.floats;
        }

        m_manager = std::make_unique<Manager>(effects->waylandDisplay());
        connect(m_manager.get(), &Manager::changed, this, [this](SurfaceInterface *surface) {
            if (EffectWindow *w = effects->findWindow(surface)) {
                update(w);
            }
        });
    }

    m_material = std::make_unique<MaterialUnderlay>(this);
    connect(m_material.get(), &MaterialUnderlay::changed, this, &GlassEffect::scheduleLiquid);

    const auto watch = [this](EffectWindow *w) {
        if (m_material) {
            m_material->watchWindow(w);
        }
        connect(w, &EffectWindow::windowFrameGeometryChanged, this, [this](EffectWindow *w) {
            if (auto it = m_liquid.find(w); it != m_liquid.end() && it->second.item) {
                it->second.item->setEffectBoundingRect(RectF(QPointF(0, 0), w->frameGeometry().size()));
            }
        });
        connect(w, &EffectWindow::minimizedChanged, this, &GlassEffect::scheduleLiquid);
    };
    connect(effects, &EffectsHandler::windowAdded, this, [this, watch](EffectWindow *w) {
        update(w);
        watch(w);
        scheduleLiquid();
    });
    connect(effects, &EffectsHandler::windowDeleted, this, [this](EffectWindow *w) {
        forget(w);
        forgetLiquid(w);
        if (m_material) {
            m_material->forgetWindow(w);
        }
    });
    connect(effects, &EffectsHandler::viewRemoved, this, [this](RenderView *view) {
        if (m_currentView == view) {
            m_currentView = nullptr;
        }
        effects->makeOpenGLContextCurrent();
        for (auto &[w, data] : m_windows) {
            data.views.erase(view);
        }
        for (auto &[w, data] : m_liquid) {
            data.views.erase(view);
        }
    });
    connect(effects, &EffectsHandler::screenAdded, this, [this]() {
        if (m_material) {
            m_material->markCornersDirty();
        }
    });
    connect(effects, &EffectsHandler::screenRemoved, this, [this](LogicalOutput *screen) {
        if (m_currentScreen == screen) {
            m_currentScreen = nullptr;
        }
        if (m_material) {
            m_material->markCornersDirty();
        }
    });
    connect(effects, &EffectsHandler::virtualScreenGeometryChanged, this, [this]() {
        if (m_material) {
            m_material->markCornersDirty();
        }
    });
    connect(effects, &EffectsHandler::desktopChanged, this, [this]() {
        if (m_material) {
            m_material->markCornersDirty();
        }
    });

    const auto windows = effects->stackingOrder();
    for (EffectWindow *w : windows) {
        update(w);
        watch(w);
    }
    scheduleLiquid();
}

GlassEffect::~GlassEffect()
{
    effects->makeOpenGLContextCurrent();
    m_material.reset();
    m_windows.clear();
    m_liquid.clear();
    m_manager.reset();
    Guard::ended();
}

bool GlassEffect::supported()
{
    if (!Guard::allows()) {
        return false;
    }
    // the shader is GLSL ES 3.00 (textureLod, textureSize, fwidth)
    return effects->isOpenGLCompositing() && effects->openglContext()
        && effects->openglContext()->glslVersion() >= Version(3, 0);
}

bool GlassEffect::isActive() const
{
    return !effects->isScreenLocked()
        && ((m_shader && (!m_windows.empty() || !m_liquid.empty())) || (m_material && m_material->isActive()));
}

void GlassEffect::update(EffectWindow *w)
{
    const std::vector<Shape> *shapes = m_manager ? m_manager->shapes(w->surface()) : nullptr;
    qCDebug(ATOM_GLASS) << "glass shapes" << (shapes ? shapes->size() : 0) << "on" << w->windowClass() << w->caption();
    if (!shapes || shapes->empty() || w->isDeleted()) {
        forget(w);
        return;
    }
    WindowData &data = m_windows[w];
    if (!data.item) {
        data.item = std::make_unique<BackgroundEffectItem>(w->windowItem());
    }
    // KWin repaints all of this whenever anything changes under it (window-local: from the frame)
    RectF reach;
    for (const Shape &s : *shapes) {
        reach = reach.united(s.sample);
    }
    const QPointF offset = w->bufferGeometry().topLeft() - w->frameGeometry().topLeft();
    data.item->setEffectBoundingRect(reach.translated(offset).adjusted(-2 * s_slack, -2 * s_slack, 2 * s_slack, 2 * s_slack));
}

void GlassEffect::forget(EffectWindow *w)
{
    if (auto it = m_windows.find(w); it != m_windows.end()) {
        effects->makeOpenGLContextCurrent();
        m_windows.erase(it);
    }
}

void GlassEffect::prePaintScreen(ScreenPrePaintData &data)
{
    m_currentView = data.view;
    m_currentScreen = data.screen ? data.screen : (data.view ? data.view->logicalOutput() : nullptr);
    if (m_material && m_material->isActive()) {
        m_material->prepareFrame(m_currentScreen, data.frame);
    }
    effects->prePaintScreen(data);
}

void GlassEffect::postPaintScreen()
{
    // a material fading in under windows: those windows again next frame (nothing when nothing fades)
    if (m_material && m_material->fading()) {
        m_material->repaintFades();
    }
    effects->postPaintScreen();
}

bool GlassEffect::paintScreen(const RenderTarget &renderTarget, const RenderViewport &viewport, int mask,
                              const Region &deviceRegion, LogicalOutput *screen)
{
    LogicalOutput *prev = m_currentScreen;
    m_currentScreen = screen;
    const bool ok = effects->paintScreen(renderTarget, viewport, mask, deviceRegion, screen);
    m_currentScreen = prev;
    return ok;
}

LogicalOutput *GlassEffect::currentScreen() const
{
    if (m_currentScreen) {
        return m_currentScreen;
    }
    return m_currentView ? m_currentView->logicalOutput() : nullptr;
}

RectF GlassEffect::liquidRect(EffectWindow *w, const WindowPaintData &data)
{
    const RectF f = w->frameGeometry();
    return RectF(f.x() + data.xTranslation(), f.y() + data.yTranslation(), f.width() * data.xScale(), f.height() * data.yScale());
}

void GlassEffect::prePaintWindow(RenderView *view, EffectWindow *w, WindowPrePaintData &data)
{
    if (m_shader && m_material && m_material->hasLiquid() && !m_windows.contains(w)) {
        LogicalOutput *screen = view ? view->logicalOutput() : nullptr;
        if (m_material->liquidFor(screen, w, 1.0, nullptr)) {
            // what lies behind all of it is read: KWin must draw it, even under opaque parts
            data.setTranslucent();
        }
        const auto it = m_liquid.find(w);
        if (m_material->liquidCandidate(w) != (it != m_liquid.end() && it->second.item)) {
            scheduleLiquid();
        }
    }
    effects->prePaintWindow(view, w, data);
}

bool GlassEffect::paintWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w,
                              int mask, const Region &deviceRegion, WindowPaintData &data)
{
    // A liquid glass window's picture of what lies behind it, taken before anything draws under the
    // window (a blur effect does that in drawWindow).
    if (m_shader && m_material && m_material->hasLiquid() && !m_windows.contains(w)
        && m_material->liquidFor(currentScreen(), w, 1.0, nullptr)) {
        const Rect clip = viewport.renderRect().roundedIn();
        const Rect need = grown(liquidRect(w, data).roundedOut(), 4).intersected(clip);
        capture(m_liquid[w], renderTarget, viewport, need, clip, deviceRegion);
    }
    return effects->paintWindow(renderTarget, viewport, w, mask, deviceRegion, data);
}

bool GlassEffect::drawWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w,
                             int mask, const Region &deviceRegion, WindowPaintData &data)
{
    if (m_material && m_material->isActive() && !m_windows.contains(w)) {
        LogicalOutput *screen = currentScreen();
        MaterialUnderlay::LiquidLook look;
        if (m_shader && m_material->liquidFor(screen, w, std::min(data.xScale(), data.yScale()), &look)) {
            const auto it = m_liquid.find(w);
            const ViewData *view = nullptr;
            if (it != m_liquid.end()) {
                if (const auto vit = it->second.views.find(m_currentView); vit != it->second.views.end() && vit->second.texture) {
                    view = &vit->second;
                }
            }
            const double opacity = w->opacity() * data.opacity();
            const RectF item = liquidRect(w, data);
            if (view && opacity > 0.0 && item.width() >= 2 && item.height() >= 2) {
                const RectF area = screen->geometryF();
                Card card;
                card.width = item.width();
                card.height = item.height();
                card.radius = look.radius < 0 ? 0 : look.radius;
                card.dark = look.dark;
                card.viewportWidth = area.width();
                card.viewportHeight = area.height();
                card.pane = look.pane;
                card.glass = look.glass;
                card.clear = look.clear;
                card.frost = look.frost;
                card.amount = look.amount;
                card.coloured = look.colour.w() > 0;
                card.colour[0] = look.colour.x();
                card.colour[1] = look.colour.y();
                card.colour[2] = look.colour.z();
                card.hueR = look.tint.x();
                card.hueG = look.tint.y();
                card.hueB = look.tint.z();
                card.hueAlpha = look.tint.w();
                const auto values = cardValues(card);
                std::vector<float> uniforms;
                uniforms.reserve(kStride);
                for (const Field &field : kFields) {
                    const auto f = values.find(field.name);
                    if (f != values.end() && int(f->second.size()) == field.floats) {
                        uniforms.insert(uniforms.end(), f->second.begin(), f->second.end());
                    } else {
                        static bool warned = false;
                        if (!warned) {
                            warned = true;
                            qCWarning(ATOM_GLASS) << "the window card has no" << field.name << "(card.h vs liquid_glass.frag)";
                        }
                        uniforms.insert(uniforms.end(), size_t(field.floats), 0.0f);
                    }
                }
                drawGlass(viewport, ScreenColours(*renderTarget.colorDescription()), *view, {Draw{item, float(opacity), uniforms.data(), 1.0f}}, deviceRegion);
            }
        } else {
            m_material->paint(renderTarget, viewport, screen, w, deviceRegion, data);
        }
    }
    paint(renderTarget, viewport, w, deviceRegion, data);
    return effects->drawWindow(renderTarget, viewport, w, mask, deviceRegion, data);
}

void GlassEffect::scheduleLiquid()
{
    if (m_liquidQueued) {
        return;
    }
    m_liquidQueued = true;
    // never while KWin paints: the repaint helpers are scene items
    QMetaObject::invokeMethod(this, [this]() {
        m_liquidQueued = false;
        refreshLiquid();
    }, Qt::QueuedConnection);
}

// Keeps a repaint helper (and the pictures) for every window that may wear liquid glass, drops the rest.
void GlassEffect::refreshLiquid()
{
    std::unordered_set<EffectWindow *> keep;
    if (m_shader && m_material) {
        const auto windows = effects->stackingOrder();
        for (EffectWindow *w : windows) {
            if (m_windows.contains(w) || !m_material->liquidCandidate(w) || !w->windowItem()) {
                continue;
            }
            keep.insert(w);
            WindowData &data = m_liquid[w];
            if (!data.item) {
                data.item = std::make_unique<BackgroundEffectItem>(w->windowItem());
            }
            data.item->setEffectBoundingRect(RectF(QPointF(0, 0), w->frameGeometry().size()));
        }
    }
    bool current = false;
    for (auto it = m_liquid.begin(); it != m_liquid.end();) {
        if (keep.contains(it->first)) {
            ++it;
            continue;
        }
        if (!current) {
            effects->makeOpenGLContextCurrent();
            current = true;
        }
        it = m_liquid.erase(it);
    }
}

void GlassEffect::forgetLiquid(EffectWindow *w)
{
    if (auto it = m_liquid.find(w); it != m_liquid.end()) {
        effects->makeOpenGLContextCurrent();
        m_liquid.erase(it);
    }
}

void GlassEffect::paint(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w,
                        const Region &deviceRegion, const WindowPaintData &data)
{
    const auto wit = m_windows.find(w);
    if (wit == m_windows.end() || !m_shader) {
        return;
    }
    const std::vector<Shape> *shapes = m_manager->shapes(w->surface());
    if (!shapes || shapes->empty()) {
        return;
    }
    const double windowOpacity = w->opacity() * data.opacity();
    if (windowOpacity <= 0.0) {
        return;
    }

    // Surface-local logical px -> the screen (logical px), through the window's paint transform.
    const RectF output = viewport.renderRect();
    const QPointF frame = w->pos();
    const QPointF buffer = w->bufferGeometry().topLeft();
    const double sx = data.xScale();
    const double sy = data.yScale();
    const QPointF shift(data.xTranslation(), data.yTranslation());
    const auto place = [&](const RectF &r) {
        return RectF(frame.x() + (buffer.x() - frame.x() + r.x()) * sx + shift.x(),
                     frame.y() + (buffer.y() - frame.y() + r.y()) * sy + shift.y(),
                     r.width() * sx, r.height() * sy);
    };

    // What the glass reads: its shapes' sample rects, within the window and this output.
    RectF reach;
    for (const Shape &s : *shapes) {
        reach = reach.united(place(s.sample));
    }
    const Rect clip = place(RectF(QPointF(0, 0), w->bufferGeometry().size())).intersected(output).roundedIn();
    const Rect need = reach.roundedOut().intersected(clip);
    ViewData *view = capture(wit->second, renderTarget, viewport, need, clip, deviceRegion);
    if (!view) {
        return;
    }
    std::vector<Draw> draws;
    for (const Shape &s : *shapes) {
        const RectF item = place(s.rect);
        if (!item.isEmpty()) {
            draws.push_back(Draw{item, float(s.opacity * windowOpacity), s.uniforms.data(), float(sx)});
        }
    }
    drawGlass(viewport, ScreenColours(*renderTarget.colorDescription()), *view, draws, deviceRegion);
}

GlassEffect::ViewData *GlassEffect::capture(WindowData &window, const RenderTarget &renderTarget, const RenderViewport &viewport,
                                            const Rect &need, const Rect &clip, const Region &deviceRegion)
{
    if (need.isEmpty()) {
        return nullptr;
    }
    const double scale = viewport.scale();

    // The texture: made again when the scale or the frame's format changes, the glass outgrows it, or it is far
    // too big; moved along (kept, cleared) when only its place changes.
    ViewData &view = window.views[m_currentView];
    const GLenum format = pictureFormat(renderTarget);
    const bool same = view.texture && view.scale == scale && view.texture->internalFormat() == format;
    const bool fits = same && view.logical.contains(need)
        && grown(need, 2 * s_slack).contains(view.logical);
    if (!fits) {
        const Rect logical = grown(need, s_slack).intersected(clip);
        const Rect device = RectF(logical).scaled(scale).rounded();
        if (device.isEmpty()) {
            return nullptr;
        }
        if (same && view.device.size() == device.size()) {
            view.logical = logical;
            view.device = device;
            view.valid = Region();
            view.asked = Region();
        } else {
            const int levels = 1 + int(std::floor(std::log2(std::max(device.width(), device.height()))));
            auto texture = makePicture(format, device.size(), levels);
            if (!texture) {
                qCWarning(ATOM_GLASS) << "couldn't allocate the glass's texture" << device.size();
                return nullptr;
            }
            texture->setFilter(GL_LINEAR_MIPMAP_LINEAR);
            texture->setWrapMode(GL_CLAMP_TO_EDGE);
            auto framebuffer = std::make_unique<GLFramebuffer>(texture.get());
            if (!framebuffer->valid()) {
                qCWarning(ATOM_GLASS) << "couldn't make the glass's framebuffer";
                return nullptr;
            }
            view = ViewData{std::move(texture), std::move(framebuffer), logical, device, scale, Region(), Region()};
        }
        GLFramebuffer::pushFramebuffer(view.framebuffer.get());
        glClearColor(0, 0, 0, 0);
        glClear(GL_COLOR_BUFFER_BIT);
        GLFramebuffer::popFramebuffer();
    }

    // Copy what KWin repaints this frame (the rest is the previous frame's: glass included).
    const Region dirty = (deviceRegion == Region::infinite() ? Region(view.logical)
                                                              : viewport.mapFromDeviceCoordinatesContained(deviceRegion))
        & view.logical;
    bool copied = false;
    for (const Rect &r : dirty.rects()) {
        const Rect to = RectF(r).scaled(scale).rounded().translated(-view.device.topLeft());
        copied |= view.framebuffer->blitFromRenderTarget(renderTarget, viewport, r, to);
    }
    if (copied) {
        view.valid |= dirty;
        view.texture->bind();
        view.texture->generateMipmaps();
    }
    // Parts never copied yet: one repaint each (a part an opaque window covers never comes: once).
    const Region missing = Region(need) - view.valid - view.asked;
    if (!missing.isEmpty()) {
        view.asked |= missing;
        effects->addRepaint(missing);
    }
    return &view;
}

void GlassEffect::drawGlass(const RenderViewport &viewport, const ScreenColours &colours, const ViewData &view,
                            const std::vector<Draw> &draws, const Region &deviceRegion)
{
    const double scale = viewport.scale();
    const RectF output = viewport.renderRect();

    // The glasses' quads, cut to this frame's repaint region, in the projection's space (logical x scale).
    QList<RectF> clips;
    if (deviceRegion == Region::infinite()) {
        clips.append(output.scaled(scale));
    } else {
        const QPointF toScaled = output.topLeft() * scale - QPointF(viewport.renderOffset());
        for (const Rect &r : deviceRegion.rects()) {
            clips.append(RectF(r).translated(toScaled));
        }
    }
    struct Batch
    {
        const Draw *draw;
        int first;
        int count;
    };
    std::vector<Batch> batches;
    std::vector<GLVertex2D> vertices;
    for (const Draw &d : draws) {
        const RectF &item = d.item;
        if (item.isEmpty() || !d.uniforms) {
            continue;
        }
        const RectF itemScaled = item.scaled(scale);
        const int first = int(vertices.size());
        const auto texcoord = [&](double x, double y) {
            return QVector2D((x / scale - item.x()) / item.width(), (y / scale - item.y()) / item.height());
        };
        for (const RectF &c : std::as_const(clips)) {
            const RectF q = itemScaled.intersected(c);
            if (q.isEmpty()) {
                continue;
            }
            const float x0 = q.left(), y0 = q.top(), x1 = q.right(), y1 = q.bottom();
            const GLVertex2D a{QVector2D(x0, y0), texcoord(x0, y0)};
            const GLVertex2D b{QVector2D(x1, y0), texcoord(x1, y0)};
            const GLVertex2D c2{QVector2D(x1, y1), texcoord(x1, y1)};
            const GLVertex2D e{QVector2D(x0, y1), texcoord(x0, y1)};
            vertices.insert(vertices.end(), {a, c2, e, a, b, c2});
        }
        if (int(vertices.size()) > first) {
            batches.push_back(Batch{&d, first, int(vertices.size()) - first});
        }
    }
    if (batches.empty()) {
        return;
    }

    GLVertexBuffer *vbo = GLVertexBuffer::streamingBuffer();
    vbo->reset();
    vbo->setAttribLayout(std::span(GLVertexBuffer::GLVertex2DLayout), sizeof(GLVertex2D));
    if (auto result = vbo->map<GLVertex2D>(vertices.size())) {
        std::copy(vertices.begin(), vertices.end(), result->begin());
        vbo->unmap();
    } else {
        qCWarning(ATOM_GLASS) << "couldn't map the vertex buffer";
        return;
    }
    vbo->bindArrays();

    ShaderManager::instance()->pushShader(m_shader.get());
    m_shader->setUniform(m_loc.mvp, viewport.projectionMatrix());
    m_shader->setUniform(m_loc.dpr, float(scale));
    const QVector4D picture(view.logical.x(), view.logical.y(), view.logical.width(), view.logical.height());
    m_shader->setUniform(m_loc.backRect, picture);     // one picture serves both: what lies behind
    m_shader->setUniform(m_loc.aroundRect, picture);   // and, past the rim, what surrounds it
    m_shader->setUniform(m_loc.backTex, 0);
    m_shader->setUniform(m_loc.aroundTex, 0);
    glActiveTexture(GL_TEXTURE0);
    view.texture->bind();

    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);     // the shader's colours are premultiplied
    for (const Batch &b : batches) {
        const Draw &d = *b.draw;
        m_shader->setUniform(m_loc.opacity, d.opacity);
        m_shader->setUniform(m_loc.itemSize, QVector2D(d.item.width(), d.item.height()));
        m_shader->setUniform(m_loc.itemPos, QVector2D(d.item.x(), d.item.y()));
        const float *u = d.uniforms;
        const float *surface = u + m_surfaceField;
        m_shader->setUniform(m_loc.page, colours.stored(QVector3D(surface[0], surface[1], surface[2])));
        // (text stands on tinted glass: nothing behind it shines through brighter than white)
        m_loc.screen.set(m_shader.get(), colours, u[m_tintField + 3] <= 0.0f);
        int at = 0;
        for (size_t i = 0; i < m_loc.fields.size(); ++i) {
            const int loc = m_loc.fields[i];
            const float *v = u + at;
            switch (kFields[i].floats) {
            case 1:
                m_shader->setUniform(loc, at == m_unitField ? float(v[0] * d.unitScale) : v[0]);
                break;
            case 2:
                m_shader->setUniform(loc, QVector2D(v[0], v[1]));
                break;
            case 3:
                m_shader->setUniform(loc, QVector3D(v[0], v[1], v[2]));
                break;
            case 4:
                m_shader->setUniform(loc, QVector4D(v[0], v[1], v[2], v[3]));
                break;
            }
            at += kFields[i].floats;
        }
        vbo->draw(GL_TRIANGLES, b.first, b.count);
    }
    glDisable(GL_BLEND);
    ShaderManager::instance()->popShader();
    vbo->unbindArrays();
}

} // namespace AtomGlass

#include "moc_glasseffect.cpp"
