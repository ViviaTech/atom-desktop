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
