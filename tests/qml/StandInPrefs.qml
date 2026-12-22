pragma Singleton
import QtQuick
import "materials/builtin.js" as BuiltinMaterials
import "user.js" as UserMaterials

// A stand-in for Atom Prefs in the offscreen material tests (tests/test_materials.py copies it beside Material.qml
// as Prefs.qml): the real one watches the user's settings (and needs Atom.Native). It knows the built-in materials
// (builtin.js, as the real one) and the test's own (user.js: {MATERIALS, PARAMS}, written by the test).
QtObject {
    readonly property real grainAlpha: 0.05
    function materialInfo(id) { return BuiltinMaterials.MATERIALS[id] || UserMaterials.MATERIALS[id] || null }
    function surfaceVeil(m) { const i = materialInfo(m); return i ? i.surfaceVeil : 0 }
    function materialGrain(m) { const i = materialInfo(m); return i ? i.grain : 0 }
    function materialBlurs(m) { const i = materialInfo(m); return !!i && i.kind === "live" }
    function materialTransparent(m) { const i = materialInfo(m); return !!i && i.kind === "transparent" }
    function materialSeeThrough(m) { return m === "liquid" || materialBlurs(m) || materialTransparent(m) }
    function surfaceModifiers(area) { return { adaptive: area === "taskbar_docked", scrim: 0, tint: "", tintAlpha: 0, frost: 0 } }
    function hasLocalModifiers(area) { return area === "taskbar_docked" }
    function localModifierLabel(area) { return area === "taskbar_docked" ? "Adaptive" : "" }
    function modifierTint(area, pal) { return { color: "transparent", alpha: 0 } }
    function combineTint(aColor, aAlpha, bColor, bAlpha) { return { color: "transparent", alpha: 0 } }
    function dockedLayer(mat, pal, stripInfo, overflowing, dockFactor) { return { color: "transparent", alpha: 0, frost: 0 } }
    function materialParams(id) {
        const i = materialInfo(id)
        const own = UserMaterials.PARAMS[id] || {}
        const v = [0, 0, 0, 0]
        const ps = i && i.params ? i.params : []
        for (let k = 0; k < ps.length && k < 4; k++)
            v[k] = own[ps[k].id] !== undefined ? own[ps[k].id] : ps[k].default
        return Qt.vector4d(v[0], v[1], v[2], v[3])
    }
}
