.pragma library
// The Control Center's HDR tile and page (Control.qml): pure state helpers (testable offscreen:
// tests/qml/tst_hdr.qml). `raw` is the `screens` list from ~/.local/state/rice/hdr.json; `want` maps
// connector -> desired bool while a kscreen-doctor switch is in flight.

// HDR-capable enabled screens, with this screen (`screenName`) first and optimistic `want` overlaid.
function screens(raw, want, screenName) {
    if (!Array.isArray(raw) || raw.length === 0) return []
    const w = want || ({})
    const out = raw.map(s => ({
        connector: String(s.connector || ""),
        id: String(s.id || ""),
        name: String(s.name || ""),
        label: String(s.label || ""),
        internal: !!s.internal,
        tv: !!s.tv,
        hdr: w[s.connector] !== undefined ? !!w[s.connector] : !!s.hdr,
        here: !!screenName && s.connector === screenName,
    }))
    out.sort((a, b) => (b.here ? 1 : 0) - (a.here ? 1 : 0))
    return out
}

// The tile's subtitle: "On"/"Off" when unambiguous, naming the screen when the sole HDR display is another
// screen (or naming the lit ones when several screens support HDR).
function subtitle(list, total) {
    if (!list || list.length === 0) return "Off"
    if (list.length === 1) {
        const s = list[0]
        const tag = total > 1 && !s.here ? " · " + (s.label || s.name || s.connector) : ""
        return (s.hdr ? "On" : "Off") + tag
    }
    const lit = list.filter(s => s.hdr)
    if (lit.length === 0) return "Off"
    if (lit.length === list.length && list.length > 2) return "All screens"
    return lit.map(s => s.label || s.name || s.connector).join(", ")
}

// What clicking the HDR tile body switches: { connectors: [...], on: bool } or null.
// With one HDR screen: flips it. With several: if any is on, turns the lit ones off; if all are off, turns
// this screen on when it supports HDR, else every HDR-capable screen.
function togglePlan(list) {
    if (!list || list.length === 0) return null
    if (list.length === 1) return { connectors: [list[0].connector], on: !list[0].hdr }
    const lit = list.filter(s => s.hdr)
    if (lit.length > 0) return { connectors: lit.map(s => s.connector), on: false }
    const here = list.find(s => s.here)
    return { connectors: here ? [here.connector] : list.map(s => s.connector), on: true }
}

// Subtitle for one screen's row on the HDR sub-page.
function rowSub(s) {
    if (!s) return ""
    const state = s.hdr ? "On" : "Off"
    if (s.here) return state + "  ·  This screen"
    if (s.label && s.label !== s.name) return state + "  ·  " + s.label
    return state
}
