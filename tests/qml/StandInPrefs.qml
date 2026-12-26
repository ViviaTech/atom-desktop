pragma Singleton
import QtQuick
import "things.js" as Own
import "test.js" as Test

// A stand-in for Atom Prefs in the offscreen material tests (tests/test_materials.py copies it beside Material.qml
// as Prefs.qml): the real one watches the user's settings (and needs Atom.Native). It knows Atom's own materials (Rice's
// things.js, as the real one) and the test's (test.js, written by the test: ROOT, the repo; MATERIALS, things as
// atom/addons/index.py says them; PARAMS, their options' values).
QtObject {
    readonly property real grainAlpha: 0.05
    readonly property var fields: {
        const out = {}
        for (const t of Own.THINGS.material.concat(Test.MATERIALS))
            if (t.qsb) out[t.key] = Object.assign({}, t, { qsb: "file://" + (t.qsb[0] === "/" ? "" : Test.ROOT + "/") + t.qsb })
        return out
    }
    function materialInfo(id) { return fields[id] || null }
    function surfaceVeil(m) { const i = materialInfo(m); return i ? i.surfaces.veil : 0 }
    function materialGrain(m) { const i = materialInfo(m); return i ? i.grain : 0 }
    function materialBlurs(m) { const i = materialInfo(m); return !!i && i.ground === "live" }
    function materialTransparent(m) { const i = materialInfo(m); return !!i && i.ground === "transparent" }
    function materialSeeThrough(m) { return m === "liquid" || materialBlurs(m) || materialTransparent(m) }
    function materialParams(id) {
        const i = materialInfo(id), own = Test.PARAMS[id] || {}, v = [0, 0, 0, 0]
        for (const [k, o] of ((i && i.options) || []).slice(0, 4).entries()) v[k] = own[o.id] !== undefined ? own[o.id] : o.default
        return Qt.vector4d(v[0], v[1], v[2], v[3])
    }
}
