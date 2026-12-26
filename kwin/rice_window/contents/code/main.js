/*
    Rice window motion (plasma-rice): KWin's Scale effect with the rice's motion tokens.
    Open: fade in from 96 % size, OutCubic. Close: fade out to 98 %, InCubic, a little quicker. Style (the setting
    motion.open) makes that a plain fade, or a rise from a little lower. Fades: minimizing is the same fade.
    Small scales on purpose: the user chose "smooth and subtle" over glide/zoom effects.

    Based on scale/main.js:
    SPDX-FileCopyrightText: 2018, 2021 Vlad Zahorodnii <vlad.zahorodnii@kde.org>
    SPDX-License-Identifier: GPL-2.0-or-later
*/

"use strict";

const blacklist = {
    // The logout screen has to be animated only by the logout effect.
    "ksmserver ksmserver": [],
    "ksmserver-logout-greeter ksmserver-logout-greeter": [],

    // KDE Plasma splash screen has to be animated only by the login effect.
    "ksplashqml ksplashqml": [],

    "spectacle org.kde.spectacle": ["region-editor"],
};

class RiceWindowEffect {
    constructor() {
        effect.configChanged.connect(this.loadConfig.bind(this));
        effect.animationEnded.connect(this.cleanupForcedRoles.bind(this));
        effects.windowAdded.connect(this.slotWindowAdded.bind(this));
        effects.windowClosed.connect(this.slotWindowClosed.bind(this));
        effects.windowDataChanged.connect(this.slotWindowDataChanged.bind(this));
        effects.windowAdded.connect(this.follow.bind(this));
        effects.stackingOrder.forEach(this.follow.bind(this));

        this.loadConfig();
    }

    loadConfig() {
        // animationTime() follows the system animation speed, like the rest of the rice's motion
        this.inDuration = animationTime(effect.readConfig("InDuration", 200) || 200);
        this.outDuration = animationTime(effect.readConfig("OutDuration", 160) || 160);
        this.inScale = effect.readConfig("InScale", 0.96);
        this.outScale = effect.readConfig("OutScale", 0.98);
        this.style = String(effect.readConfig("Style", "grow"));
        this.fades = effect.readConfig("Fades", false);
        this.rise = effect.readConfig("Rise", 28);
    }

    // where a window comes from (`arriving`) or goes to, as the style has it
    ways(arriving) {
        const end = arriving ? "from" : "to", out = [{ type: Effect.Opacity, [end]: 0 }];
        if (this.style === "rise") {
            out.push({ type: Effect.Translation, [end]: { value1: 0, value2: arriving ? this.rise : this.rise / 2 } });
        } else if (this.style !== "fade") {
            out.push({ type: Effect.Scale, [end]: arriving ? this.inScale : this.outScale });
        }
        return out;
    }

    follow(window) {
        window.minimizedChanged.connect(this.slotMinimizedChanged.bind(this, window));
    }

    // (only where no other effect does it: magic lamp and squash are off then)
    slotMinimizedChanged(window) {
        if (!this.fades || effects.hasActiveFullScreenEffect || !RiceWindowEffect.isAnimatedWindow(window)) {
            return;
        }
        const goes = window.minimized, before = goes ? "riceBack" : "riceAway";
        if (window[before]) {
            cancel(window[before]);
            delete window[before];
        }
        this.setupForcedRoles(window);
        window[goes ? "riceAway" : "riceBack"] = animate({
            window: window,
            curve: goes ? QEasingCurve.InCubic : QEasingCurve.OutCubic,
            duration: goes ? this.outDuration : this.inDuration,
            keepAlive: false,
            animations: this.ways(!goes)
        });
    }

    static isAnimatedWindow(window) {
        // Plasmashell's own surfaces (panels, Glimpse, desktop) share one window class and animate
        // themselves; only its decorated windows (settings dialogs) are normal windows.
        if (window.windowClass == "plasmashell plasmashell"
                || window.windowClass == "plasmashell org.kde.plasmashell") {
            return window.hasDecoration;
        }

        const blacklistedTags = blacklist[window.windowClass];
        if (blacklistedTags && (blacklistedTags.length === 0 || blacklistedTags.includes(window.tag))) {
            return false;
        }

        if (window.hasDecoration) {
            return true;
        }

        // Menus, tooltips and dropdowns belong to rice_popups.
        if (window.popupWindow) {
            return false;
        }

        // Don't animate the outline and the screenlocker as it looks bad.
        if (window.lockScreen || window.outline) {
            return false;
        }

        // Override-redirect windows are usually UI bits that animate on their own terms.
        if (!window.managed) {
            return false;
        }

        return window.normalWindow || window.dialog;
    }

    setupForcedRoles(window) {
        // keep translucent windows blurred while they're being scaled
        window.setData(Effect.WindowForceBackgroundContrastRole, true);
        window.setData(Effect.WindowForceBlurRole, true);
    }

    cleanupForcedRoles(window) {
        window.setData(Effect.WindowForceBackgroundContrastRole, null);
        window.setData(Effect.WindowForceBlurRole, null);
    }

    slotWindowAdded(window) {
        if (effects.hasActiveFullScreenEffect) {
            return;
        }
        if (!RiceWindowEffect.isAnimatedWindow(window)) {
            return;
        }
        if (!window.visible) {
            return;
        }
        if (effect.isGrabbed(window, Effect.WindowAddedGrabRole)) {
            return;
        }
        this.setupForcedRoles(window);
        window.riceInAnimation = animate({
            window: window,
            curve: QEasingCurve.OutCubic,
            duration: this.inDuration,
            animations: this.ways(true)
        });
    }

    slotWindowClosed(window) {
        if (effects.hasActiveFullScreenEffect) {
            return;
        }
        if (!RiceWindowEffect.isAnimatedWindow(window)) {
            return;
        }
        if (!window.visible || window.skipsCloseAnimation) {
            return;
        }
        if (effect.isGrabbed(window, Effect.WindowClosedGrabRole)) {
            return;
        }
        if (window.riceInAnimation) {
            cancel(window.riceInAnimation);
            delete window.riceInAnimation;
        }
        this.setupForcedRoles(window);
        window.riceOutAnimation = animate({
            window: window,
            curve: QEasingCurve.InCubic,
            duration: this.outDuration,
            animations: this.ways(false)
        });
    }

    slotWindowDataChanged(window, role) {
        // another effect (e.g. magic lamp, a dialog parent) took the window over: let go
        if (role == Effect.WindowAddedGrabRole) {
            if (window.riceInAnimation && effect.isGrabbed(window, role)) {
                cancel(window.riceInAnimation);
                delete window.riceInAnimation;
                this.cleanupForcedRoles(window);
            }
        } else if (role == Effect.WindowClosedGrabRole) {
            if (window.riceOutAnimation && effect.isGrabbed(window, role)) {
                cancel(window.riceOutAnimation);
                delete window.riceOutAnimation;
                this.cleanupForcedRoles(window);
            }
        }
    }
}

new RiceWindowEffect();
