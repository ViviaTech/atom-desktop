/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#include "painter.h"
#include "atom-glass-shader.h"
#include "glasseffect.h"

#include "core/renderviewport.h"
#include "opengl/eglcontext.h"
#include "opengl/glframebuffer.h"
#include "opengl/glshader.h"
#include "opengl/glshadermanager.h"
#include "opengl/gltexture.h"
#include "opengl/glvertexbuffer.h"

#include <QMatrix4x4>
#include <QVector3D>

#include <cmath>
#include <stdexcept>
#include <string_view>
#include <tuple>

namespace AtomGlass
{

using namespace KWin;

namespace
{

// Where one of the .frag's inputs starts in a glass's uniforms (one that isn't there doesn't build).
consteval int input(std::string_view name)
{
    int at = 0;
    for (const Field &field : kFields) {
        if (name == field.name) {
            return at;
        }
        at += field.floats;
    }
    throw std::logic_error("no such input");
}

// Device px per u on this glass.
double density(const Draw &d, double scale)
{
    return d.uniforms[input("unit")] * d.unitScale * scale;
}

FrostPlan planFor(const Draw &d, double scale)
{
    const float *u = d.uniforms;
    const float mode = u[input("bendMode")];
    if (mode > 1.5f || (mode < 0.5f && u[input("frostEdge")] != 1.0f)) {
        return {};      // (nothing shows through tinted glass; a lens's frost is drawn before its edge is known)
    }
    return frostPlan(u[input("frostBlur")] * density(d, scale), d.item.width() * d.item.height() * scale * scale);
}

// The deepest mip level a glass reads: liquid_glass.frag's own sums.
int depthFor(const Draw &d, double scale, const FrostPlan &plan)
{
    const float *u = d.uniforms;
    const double dense = density(d, scale);
    const double shift = std::log2(std::max(dense / 2.27, 1e-3));
    double lod = 0.0;
    if (u[input("bendMode")] < 1.5f) {
        const double frost = u[input("frostBlur")];
        if (frost <= 0.0 || u[input("frostMix")] < 1.0f) {
            lod = shift + (u[input("bendMode")] < 0.5f ? std::max(u[input("blurCenter")], u[input("blurEdge")]) : 0.0f);
        }
        if (frost > 0.0) {
            const double widest = frost * std::max(1.0f, u[input("frostEdge")]);
            lod = std::max(lod, plan.level >= 0 ? plan.level - 1.0 : std::log2(widest * 0.8 * dense) - 0.5);
        }
    }
    if (u[input("rim")] > 0.0f || u[input("mirror")] + u[input("mirror") + 1] > 0.0f) {
        lod = std::max(lod, std::log2(std::max(u[input("mirrorSoft")] * dense, 1.0)));
    }
    return int(std::ceil(std::max(lod, 0.0)));
}

} // namespace

Behind::~Behind()
{
    if (texture && context) {
        std::ignore = context->makeCurrent();
    }
}

void Painter::Program::build(const char *vertex, const char *fragment)
{
    shader = ShaderManager::instance()->generateCustomShader(ShaderTrait::MapTexture, QByteArray(vertex), QByteArray(fragment));
    if (!shader) {
        return;
    }
    mvp = shader->uniformLocation("modelViewProjectionMatrix");
    opacity = shader->uniformLocation("qt_Opacity");
    itemSize = shader->uniformLocation("itemSize");
    itemPos = shader->uniformLocation("itemPos");
    dpr = shader->uniformLocation("dpr");
    backRect = shader->uniformLocation("backRect");
    aroundRect = shader->uniformLocation("aroundRect");
    backTex = shader->uniformLocation("backTex");
    aroundTex = shader->uniformLocation("aroundTex");
    page = shader->uniformLocation("atomPage");
    screen.find(shader.get());
    for (const Field &field : kFields) {
        fields.push_back(shader->uniformLocation(field.name));
    }
    frostTex = shader->uniformLocation("frostTex");
    frost = shader->uniformLocation("atomFrost");
    frostSize = shader->uniformLocation("atomFrostSize");
    stage = shader->uniformLocation("atomStage");
    points = shader->uniformLocation("atomPoints");
    lod = shader->uniformLocation("atomLod");
    sigma = shader->uniformLocation("atomSigma");
    reach = shader->uniformLocation("atomReach");
}

// The glass's inputs (the shader is pushed). What lies behind is on unit 0, the frost on unit 1.
void Painter::Program::set(const Draw &d, const Behind &behind, const ScreenColours &colours) const
{
    GLShader *sh = shader.get();
    const float *u = d.uniforms;
    const QVector4D picture(behind.logical.x(), behind.logical.y(), behind.logical.width(), behind.logical.height());
    sh->setUniform(backRect, picture);      // one picture serves both: what lies behind
    sh->setUniform(aroundRect, picture);    // and, past the rim, what surrounds it
    sh->setUniform(backTex, 0);
    sh->setUniform(aroundTex, 0);
    sh->setUniform(frostTex, 1);
    sh->setUniform(dpr, float(behind.scale));
    sh->setUniform(opacity, d.opacity);
    sh->setUniform(itemSize, QVector2D(d.item.width(), d.item.height()));
    sh->setUniform(itemPos, QVector2D(d.item.x(), d.item.y()));
    const float *surface = u + input("surface");
    sh->setUniform(page, colours.stored(QVector3D(surface[0], surface[1], surface[2])));
    // (text stands on tinted glass: nothing behind it shines through brighter than white)
    screen.set(sh, colours, u[input("tint") + 3] <= 0.0f);
    int at = 0;
    for (size_t i = 0; i < fields.size(); ++i) {
        const float *v = u + at;
        switch (kFields[i].floats) {
        case 1:
            sh->setUniform(fields[i], at == input("unit") ? v[0] * d.unitScale : v[0]);
            break;
        case 2:
            sh->setUniform(fields[i], QVector2D(v[0], v[1]));
            break;
        case 3:
            sh->setUniform(fields[i], QVector3D(v[0], v[1], v[2]));
            break;
        case 4:
            sh->setUniform(fields[i], QVector4D(v[0], v[1], v[2], v[3]));
            break;
        }
        at += kFields[i].floats;
    }
}

Painter::Painter()
{
    m_glass.build(kVertexSource, kFragmentSource);
    m_frost.build(kPassVertexSource, kFrostSource);
    m_mips.shader = ShaderManager::instance()->generateCustomShader(ShaderTrait::MapTexture, QByteArray(kPassVertexSource), QByteArray(kMipsSource));
    if (m_mips.shader) {
        m_mips.backTex = m_mips.shader->uniformLocation("backTex");
        m_mips.size = m_mips.shader->uniformLocation("atomSize");
        m_mips.from = m_mips.shader->uniformLocation("atomFrom");
    }
    glGenFramebuffers(1, &m_passHandle);
    m_pass = std::make_unique<GLFramebuffer>(m_passHandle, QSize(1, 1));
}

Painter::~Painter()
{
    m_pass.reset();
    glDeleteFramebuffers(1, &m_passHandle);
}

void Painter::release()
{
    m_frostTextures[0].reset();
    m_frostTextures[1].reset();
}

void Painter::pass(GLTexture *into, int level, const QRect &part)
{
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, into->texture(), level);
    glViewport(part.x(), part.y(), part.width(), part.height());
    glDrawArrays(GL_TRIANGLES, 0, 3);
}

// Brings the copy's first `depth` mip levels up to date: each from the one before, where it changed.
void Painter::makeMips(Behind &behind, int depth)
{
    const QSize size = behind.texture->size();
    depth = std::min(depth, int(std::floor(std::log2(std::max(size.width(), size.height())))));
    const QRect all(QPoint(0, 0), size);
    // (rows are stored bottom-up)
    const QRect stale = behind.stale.intersected(all);
    const QRect part = depth > behind.mips ? all : QRect(stale.x(), size.height() - stale.y() - stale.height(), stale.width(), stale.height());
    behind.texture->bind();
    if (depth > 0 && !part.isEmpty()) {
        glActiveTexture(GL_TEXTURE0);
        GLFramebuffer::pushFramebuffer(m_pass.get());
        ShaderManager::instance()->pushShader(m_mips.shader.get());
        m_mips.shader->setUniform(m_mips.backTex, 0);
        QSize from = size;
        for (int level = 1; level <= depth; ++level) {
            const QSize to(std::max(1, from.width() / 2), std::max(1, from.height() / 2));
            const double x = double(to.width()) / size.width(), y = double(to.height()) / size.height();
            const QRect changed(QPoint(int(std::floor(part.x() * x)) - 1, int(std::floor(part.y() * y)) - 1),
                                QPoint(int(std::ceil((part.x() + part.width()) * x)), int(std::ceil((part.y() + part.height()) * y))));
            // (only the level it reads may be in reach while another one of the same texture is drawn)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_BASE_LEVEL, level - 1);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, level - 1);
            m_mips.shader->setUniform(m_mips.size, QVector2D(to.width(), to.height()));
            m_mips.shader->setUniform(m_mips.from, QVector2D(from.width(), from.height()));
            pass(behind.texture.get(), level, changed.intersected(QRect(QPoint(0, 0), to)));
            from = to;
        }
        ShaderManager::instance()->popShader();
        GLFramebuffer::popFramebuffer();
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_BASE_LEVEL, 0);
    }
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, depth);
    behind.mips = depth;
    behind.stale = QRect();
}

bool Painter::frostTextures(const QSize &size)
{
    if (m_frostTextures[0] && m_frostTextures[0]->width() >= size.width() && m_frostTextures[0]->height() >= size.height()) {
        return true;
    }
    QSize room = size;
    if (m_frostTextures[0]) {
        room = room.expandedTo(m_frostTextures[0]->size());
    }
    // (in steps: a glass that grows doesn't make new ones each frame)
    room = QSize((room.width() + 127) / 128 * 128, (room.height() + 127) / 128 * 128);
    for (auto &texture : m_frostTextures) {
        texture = makePicture(GL_RGBA16F, room, 1);
        if (texture) {
            texture->setFilter(GL_LINEAR);
            texture->setWrapMode(GL_CLAMP_TO_EDGE);
            const GLFramebuffer whole(texture.get());
            if (whole.valid()) {
                continue;
            }
        }
        qCWarning(ATOM_GLASS) << "couldn't make the frost's textures" << room;
        release();
        return false;
    }
    return true;
}

bool Painter::drawFrost(const Draw &d, const Behind &behind, const ScreenColours &colours, const QRectF &part, Frost *frost)
{
    const FrostPlan &plan = frost->plan;
    const float *u = d.uniforms;
    const double texel = std::pow(2.0, plan.level);
    // What the glass reads of it: the same part of the glass; a lens reads further in, as far as it bends (or from
    // anywhere, when it magnifies).
    QRectF read = part;
    if (u[input("bendMode")] < 0.5f) {
        const double bend = std::abs(u[input("refraction")]) * density(d, behind.scale);
        const QRectF whole(QPointF(0, 0), d.item.size() * behind.scale);
        read = u[input("magnify")] != 0.0f ? whole : read.adjusted(-bend, -bend, bend, bend).intersected(whole);
    }
    // The grid stands still on the screen (its texels are whole pixels there) while the glass moves over it.
    const QPointF from(std::remainder(d.item.x() * behind.scale, texel), std::remainder(d.item.y() * behind.scale, texel));
    read = QRectF((read.topLeft() + from) / texel, read.size() / texel);
    const QRect out(QPoint(int(std::floor(read.left())) - 1, int(std::floor(read.top())) - 1),
                    QPoint(int(std::ceil(read.right())), int(std::ceil(read.bottom()))));
    const QRect all = out.adjusted(-plan.reach - 1, -plan.reach - 1, plan.reach + 1, plan.reach + 1);
    if (!frostTextures(all.size())) {
        return false;
    }
    frost->place = QVector4D(density(d, behind.scale) / texel, all.x() - from.x() / texel, all.y() - from.y() / texel, 1.0f);

    GLShader *sh = m_frost.shader.get();
    ShaderManager::instance()->pushShader(sh);
    GLFramebuffer::pushFramebuffer(m_pass.get());
    m_frost.set(d, behind, colours);
    sh->setUniform(m_frost.frost, frost->place);
    sh->setUniform(m_frost.frostSize, QVector2D(m_frostTextures[0]->width(), m_frostTextures[0]->height()));
    sh->setUniform(m_frost.points, std::min(plan.level + 1, 3));
    sh->setUniform(m_frost.lod, float(std::max(plan.level - 1, 0)));
    sh->setUniform(m_frost.sigma, float(plan.sigma));
    sh->setUniform(m_frost.reach, plan.reach);
    const QRect grid(QPoint(0, 0), all.size());
    const int margin = plan.reach + 1;
    glActiveTexture(GL_TEXTURE1);
    m_frostTextures[1]->bind();     // (never the one being drawn)
    sh->setUniform(m_frost.stage, 0);
    pass(m_frostTextures[0].get(), 0, grid);
    m_frostTextures[0]->bind();
    sh->setUniform(m_frost.stage, 1);
    pass(m_frostTextures[1].get(), 0, grid.adjusted(margin, 0, -margin, 0));
    m_frostTextures[1]->bind();
    sh->setUniform(m_frost.stage, 2);
    pass(m_frostTextures[0].get(), 0, grid.adjusted(margin, margin, -margin, -margin));
    m_frostTextures[0]->bind();
    glActiveTexture(GL_TEXTURE0);
    GLFramebuffer::popFramebuffer();
    ShaderManager::instance()->popShader();
    return true;
}

void Painter::draw(const RenderViewport &viewport, const ScreenColours &colours, Behind &behind,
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
        QRectF part;        // device px, from the glass's top left
        Frost frost;
    };
    std::vector<Batch> batches;
    std::vector<GLVertex2D> vertices;
    int depth = 0;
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
        QRectF part;
        for (const RectF &c : std::as_const(clips)) {
            const RectF q = itemScaled.intersected(c);
            if (q.isEmpty()) {
                continue;
            }
            part |= QRectF(q.x() - itemScaled.x(), q.y() - itemScaled.y(), q.width(), q.height());
            const float x0 = q.left(), y0 = q.top(), x1 = q.right(), y1 = q.bottom();
            const GLVertex2D a{QVector2D(x0, y0), texcoord(x0, y0)};
            const GLVertex2D b{QVector2D(x1, y0), texcoord(x1, y0)};
            const GLVertex2D c2{QVector2D(x1, y1), texcoord(x1, y1)};
            const GLVertex2D e{QVector2D(x0, y1), texcoord(x0, y1)};
            vertices.insert(vertices.end(), {a, c2, e, a, b, c2});
        }
        if (int(vertices.size()) > first) {
            const FrostPlan plan = planFor(d, scale);
            depth = std::max(depth, depthFor(d, scale, plan));
            batches.push_back(Batch{&d, first, int(vertices.size()) - first, part, Frost{plan, QVector4D()}});
        }
    }
    if (batches.empty()) {
        return;
    }
    makeMips(behind, depth);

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

    glActiveTexture(GL_TEXTURE0);
    behind.texture->bind();
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);     // the shader's colours are premultiplied
    GLShader *sh = m_glass.shader.get();
    ShaderManager::instance()->pushShader(sh);
    sh->setUniform(m_glass.mvp, viewport.projectionMatrix());
    for (Batch &b : batches) {
        if (b.frost.plan.level >= 0 && !drawFrost(*b.draw, behind, colours, b.part, &b.frost)) {
            b.frost.plan = FrostPlan();
        }
        m_glass.set(*b.draw, behind, colours);
        sh->setUniform(m_glass.frost, b.frost.place);
        if (b.frost.plan.level >= 0) {
            sh->setUniform(m_glass.frostSize, QVector2D(m_frostTextures[0]->width(), m_frostTextures[0]->height()));
        }
        glEnable(GL_BLEND);
        vbo->draw(GL_TRIANGLES, b.first, b.count);
        glDisable(GL_BLEND);
    }
    ShaderManager::instance()->popShader();
    vbo->unbindArrays();
    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_2D, 0);
    glActiveTexture(GL_TEXTURE0);
}

} // namespace AtomGlass
