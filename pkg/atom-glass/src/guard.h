/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

namespace AtomGlass::Guard
{

// A glass that crashes KWin must not keep the desktop from coming up. KWin starts again after a crash and would load
// it again, so each start of the effect is noted in ~/.local/state/rice/glass-guard.json ($ATOM_GLASS_GUARD: another
// file) and wiped once it's cleanly gone. After s_most starts within s_window seconds that never ended cleanly, this
// build of it stays off, until another one is installed or `rice.py glass on` (atom/glass.py, which also says so).

// Not kept off? (KWin asks before it loads the effect.)
bool allows();
// The effect was made: one more start.
void started();
// The effect is going, cleanly.
void ended();

} // namespace AtomGlass::Guard
