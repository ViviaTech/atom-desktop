/*
    How the frost of a big glass is drawn. liquid_glass.frag's own way takes 32 reads of the picture behind and 32
    shape calculations for every pixel; a big glass is that times millions. Its frost is smooth, so it's drawn ahead on
    a coarser grid instead (frost.glsl): what lies behind, bent as the glass bends it, is gathered on that grid and
    blurred by a gaussian across and down, and the glass reads it once per pixel. The grid's texel is the biggest that
    leaves the gaussian wide enough to hide it, so more frost costs less, not more.

    The numbers here make it as soft as the 32 taps are, whatever the frost: tests/test_atom_glass.py builds this
    header and holds the two together. No KWin here (the test builds it alone).

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include <algorithm>
#include <cmath>

namespace AtomGlass
{

struct FrostPlan
{
    int level = -1;         // a texel of its grid is 2^level device px; -1: not drawn ahead, tapped as the .frag does
    double sigma = 0;       // the gaussian's deviation, texels
    int reach = 0;          // how far its taps go, texels (even)
};

// The variance of a gaussian of deviation s sampled at whole texels, `reach` of them to each side.
inline double sampledVariance(double s, int reach)
{
    double sum = 1.0, spread = 0.0;
    for (int i = 1; i <= reach; ++i) {
        const double w = 2.0 * std::exp(-0.5 * i * i / (s * s));
        sum += w;
        spread += w * i * i;
    }
    return spread / sum;
}

// sigma: the frost's deviation, device px; area: the glass's, device px.
inline FrostPlan frostPlan(double sigma, double area)
{
    FrostPlan plan;
    if (sigma <= 0 || area < 256 * 256) {
        return plan;
    }
    // How soft the 32 taps come out (px, squared): a gaussian cut off at 2.5 deviations, and the mips they read.
    const double mip = std::max(0.8 * sigma / std::sqrt(2.0), 1.0);
    const double wanted = 0.8564 * sigma * sigma + mip * mip / 4.0 - 1.0 / 12.0;
    int level = 0;
    while (level < 6 && sigma / (2 << level) >= 1.4) {
        ++level;
    }
    // (less what the grid itself softens: gathering 1 3 3 1 around each texel, and reading between them)
    const double left = wanted / std::pow(4.0, level) - (level > 0 ? 0.1875 + 0.1667 : 0.0);
    plan.level = level;
    plan.reach = std::max(2, 2 * int(std::ceil(std::sqrt(left) * 1.4)));
    // (cut off and at whole texels, a gaussian is a little narrower than its number)
    double low = 0.2, high = 2.0 * std::sqrt(left) + 1.0;
    for (int i = 0; i < 24; ++i) {
        plan.sigma = (low + high) / 2.0;
        (sampledVariance(plan.sigma, plan.reach) < left ? low : high) = plan.sigma;
    }
    return plan;
}

} // namespace AtomGlass
