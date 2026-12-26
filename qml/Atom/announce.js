.pragma library

// What the volume and brightness pop-up shows for each call of org.kde.osdService (Atom.Native Osd): the ones KNOWN has; any other is KDE's to show.
//   { icon: a Material Symbol, app: or an icon by its name, value: percent (-1: words alone), most: percent at the bar's end, name: words over the
//     bar, text: words alone, at: the screen's rectangle it's about (null: the one in use), kde: the icon's name on the bus }
function level(icon, value, kde, more) { return Object.assign({ icon: icon, app: "", value: Math.max(0, value), most: 100, name: "", text: "", at: null, kde: kde }, more || {}) }
function words(icon, text, kde, more) { return Object.assign({ icon: icon, app: "", value: -1, most: 100, name: "", text: text, at: null, kde: kde }, more || {}) }
function third(v) { return v < 34 ? "low" : v < 67 ? "medium" : "high" }
const PROFILES = { "power-saver": ["energy_savings_leaf", "Power saver"], "balanced": ["balance", "Balanced"], "performance": ["speed", "Performance"] }

const KNOWN = {
    volumeChanged: (v, most) => level(v <= 0 ? "volume_off" : v < 50 ? "volume_down" : "volume_up", v, "audio-volume-" + (v <= 0 ? "muted" : third(v)), { most: Math.max(100, most || 100) }),
    microphoneVolumeChanged: v => level(v <= 0 ? "mic_off" : "mic", v, "microphone-sensitivity-" + (v <= 0 ? "muted" : third(v)), { name: "Microphone" }),
    mediaPlayerVolumeChanged: (v, player, icon) => level(v <= 0 ? "volume_off" : v < 50 ? "volume_down" : "volume_up", v, icon, { name: player }),
    brightnessChanged: v => level("brightness_" + third(v), v, "video-display-brightness"),
    // (its name only where there's more than one screen: `many`)
    screenBrightnessChanged: (v, id, name, priority, rect, many) => level("brightness_" + third(v), v, "video-display-brightness", { name: many ? name : "", at: rect || null }),
    keyboardBrightnessChanged: v => level(v <= 0 ? "backlight_low" : "backlight_high", v, "input-keyboard-brightness", { name: "Keyboard" }),
    kbdLayoutChanged: name => words("keyboard", name, "keyboard-layout"),
    virtualDesktopChanged: name => words("select_window", name, "user-desktop"),
    touchpadEnabledChanged: on => words(on ? "touchpad_mouse" : "touchpad_mouse_off", on ? "Touchpad on" : "Touchpad off", on ? "input-touchpad-on" : "input-touchpad-off"),
    wifiEnabledChanged: on => words(on ? "wifi" : "wifi_off", on ? "Wi-Fi on" : "Wi-Fi off", on ? "network-wireless-on" : "network-wireless-off"),
    bluetoothEnabledChanged: on => words(on ? "bluetooth" : "bluetooth_disabled", on ? "Bluetooth on" : "Bluetooth off", on ? "preferences-system-bluetooth" : "preferences-system-bluetooth-inactive"),
    wwanEnabledChanged: on => words(on ? "signal_cellular_alt" : "signal_cellular_off", on ? "Mobile data on" : "Mobile data off", on ? "network-mobile-on" : "network-mobile-off"),
    virtualKeyboardEnabledChanged: on => words(on ? "keyboard" : "keyboard_off", on ? "Keyboard on screen: on" : "Keyboard on screen: off", on ? "input-keyboard-virtual-on" : "input-keyboard-virtual-off"),
    powerManagementInhibitedChanged: on => words(on ? "coffee" : "bedtime", on ? "Staying awake" : "Sleeps as usual again", on ? "speedometer" : "dialog-ok-apply"),
    powerProfileChanged: p => { const w = PROFILES[p] || ["speed", p]; return words(w[0], w[1], "battery-profile-" + p) },
    showText: (icon, text) => words("info", text, icon, { app: icon })
}
function of(what, values, many) {
    const f = KNOWN[what]
    return f ? f.apply(null, what === "screenBrightnessChanged" ? values.slice(0, 5).concat([many]) : values) : null
}
// How far along the bar its value is, and where the 100 % mark is (0: at its end)
function along(n) { return Math.max(0, Math.min(1, n.value / n.most)) }
function mark(n) { return n.most > 100 ? 100 / n.most : 0 }
// how long it stays (ms): words take longer to read
function stay(n) { return n.value < 0 ? 2600 : 1700 }
// where the plate (pw x ph) stands on a screen (w x h), clear of a taskbar there. `u`: the screen's measure
function stand(place, w, h, pw, ph, u) {
    return place === "side" ? { x: w - pw - u(48), y: Math.round((h - ph) / 2) } : { x: Math.round((w - pw) / 2), y: place === "top" ? u(64) : h - ph - u(92) }
}
