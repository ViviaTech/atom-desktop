import QtQuick

// The keys of a list, for a Repeater whose items live on while the list around them changes: only what comes or goes is made or taken
// away, and what moves is moved. `keep`: the one in someone's hand, which stays (where it was) even when the list no longer has it: an
// item that goes takes the drag with it. Role: `key`.
ListModel {
    id: list
    property string keep: ""
    property var wanted: []
    onKeepChanged: list.sync(list.wanted)
    function sync(keys) {
        list.wanted = keys
        const want = keys.slice()
        if (list.keep && want.indexOf(list.keep) < 0) for (let i = 0; i < list.count; i++) if (list.get(i).key === list.keep) want.splice(i, 0, list.keep)
        for (let i = list.count - 1; i >= 0; i--) if (want.indexOf(list.get(i).key) < 0) list.remove(i)
        for (let i = 0; i < want.length; i++) {
            if (i < list.count && list.get(i).key === want[i]) continue
            let from = -1
            for (let j = i + 1; j < list.count && from < 0; j++) if (list.get(j).key === want[i]) from = j
            if (from >= 0) list.move(from, i, 1)
            else list.insert(i, { key: want[i] })
        }
    }
}
