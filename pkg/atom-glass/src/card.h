/*
    The liquid glass (or transparent blur-bypass passthrough) an app window wears ("Liquid glass" or
    "Clear" as a screen's windows material): the numbers qml/Atom/LiquidGlass.qml gives liquid_glass.frag
    for `material: "card"` (what carries text), `"pane"` or `"glass"` (a control's), plus `clear` (sharp
    passthrough over KWin's blur), worked out here for a window's own size (KWin draws it, so there's no
    QML item to read them from).

    Keep in step with LiquidGlass.qml: tests/test_atom_glass.py builds this header and holds its
    numbers against the QML's for the same modes. No KWin here (the test builds it alone).

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include <algorithm>
#include <initializer_list>
#include <iterator>
#include <map>
#include <string>
#include <string_view>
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
    bool pane = false;          // legacy: the pane (frosted further), else the card
    bool glass = false;         // a control's glass (`material: "glass"` in LiquidGlass.qml)
    bool clear = false;         // true transparency passthrough (sharp mip-0 copy over KWin blur)
    bool coloured = false;      // the glass is `colour` (sRGB 0..1; LiquidGlass's tintColor), not its own
    double colour[3] = {0, 0, 0};
    double amount = -1;         // how much of it (LiquidGlass's tintAmount, 0..1; < 0: its own)
    double frost = -1;          // its frost, logical px (< 0: its own)
    double hueR = 0.0;          // a layer over the glass's tint (LiquidGlass's hueColor, hueAlpha; sRGB 0..1)
    double hueG = 0.0;
    double hueB = 0.0;
    double hueAlpha = 0.0;
};

// Emits every liquid_glass.frag record field (`unit` .. `shadowFlush`) to `set(name, values)`.
// Shared by fillCardUniforms() (zero-allocation hot path) and cardValues() (map view for tests).
template<typename Set>
inline void emitCard(const Card &c, Set &&set)
{
    const auto clamp01 = [](double x) {
        return std::clamp(x, 0.0, 1.0);
    };

    const bool unified = c.glass && !c.clear;
    const bool isCard = !c.glass && !c.clear;
    const bool isPane = isCard && c.pane;

    const double bendMode = isCard ? 1.0 : 0.0;
    const double refraction = c.clear ? 0.0 : 44.0;
    const double radialShare = isCard ? 0.065 : 0.0;
    const double dispersion = unified ? 0.12 : 0.0;
    // -10 forces textureLod to mip 0 (exact sharp capture) for Clear transparent passthrough
    const double blurCenter = c.clear ? -10.0 : 0.35;
    const double blurEdge = c.clear ? -10.0 : 2.2;
    const double bendCurve = isCard ? 12.0 : 1.6;
    const double bendDepth = isCard ? 0.7 : 1.0;
    const double saturation = isCard ? 1.5 : 1.0;
    const double frostEdge = isPane ? 1.15 : 1.0;
    const double frostMix = isPane ? 0.89 : 1.0;
    const double baseFrost = c.clear ? 0.0 : (unified ? 0.0 : (isPane ? 10.25 : 3.0));
    const double frost = c.clear ? 0.0 : (c.frost >= 0.0 ? c.frost : baseFrost);

    const double tintGrey = c.dark ? (isCard && !isPane ? 0x28 / 255.0 : 0.0) : 1.0;
    const double baseTintA = c.clear ? 0.0 : clamp01(c.amount >= 0.0 ? c.amount : (isCard && !isPane ? (c.dark ? 0.62 : 0.85) : 0.6));
    const double baseR = c.coloured ? c.colour[0] : tintGrey;
    const double baseG = c.coloured ? c.colour[1] : tintGrey;
    const double baseB = c.coloured ? c.colour[2] : tintGrey;
    const double effHueA = clamp01(c.hueAlpha);
    const double effTintA = effHueA > 0.001 ? clamp01(1.0 - (1.0 - baseTintA) * (1.0 - effHueA)) : baseTintA;
    double tintR = baseR, tintG = baseG, tintB = baseB;
    if (effHueA > 0.001 && effTintA > 1e-4) {
        const double wBase = baseTintA * (1.0 - effHueA);
        const double inv = 1.0 / effTintA;
        tintR = (baseR * wBase + c.hueR * effHueA) * inv;
        tintG = (baseG * wBase + c.hueG * effHueA) * inv;
        tintB = (baseB * wBase + c.hueB * effHueA) * inv;
    }

    const double page = c.dark ? 0.0 : 1.0;
    const double lineGrey = isPane && !c.dark ? 0.0 : 1.0;
    const double lineAlpha = isPane ? (c.dark ? 0.79 : 0.08) : (isCard && c.dark ? 0.45 : 0.0);
    const double lineWidth = isPane ? 0.3 : 0.95;
    const double outlineAlpha = isCard && c.dark ? 0.17 : 0.0;
    const double outlineWidth = 0.1;
    // unified glass keeps LiquidGlass's studio rim light; card/pane/clear have no studio light; KWin keeps window shadow
    const double strength = unified ? 1.0 : 0.0;
    const double shadow = 0.0;

    // where things are (the body is the whole item)
    const double restHeight = c.height;
    const double unit = (unified || c.clear ? std::min(120.0, std::max(1.0, restHeight)) : std::max(1.0, restHeight)) / 120.0;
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
    set("bendMode", {bendMode});
    set("refraction", {refraction});
    set("magnify", {0});
    set("dispersion", {dispersion});
    set("blurCenter", {blurCenter});
    set("blurEdge", {blurEdge});
    set("radial", {radialShare * c.viewportWidth / unit, radialShare * c.viewportHeight / unit});
    set("bendCurve", {bendCurve});
    set("edgeBand", {0.35 * bendDepth});
    set("frostBlur", {frost / unit});
    set("frostEdge", {frostEdge});
    set("frostMix", {frostMix});
    set("saturation", {saturation});
    set("tint", {tintR, tintG, tintB, effTintA});
    set("edgeClear", {0.2});
    set("surface", {page, page, page, 1});

    // light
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
    const double clearness = clamp01((1.0 - baseTintA) / 0.4);
    const double mirrorAmount = strength * clearness > 1e-3 ? strength * clearness : 0.0;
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
}

// Writes liquid_glass.frag's record fields into `out` in `fields` order with zero heap allocations.
// `fields` is a contiguous range of entries with `.name` (C-string) and `.floats` (int), e.g. AtomGlass::kFields.
// Returns total floats written (0 if `capacity` is too small). If `matched` is non-null, writes how many
// fields in `fields` were populated.
template<typename Fields>
inline int fillCardUniforms(const Card &c, const Fields &fields, float *out, int capacity, int *matched = nullptr)
{
    int total = 0;
    for (const auto &field : fields) {
        total += field.floats;
    }
    if (total > capacity) {
        if (matched) {
            *matched = 0;
        }
        return 0;
    }
    std::fill_n(out, total, 0.0f);
    const size_t n = std::size(fields);
    size_t cursor = 0;
    int cursorOffset = 0;
    int found = 0;
    emitCard(c, [&](const char *name, std::initializer_list<double> values) {
        auto writeAt = [&](size_t idx, int offset) {
            if (std::string_view(fields[idx].name) == name && int(values.size()) == fields[idx].floats) {
                int k = 0;
                for (double x : values) {
                    out[offset + k++] = float(x);
                }
                ++found;
                return true;
            }
            return false;
        };
        if (cursor < n && writeAt(cursor, cursorOffset)) {
            cursorOffset += fields[cursor].floats;
            ++cursor;
            return;
        }
        int offset = 0;
        for (size_t i = 0; i < n; ++i) {
            if (writeAt(i, offset)) {
                return;
            }
            offset += fields[i].floats;
        }
    });
    if (matched) {
        *matched = found;
    }
    return total;
}

// liquid_glass.frag's inputs for a window, by name (the record's fields: `unit` .. `shadowFlush`).
inline std::map<std::string, std::vector<float>> cardValues(const Card &c)
{
    std::map<std::string, std::vector<float>> v;
    emitCard(c, [&v](const char *name, std::initializer_list<double> values) {
        std::vector<float> &out = v[name];
        out.clear();
        for (double x : values) {
            out.push_back(float(x));
        }
    });
    return v;
}

} // namespace AtomGlass
