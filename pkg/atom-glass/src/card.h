/*
    The liquid glass an app window wears ("Liquid glass" as a screen's windows material): the numbers
    qml/Atom/LiquidGlass.qml gives liquid_glass.frag for `material: "card"` or `"pane"`, worked out here
    for a window's own size (KWin draws it, so there's no QML item to read them from). Windows wear the
    pane: the reference's glass for every surface that opens over the page (Liquid Glass UI's
    GlassDialog/GlassPopup/GlassToast, github.com/bilalgursen/liquid-glass, MIT).

    Keep in step with LiquidGlass.qml: tests/test_atom_glass.py builds this header and holds its
    numbers against the QML's for the same card. No KWin here (the test builds it alone).

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include <algorithm>
#include <map>
#include <string>
#include <vector>

namespace AtomGlass
{

struct Card
{
    double width = 0;           // the glass (logical px): the window's frame
    double height = 0;
    double radius = 0;          // its corners (logical px; 0 = square)
    bool dark = true;           // on a dark page the glass is dark
    double viewportWidth = 1920;    // the screen's logical size: the pull at the rim is a share of it
    double viewportHeight = 1080;
    bool pane = false;          // the pane (frosted further, for a surface over the page), else the card
};

// liquid_glass.frag's inputs for a card, by name (the record's fields: `unit` .. `shadowFlush`).
inline std::map<std::string, std::vector<float>> cardValues(const Card &c)
{
    std::map<std::string, std::vector<float>> v;
    const auto set = [&v](const char *name, std::initializer_list<double> values) {
        std::vector<float> &out = v[name];
        out.clear();
        for (double x : values) {
            out.push_back(float(x));
        }
    };
    const auto clamp01 = [](double x) {
        return std::clamp(x, 0.0, 1.0);
    };

    // the card's tuning (LiquidGlass.optics: card); a pane frosts it further
    const double refraction = 44, radialShare = 0.065, blurCenter = 0.35, blurEdge = 2.2;
    const double bendCurve = 12, bendDepth = 0.7, saturation = 1.5;
    const double frostEdge = c.pane ? 1.15 : 1, frostMix = c.pane ? 0.89 : 1;
    const double frost = c.pane ? 10.25 : 3;
    // its colours (LiquidGlass: tintColor, tintAmount, pageColor, lineColor/Alpha/Width, outlineColor/Alpha)
    const double tintGrey = c.dark ? (c.pane ? 0.0 : 0x28 / 255.0) : 1.0;
    const double tintAmount = c.pane ? 0.6 : (c.dark ? 0.62 : 0.85);
    const double page = c.dark ? 0.0 : 1.0;
    const double lineGrey = c.pane && !c.dark ? 0.0 : 1.0;
    const double lineAlpha = c.pane ? (c.dark ? 0.79 : 0.08) : (c.dark ? 0.45 : 0);
    const double lineWidth = c.pane ? 0.3 : 0.95;
    const double outlineAlpha = c.dark ? 0.17 : 0, outlineWidth = 0.1;
    // a card has no light and casts no shadow
    const double strength = 0, shadow = 0;

    // where things are (the body is the whole item)
    const double restHeight = c.height;
    const double unit = std::max(1.0, restHeight) / 120;
    const double hx = c.width / 2, hy = c.height / 2;
    const double r = std::max(0.0, c.radius);
    const bool pill = r >= std::min(hx, hy) - 0.5;
    const double bevel = std::max(2.0, pill ? 50.4 : std::min(50.4, r / unit * 1.2));
    const double band = pill ? 0 : 50.4 * 0.35 * bendDepth;
    const double corner = std::max(0.0, std::min({r, hx - 0.5, hy - 0.5})) / unit;
    const double field = std::min(std::max(corner, band), std::max(0.0, (std::min(hx, hy) - 0.5) / unit));
    set("unit", {unit});
    set("center", {hx / unit, hy / unit});
    set("halfSize", {std::max(hx / unit, 0.5), std::max(hy / unit, 0.5)});
    set("corners", {corner, corner, corner, corner});
    set("fieldCorners", {field, field, field, field});
    set("bevel", {bevel});
    set("band", {band});

    // what shows through
    set("bendMode", {1});
    set("refraction", {refraction});
    set("magnify", {0});
    set("dispersion", {0});
    set("blurCenter", {blurCenter});
    set("blurEdge", {blurEdge});
    set("radial", {radialShare * c.viewportWidth / unit, radialShare * c.viewportHeight / unit});
    set("bendCurve", {bendCurve});
    set("edgeBand", {0.35 * bendDepth});
    set("frostBlur", {frost / unit});
    set("frostEdge", {frostEdge});
    set("frostMix", {frostMix});
    set("saturation", {saturation});
    set("tint", {tintGrey, tintGrey, tintGrey, tintAmount});
    set("edgeClear", {0.2});
    set("surface", {page, page, page, 1});

    // light (none on a card)
    set("rim", {0.55 * strength});
    set("rimWidth", {1});
    set("fresnel", {0.02});
    set("inner", {0.1 * strength});
    set("topReflection", {0.3 * strength});
    set("topBase", {0.02 * strength});
    set("caustic", {0.08 * strength});
    set("lightDir", {0, -1});
    set("lightMix", {0});

    // the rim's mirror (unlit glass mirrors nothing)
    const double clearness = clamp01((1 - tintAmount) / 0.4);
    const double mirrorAmount = strength * clearness > 1e-3 ? strength * clearness : 0;
    const double reached = std::max(24.0, std::min(96.0, restHeight * 0.55));
    set("mirror", {mirrorAmount, 0.7 * mirrorAmount, 0.58 * std::max(1.0, std::min({hx, hy, reached})) / unit, 0.65});
    set("seen", {0.25, 0.35, 0.4, 1.8});
    set("bounce", {0.6, clearness});
    set("mirrorFall", {1});
    set("mirrorSoft", {reached / unit});
    set("mirrorReach", {mirrorAmount > 0 ? reached / unit : 0});
    set("underCount", {0.08, 0.24});

    // lines: a hairline just inside the rim, an outline on the edge
    set("line", {lineGrey, lineGrey, lineGrey, lineAlpha});
    set("lineSize", {lineAlpha > 0 ? (lineWidth + (outlineAlpha > 0 ? outlineWidth : 0)) / unit : 0});
    set("outline", {0, 0, 0, outlineAlpha});
    set("outlineSize", {outlineAlpha > 0 ? outlineWidth / unit : 0});

    // drop shadow (none: KWin's own window shadow stays)
    set("shadowAmount", {0.066 * shadow});
    set("shadowSoft", {20.4});
    set("shadowOffset", {11});
    set("shadowFlush", {0});
    return v;
}

} // namespace AtomGlass
