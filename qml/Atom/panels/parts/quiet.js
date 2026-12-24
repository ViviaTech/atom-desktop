.pragma library
// How long Do Not Disturb lasts (the control center; tests/qml/tst_quiet.qml).
const FOREVER = 1000 * 3600 * 24 * 365          // (KDE has no "until I turn it off": a date this far away or more says it)

function at(now, days, h) { return new Date(now.getFullYear(), now.getMonth(), now.getDate() + days, h, 0, 0, 0) }

// the choices at `now`: [{ id, title, until: Date }]
function options(now) {
    const out = [{ id: "hour", title: "For an hour", until: new Date(now.getTime() + 3600 * 1000) }]
    const h = now.getHours()
    if (h >= 5 && h < 17) out.push({ id: "evening", title: "Until this evening", until: at(now, 0, 18) })
    out.push(h < 5 ? { id: "morning", title: "Until the morning", until: at(now, 0, 8) } : { id: "morning", title: "Until tomorrow morning", until: at(now, 1, 8) })
    out.push({ id: "forever", title: "Until I turn it off", until: new Date(now.getTime() + 10 * FOREVER) })
    return out
}
function on(until, now) { return !!until && !isNaN(until) && until > now }
function forever(until, now) { return on(until, now) && until - now >= FOREVER }
// "Until 18:00", "Until Fri 08:00"; `time` and `day` write a date in the user's own way
function label(until, now, time, day) {
    if (!on(until, now)) return "Do Not Disturb"
    if (forever(until, now)) return "Silenced"
    // (the coming night and its morning need no day)
    return "Until " + (until - now < 20 * 3600 * 1000 ? "" : day(until) + " ") + time(until)
}
