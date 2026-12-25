import QtQuick

// What the modules' overlays have to say on the desk's clock (`_desk.overlays`): one message shows, the one of the
// highest priority. A message is { active, priority, text, color, wrap, onClick, handlesUpdates }.
QtObject {
    id: notices
    property var all: ({})
    function set(id, spec) {
        const next = Object.assign({}, all)
        next[id] = spec
        all = next
    }
    function clear(id) {
        if (!(id in all)) return
        const next = Object.assign({}, all)
        delete next[id]
        all = next
    }
    readonly property var top: {
        let best = null
        for (const k in all) {
            const n = all[k]
            if (!n || !n.active || !n.text) continue
            if (!best || (Number(n.priority) || 0) > (Number(best.priority) || 0)) best = n
        }
        return best
    }
    readonly property bool updatesClaimed: {
        for (const k in all) if (all[k] && all[k].handlesUpdates === true) return true
        return false
    }
}
