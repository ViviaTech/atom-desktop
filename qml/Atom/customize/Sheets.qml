pragma ComponentBehavior: Bound
import QtQuick
import Rice

// The sheets of the place you're in and of the parts of it you went into, each over the one it came from.
Item {
    id: stack
    required property Ui ui
    required property Here c
    required property var host
    property var levels: []                     // from places.js, the last one is on top
    property var kept: ({})                     // key -> level, for the sheets there are
    readonly property Item front: { stack.count; return all.count ? all.itemAt(all.count - 1) : null }
    readonly property int count: all.count

    onLevelsChanged: stack.sync()
    Component.onCompleted: stack.sync()
    function sync() {
        const kept = {}
        for (const l of stack.levels) kept[l.key] = l
        stack.kept = kept
        keys.sync(stack.levels.map(l => l.key))
    }
    KeyedList { id: keys }
    Repeater {
        id: all
        model: keys
        Sheet {
            required property string key
            required property int index
            width: stack.width
            ui: stack.ui; c: stack.c; host: stack.host
            room: stack.height
            level: stack.kept[key] || last
            property var last: ({ key: "", at: [], name: "", groups: [] })
            Component.onCompleted: if (stack.kept[key]) last = stack.kept[key]
            under: keys.count - 1 - index
        }
    }
}
