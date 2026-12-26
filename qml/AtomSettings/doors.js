.pragma library
.import "../Atom/customize/places.js" as Places

// What's behind the pages that are doors (AtomDoorPage.qml), one card each: [{ id, glyph, name, desc, words }]

// the Customize page's own places; `features`: AtomBackend's, for those that only some computers have
function customize(features) {
    return Places.open(id => (features || []).some(f => f.id === id && f.active)).map(p => ({ id: p.id, glyph: p.icon, name: p.name, desc: p.line, words: p.words || "" }))
}
// Atom Manager's sections; `now`: AtomBackend.doors
function manager(now) {
    return [
        { id: "updates", glyph: "update", name: "Updates", desc: now.updateState || "Version, release channel and updates" },
        { id: "health", glyph: "health_and_safety", name: "Health", desc: now.healthState || "Every check passes" },
        { id: "credits", glyph: "favorite", name: "Credits", desc: "Who made Atom, what it stands on" },
        { id: "system", glyph: "memory", name: "System", desc: "This machine, ready for a bug report" }
    ]
}
