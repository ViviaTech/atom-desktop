/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later

    Tests only (tools/nested): a nested KWin's screens are always plain 8-bit sRGB, so this effect sits in front of the
    others, has the whole scene drawn into a target of its own, described as another kind of screen, and shows that one
    on the real one. What an effect draws on an HDR screen can be looked at that way without having one.
      ATOM_PROBE_COLOR  hdr (10 bits), hdr16 (floats), wide (BT.2020), dim (a screen dimmed by KWin), sdr; not set: the
                        screen's own description
      ATOM_PROBE_GRAB   a file: once FILE.go exists, the next frame is saved there ("width height\n", then its raw floats,
                        RGBA, the top row first). "as it is" in FILE.go: without painting all of it anew
      ATOM_PROBE_TIMES  a file: a line per frame, "milliseconds since the epoch, GPU microseconds, pixels repainted"
    OpenGL errors go into KWin's log (KWin itself only hears of them in a debug context).
*/
#include <core/colorspace.h>
#include <core/output.h>
#include <core/rendertarget.h>
#include <core/renderviewport.h>
#include <effect/effect.h>
#include <effect/effecthandler.h>
#include <opengl/glframebuffer.h>
#include <opengl/glshader.h>
#include <opengl/glshadermanager.h>
#include <opengl/gltexture.h>

#include <QDateTime>
#include <QFile>
#include <QTimer>

#include <deque>

namespace AtomProbe
{
using namespace KWin;

static std::shared_ptr<ColorDescription> description(const QByteArray &kind)
{
    const auto gamma = [](double from, double to) {
        return TransferFunction(TransferFunction::gamma22, from, to);
    };
    // as KWin's own backend describes such screens to the scene (drm_output.cpp: it always mixes in gamma 2.2)
    if (kind.startsWith("hdr")) {
        return std::make_shared<ColorDescription>(Colorimetry::BT2020, gamma(0, 1000), 203, 0.005, 600, 1000, Colorimetry::DisplayP3, Colorimetry::BT709);
    } else if (kind == "wide") {
        return std::make_shared<ColorDescription>(Colorimetry::BT2020, gamma(0.01, 200), 200, 0.01, 200, 200, Colorimetry::DisplayP3, Colorimetry::BT709);
    } else if (kind == "dim") {
        return std::make_shared<ColorDescription>(Colorimetry::BT709, gamma(0.01, 200), 5 + 195 * 0.4, 0.01, 200, 200, Colorimetry::BT709, Colorimetry::BT709);
    } else if (kind == "sdr") {
        return std::make_shared<ColorDescription>(Colorimetry::BT709, gamma(0.01, 200), 200, 0.01, 200, 200, Colorimetry::BT709, Colorimetry::BT709);
    }
    return nullptr;
}

class ScreenProbe : public Effect
{
    Q_OBJECT

public:
    ScreenProbe()
    {
        connect(&m_poll, &QTimer::timeout, this, [this] {
            if (!m_grab.isEmpty() && QFile::exists(m_grab + QStringLiteral(".go"))) {
                // ("as it is" in it: what KWin drew piece by piece, not all of it anew)
                QFile go(m_grab + QStringLiteral(".go"));
                const bool asItIs = go.open(QIODevice::ReadOnly) && go.readAll().startsWith("as it is");
                go.remove();
                m_wanted = true;
                if (asItIs) {
                    effects->addRepaint(Rect(0, 0, 1, 1));
                } else {
                    effects->addRepaintFull();
                }
            }
        });
        m_poll.start(50);
        if (!m_times.fileName().isEmpty()) {
            (void)m_times.open(QIODevice::WriteOnly);
        }
    }

    int requestedEffectChainPosition() const override
    {
        return 0;
    }

    bool paintScreen(const RenderTarget &target, const RenderViewport &viewport, int mask, const Region &region, LogicalOutput *screen) override
    {
        const QSize size = viewport.deviceSize();
        if (!m_texture || m_texture->size() != size) {
            // (GLTexture::allocate makes 8-bit textures, whatever it's asked for: KWin draws with OpenGL ES)
            const GLenum format = m_kind == "hdr16" ? GL_RGBA16F : m_kind == "hdr" ? GL_RGB10_A2 : GL_RGBA8;
            GLuint id = 0;
            glGenTextures(1, &id);
            glBindTexture(GL_TEXTURE_2D, id);
            glTexStorage2D(GL_TEXTURE_2D, 1, format, size.width(), size.height());
            m_texture = GLTexture::createNonOwningWrapper(id, format, size);
            m_texture->setFilter(GL_NEAREST);
            m_texture->setWrapMode(GL_CLAMP_TO_EDGE);
            m_framebuffer = std::make_unique<GLFramebuffer>(m_texture.get());
        }
        const auto color = m_color ? m_color : target.colorDescription();
        RenderTarget own(m_framebuffer.get(), color);
        RenderViewport ownViewport(viewport.renderRect(), viewport.scale(), own, QPoint());
        GLFramebuffer::pushFramebuffer(m_framebuffer.get());
        GLuint stamps[2] = {0, 0};
        if (m_times.isOpen()) {
            glGenQueries(2, stamps);
            glQueryCounter(stamps[0], GL_TIMESTAMP);
        }
        while (glGetError() != GL_NO_ERROR) { }
        const bool painted = effects->paintScreen(own, ownViewport, mask, region, screen);
        while (const GLenum error = glGetError()) {
            qWarning("screen-probe: OpenGL error %#x while painting the scene", error);
        }
        if (stamps[0]) {
            glQueryCounter(stamps[1], GL_TIMESTAMP);
            qint64 area = 0;
            for (const Rect &rect : region.rects()) {
                area += qint64(rect.width()) * rect.height();
            }
            m_queries.push_back({{stamps[0], stamps[1]}, QDateTime::currentMSecsSinceEpoch(), area});
        }
        if (painted && m_wanted) {
            m_wanted = false;
            save(size);
        }
        GLFramebuffer::popFramebuffer();
        collect();
        if (!painted) {
            return false;
        }

        ShaderBinder binder(ShaderTrait::MapTexture | ShaderTrait::TransformColorspace);
        QMatrix4x4 matrix = viewport.projectionMatrix();
        matrix.translate(viewport.scaledRenderRect().x(), viewport.scaledRenderRect().y());
        binder.shader()->setUniform(GLShader::Mat4Uniform::ModelViewProjectionMatrix, matrix);
        binder.shader()->setColorspaceUniforms(color, target.colorDescription(), RenderingIntent::Perceptual);
        glDisable(GL_BLEND);
        m_texture->render(size);
        return true;
    }

private:
    void save(const QSize &size)
    {
        const size_t count = size_t(size.width()) * size.height();
        std::vector<float> pixels(count * 4);
        glPixelStorei(GL_PACK_ALIGNMENT, 4);
        const GLenum format = m_texture->internalFormat();
        if (format == GL_RGBA16F) {
            glReadPixels(0, 0, size.width(), size.height(), GL_RGBA, GL_FLOAT, pixels.data());
        } else {
            std::vector<quint32> packed(count);
            const bool ten = format == GL_RGB10_A2;
            glReadPixels(0, 0, size.width(), size.height(), GL_RGBA, ten ? GL_UNSIGNED_INT_2_10_10_10_REV : GL_UNSIGNED_BYTE, packed.data());
            const int bits = ten ? 10 : 8;
            const quint32 most = (1u << bits) - 1;
            for (size_t i = 0; i < count; i++) {
                for (int c = 0; c < 3; c++) {
                    pixels[i * 4 + c] = float((packed[i] >> (bits * c)) & most) / most;
                }
                pixels[i * 4 + 3] = 1;
            }
        }
        QFile file(m_grab + QStringLiteral(".part"));
        if (file.open(QIODevice::WriteOnly)) {
            file.write(QByteArray::number(size.width()) + ' ' + QByteArray::number(size.height()) + '\n');
            const qint64 line = qint64(size.width()) * 4 * sizeof(float);
            for (int y = size.height() - 1; y >= 0; y--) {
                file.write(reinterpret_cast<const char *>(pixels.data()) + y * line, line);
            }
            file.close();
            file.rename(m_grab);
        }
    }

    void collect()
    {
        // (a few frames later: the answer is there without waiting for it)
        while (m_queries.size() > 4) {
            const Query &query = m_queries.front();
            GLuint64 from = 0, to = 0;
            glGetQueryObjectui64v(query.stamps[0], GL_QUERY_RESULT, &from);
            glGetQueryObjectui64v(query.stamps[1], GL_QUERY_RESULT, &to);
            glDeleteQueries(2, query.stamps);
            m_times.write(QByteArray::number(query.when) + ' ' + QByteArray::number((to - from) / 1000) + ' ' + QByteArray::number(query.area) + '\n');
            m_times.flush();
            m_queries.pop_front();
        }
    }

    struct Query
    {
        GLuint stamps[2];
        qint64 when;
        qint64 area;
    };
    const QByteArray m_kind = qgetenv("ATOM_PROBE_COLOR");
    const std::shared_ptr<ColorDescription> m_color = description(m_kind);
    const QString m_grab = qEnvironmentVariable("ATOM_PROBE_GRAB");
    QFile m_times{qEnvironmentVariable("ATOM_PROBE_TIMES")};
    QTimer m_poll;
    bool m_wanted = false;
    std::unique_ptr<GLTexture> m_texture;
    std::unique_ptr<GLFramebuffer> m_framebuffer;
    std::deque<Query> m_queries;
};

KWIN_EFFECT_FACTORY(ScreenProbe, "metadata.json")

} // namespace AtomProbe

#include "probe.moc"
