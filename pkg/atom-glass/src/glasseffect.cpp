/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#include "glasseffect.h"
#include "atom-glass-shader.h"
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
        int at = 0;
        for (const Field &field : kFields) {
            m_loc.fields.push_back(m_shader->uniformLocation(field.name));
            if (qstrcmp(field.name, "unit") == 0) {
                m_unitField = at;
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

    connect(effects, &EffectsHandler::windowAdded, this, [this](EffectWindow *w) {
        update(w);
        if (m_material) {
            m_material->watchWindow(w);
        }
    });
    connect(effects, &EffectsHandler::windowDeleted, this, [this](EffectWindow *w) {
        forget(w);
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
        if (m_material) {
            m_material->watchWindow(w);
        }
    }
}

GlassEffect::~GlassEffect()
{
    effects->makeOpenGLContextCurrent();
    m_material.reset();
    m_windows.clear();
    m_manager.reset();
}

bool GlassEffect::supported()
{
    // the shader is GLSL ES 3.00 (textureLod, textureSize, fwidth)
    return effects->isOpenGLCompositing() && effects->openglContext()
        && effects->openglContext()->glslVersion() >= Version(3, 0);
}

bool GlassEffect::isActive() const
{
    return !effects->isScreenLocked()
        && ((m_shader && !m_windows.empty()) || (m_material && m_material->isActive()));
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
        m_material->prepareFrame();
    }
    effects->prePaintScreen(data);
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

bool GlassEffect::drawWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w,
                             int mask, const Region &deviceRegion, WindowPaintData &data)
{
    if (m_material && m_material->isActive() && !m_windows.contains(w)) {
        LogicalOutput *screen = m_currentScreen;
        if (!screen && m_currentView) {
            screen = m_currentView->logicalOutput();
        }
        m_material->paint(viewport, screen, w, deviceRegion, data);
    }
    paint(renderTarget, viewport, w, deviceRegion, data);
    return effects->drawWindow(renderTarget, viewport, w, mask, deviceRegion, data);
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
    const double scale = viewport.scale();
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
    if (need.isEmpty()) {
        return;
    }

    // The texture: made again when the scale changes, the glass outgrows it, or it is far too big.
    ViewData &view = wit->second.views[m_currentView];
    const bool fits = view.texture && view.scale == scale && view.logical.contains(need)
        && grown(need, 2 * s_slack).contains(view.logical);
    if (!fits) {
        const Rect logical = grown(need, s_slack).intersected(clip);
        const Rect device = RectF(logical).scaled(scale).rounded();
        if (device.isEmpty()) {
            return;
        }
        const int levels = 1 + int(std::floor(std::log2(std::max(device.width(), device.height()))));
        auto texture = GLTexture::allocate(GL_RGBA8, device.size(), levels);
        if (!texture) {
            qCWarning(ATOM_GLASS) << "couldn't allocate the glass's texture" << device.size();
            return;
        }
        texture->setFilter(GL_LINEAR_MIPMAP_LINEAR);
        texture->setWrapMode(GL_CLAMP_TO_EDGE);
        auto framebuffer = std::make_unique<GLFramebuffer>(texture.get());
        if (!framebuffer->valid()) {
            qCWarning(ATOM_GLASS) << "couldn't make the glass's framebuffer";
            return;
        }
        GLFramebuffer::pushFramebuffer(framebuffer.get());
        glClearColor(0, 0, 0, 0);
        glClear(GL_COLOR_BUFFER_BIT);
        GLFramebuffer::popFramebuffer();
        view = ViewData{std::move(texture), std::move(framebuffer), logical, device, scale, Region(), Region()};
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

    // The shapes' quads, cut to this frame's repaint region, in the projection's space (logical x scale).
    QList<RectF> clips;
    if (deviceRegion == Region::infinite()) {
        clips.append(output.scaled(scale));
    } else {
        const QPointF toScaled = output.topLeft() * scale - QPointF(viewport.renderOffset());
        for (const Rect &r : deviceRegion.rects()) {
            clips.append(RectF(r).translated(toScaled));
        }
    }
    struct Draw
    {
        const Shape *shape;
        RectF item;
        int first;
        int count;
    };
    std::vector<Draw> draws;
    std::vector<GLVertex2D> vertices;
    for (const Shape &s : *shapes) {
        const RectF item = place(s.rect);
        if (item.isEmpty()) {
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
            const GLVertex2D d{QVector2D(x0, y1), texcoord(x0, y1)};
            vertices.insert(vertices.end(), {a, c2, d, a, b, c2});
        }
        if (int(vertices.size()) > first) {
            draws.push_back(Draw{&s, item, first, int(vertices.size()) - first});
        }
    }
    if (draws.empty()) {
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
    for (const Draw &d : draws) {
        m_shader->setUniform(m_loc.opacity, float(d.shape->opacity * windowOpacity));
        m_shader->setUniform(m_loc.itemSize, QVector2D(d.item.width(), d.item.height()));
        m_shader->setUniform(m_loc.itemPos, QVector2D(d.item.x(), d.item.y()));
        const std::vector<float> &u = d.shape->uniforms;
        int at = 0;
        for (size_t i = 0; i < m_loc.fields.size(); ++i) {
            const int loc = m_loc.fields[i];
            const float *v = u.data() + at;
            switch (kFields[i].floats) {
            case 1:
                m_shader->setUniform(loc, int(at) == m_unitField ? float(v[0] * sx) : v[0]);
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
        vbo->draw(GL_TRIANGLES, d.first, d.count);
    }
    glDisable(GL_BLEND);
    ShaderManager::instance()->popShader();
    vbo->unbindArrays();
}

} // namespace AtomGlass

#include "moc_glasseffect.cpp"
