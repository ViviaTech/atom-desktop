/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#include "screen.h"

#include "core/colorspace.h"
#include "core/rendertarget.h"
#include "opengl/glshader.h"
#include "opengl/gltexture.h"

#include <QVector2D>

#include <algorithm>
#include <cmath>

namespace AtomGlass
{

using namespace KWin;

GLenum pictureFormat(const RenderTarget &target)
{
    switch (target.texture() ? target.texture()->internalFormat() : GL_RGBA8) {
    case GL_RGB10_A2:
        return GL_RGB10_A2;
    case GL_RGBA16:     // (OpenGL ES can't always draw into that one)
    case GL_RGBA16F:
        return GL_RGBA16F;
    default:
        return GL_RGBA8;
    }
}

namespace
{

class Picture : public GLTexture
{
public:
    Picture(GLuint id, GLenum format, const QSize &size, int levels)
        : GLTexture(GL_TEXTURE_2D, id, format, size, levels, true, OutputTransform{})
    {
    }
};

} // namespace

std::unique_ptr<GLTexture> makePicture(GLenum format, const QSize &size, int levels)
{
    GLuint id = 0;
    glGenTextures(1, &id);
    if (!id) {
        return nullptr;
    }
    glBindTexture(GL_TEXTURE_2D, id);
    glTexStorage2D(GL_TEXTURE_2D, levels, format, size.width(), size.height());
    glBindTexture(GL_TEXTURE_2D, 0);
    return std::make_unique<Picture>(id, format, size, levels);
}

ScreenColours::ScreenColours(const ColorDescription &frame)
{
    // sRGB's red, green and blue at full light, as shares of the frame's white: the columns of fromSrgb. KWin's own
    // conversion, the one it draws sRGB windows with. (Its black isn't quite 0: under a level, left out.)
    const ColorDescription &srgb = *ColorDescription::sRGB;
    const QMatrix4x4 convert = srgb.toOther(frame, RenderingIntent::Perceptual);
    const float share = (srgb.referenceLuminance() - srgb.minLuminance()) / (frame.referenceLuminance() - frame.minLuminance());
    for (int i = 0; i < 3; i++) {
        for (int j = 0; j < 3; j++) {
            fromSrgb(i, j) = convert(i, j) * share;
            wide |= std::abs(fromSrgb(i, j) - (i == j ? 1.0f : 0.0f)) > 0.002f;
        }
    }
    toSrgb = fromSrgb.inverted();
    const float ref = frame.referenceLuminance();
    white = frame.transferFunction().nitsToEncoded(QVector3D(ref, ref, ref)).y();
    if (std::abs(white - 1.0f) < 0.002f) {
        white = 1.0f;
    }
}

QVector3D ScreenColours::stored(const QVector3D &srgb) const
{
    if (!wide) {
        return srgb * white;
    }
    const auto power = [](const QVector3D &c, float by) {
        return QVector3D(std::pow(std::max(c.x(), 0.0f), by), std::pow(std::max(c.y(), 0.0f), by), std::pow(std::max(c.z(), 0.0f), by));
    };
    return power(fromSrgb.mapVector(power(srgb, 2.2f)), 1.0f / 2.2f) * white;
}

void ScreenUniforms::find(GLShader *shader)
{
    white = shader->uniformLocation("atomWhite");
    range = shader->uniformLocation("atomRange");
    wide = shader->uniformLocation("atomWide");
    toSrgb = shader->uniformLocation("atomToSrgb");
    fromSrgb = shader->uniformLocation("atomFromSrgb");
}

void ScreenUniforms::set(GLShader *shader, const ScreenColours &colours, bool bright) const
{
    const float most = bright ? 1.0f / colours.white : 1.0f;
    shader->setUniform(white, colours.white);
    shader->setUniform(range, QVector2D(bright && colours.wide ? -most : 0.0f, most));
    shader->setUniform(wide, colours.wide ? 1.0f : 0.0f);
    shader->setUniform(toSrgb, colours.toSrgb);     // (a material only converts one way: -1, nothing set)
    shader->setUniform(fromSrgb, colours.fromSrgb);
}

} // namespace AtomGlass
