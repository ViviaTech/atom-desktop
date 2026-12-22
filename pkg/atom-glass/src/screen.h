/*
    What a frame is drawn into, and what that asks of the effect's own drawing. KWin mixes every frame in gamma 2.2,
    but not always in sRGB's: on an HDR screen the colours are BT.2020's and sRGB's white lies well under the
    brightest one, on a screen KWin dims (or warms at night) white lies lower too, and a wide-gamut screen has
    primaries of its own. KWin converts every window it draws; the glass and the materials work in sRGB, so their
    colours go through the same conversion here (screen.glsl does it, with the numbers of ScreenColours).

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include <QMatrix4x4>
#include <QVector3D>

#include <epoxy/gl.h>

#include <memory>

namespace KWin
{
class ColorDescription;
class GLShader;
class GLTexture;
class RenderTarget;
}

namespace AtomGlass
{

// The format a copy of the frame needs to hold all the frame does: 8 bits per colour on an ordinary screen.
GLenum pictureFormat(const KWin::RenderTarget &target);

// A texture in that format (KWin's GLTexture::allocate makes 8-bit ones whatever format it's asked for). nullptr: no.
std::unique_ptr<KWin::GLTexture> makePicture(GLenum format, const QSize &size, int levels);

struct ScreenColours
{
    float white = 1.0f;         // sRGB's white as the frame stores it
    bool wide = false;          // its primaries aren't sRGB's:
    QMatrix4x4 toSrgb;          // linear light, white = 1, to sRGB's and back
    QMatrix4x4 fromSrgb;

    explicit ScreenColours(const KWin::ColorDescription &frame);

    // An sRGB colour as the frame stores it.
    QVector3D stored(const QVector3D &srgb) const;
};

// Where a shader has screen.glsl's uniforms.
struct ScreenUniforms
{
    int white = -1;
    int range = -1;
    int wide = -1;
    int toSrgb = -1;
    int fromSrgb = -1;

    void find(KWin::GLShader *shader);
    // bright: what shines brighter than white stays so (else white is the most there is).
    void set(KWin::GLShader *shader, const ScreenColours &colours, bool bright) const;
};

} // namespace AtomGlass
