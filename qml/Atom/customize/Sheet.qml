import QtQuick
import Rice
import "places/rows.js" as R

// One sheet of settings: its name, what can be done with all of it, and its rows. Under another one (`under` of them) it steps back to
// the left, smaller and darker, with its name down its edge: pressing it comes back to it.
Item {
    id: sheet
    required property Ui ui
    required property Here c
    required property var host
    required property var level                 // { key, at, name, icon, line, groups, tools: [act] }
    required property int under
    required property real room                 // how high it can be
    property bool gone: false                   // it's on its way out
    property bool back: false                   // ... to the side it came from: you went back from it
    property bool late: false                   // it waits a moment before it comes
    readonly property bool front: sheet.under === 0
    readonly property bool open: sheet.front && !sheet.gone && sheet.come >= 0.5 && inside.opacity >= 0.5     // it can be used
    readonly property alias view: flick
    readonly property bool mine: (sheet.level.groups || []).some(g => g && R.mine(sheet.c, g))        // some of it is the one screen's alone
    readonly property bool onlyHere: (sheet.level.groups || []).some(g => g && R.onlyHere(sheet.c, g))
    readonly property alias rows: list
    property bool here: false                   // it's there: what changes now is seen to change
    property real come: 0                       // how far in it is, 0 to 1 (one that lies under another from the start only fades in)
    property real deep: sheet.under             // how far under, on its way
    property real off: 0                        // how far out
    property bool slides: true
    Component.onCompleted: { sheet.slides = sheet.under === 0; coming.start(); Qt.callLater(() => { if (sheet) sheet.here = true }) }
    SequentialAnimation {
        id: coming
        PauseAnimation { duration: sheet.late ? sheet.ui.ms(70) : 0 }
        Glide { ui: sheet.ui; target: sheet; property: "come"; to: 1 }
    }
    Behavior on deep { enabled: sheet.here; Glide { ui: sheet.ui } }
    Behavior on off { NumberAnimation { duration: sheet.ui.ms(150); easing.type: Easing.OutQuad } }
    onGoneChanged: { sheet.off = sheet.gone ? 1 : 0; if (!sheet.gone && sheet.come < 1) coming.restart() }

    property real over: 0                       // how high the one on top is: as high as that while it's under it
    readonly property real full: Math.min(sheet.room, head.height + list.height + ui.d(44))
    height: !sheet.front && sheet.over > 0 ? sheet.over : sheet.full
    Behavior on height { enabled: sheet.here && sheet.open; Glide { ui: sheet.ui; of: 420 } }
    transformOrigin: Item.Left
    x: (sheet.slides ? (1 - sheet.come) * ui.d(70) : 0) - sheet.deep * ui.d(42) + (sheet.back ? sheet.off * ui.d(40) : 0)
    scale: 1 - sheet.deep * 0.035
    opacity: Math.min(1, sheet.come * 1.15) * (1 - sheet.off) * Math.max(0, Math.min(1, 3 - sheet.deep))
    visible: opacity > 0
    enabled: !sheet.gone

    Rectangle {                                 // (over another one, or over the picture, it lets nothing of that through)
        anchors.fill: parent
        radius: sheet.ui.d(30)
        color: sheet.front ? C.alpha(sheet.ui.plate, sheet.level.at.length > 1 || sheet.host.close ? 1 : sheet.ui.plate.a) : C.mix(sheet.ui.pal.surfaceLowest, sheet.ui.pal.surfaceHigh, 0.4)
        border { width: 1; color: sheet.ui.rim }
        Behavior on color { enabled: sheet.here; ColorAnimation { duration: sheet.ui.ms(240) } }
    }
    MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: event => event.accepted = true }      // (the picture behind doesn't take what misses a row)

    Item {
        id: inside
        anchors.fill: parent
        opacity: sheet.front ? 1 : 0
        visible: opacity > 0
        enabled: sheet.front
        Behavior on opacity { enabled: sheet.here; NumberAnimation { duration: sheet.ui.ms(150) } }
        Item {
            id: head
            width: parent.width
            height: sheet.ui.d(76)
            PushChip { id: back; visible: sheet.level.at.length > 1; anchors { left: parent.left; leftMargin: sheet.ui.d(18); verticalCenter: parent.verticalCenter; verticalCenterOffset: sheet.ui.d(4) } ui: sheet.ui; quiet: true; icon: sheet.level.picks ? "check" : "arrow_back"; label: sheet.level.picks ? "Done" : "Back"; line: sheet.level.picks ? "That's the one." : "Back to where you came from."; onPressed: sheet.host.back() }
            Label {
                anchors { left: back.visible ? back.right : parent.left; leftMargin: sheet.ui.d(back.visible ? 6 : 26); right: tools.left; rightMargin: sheet.ui.d(10); verticalCenter: back.verticalCenter }
                ui: sheet.ui; wide: true; size: 27; weight: 620
                text: sheet.level.name
            }
            Row {
                id: tools
                anchors { right: parent.right; rightMargin: sheet.ui.d(24); verticalCenter: back.verticalCenter }
                spacing: sheet.ui.d(6)
                Press {                         // whose this is: one screen's (a press puts it on the others, or takes theirs), or everybody's
                    id: whose
                    readonly property bool one: sheet.mine && (!sheet.c.all || sheet.onlyHere)
                    ui: sheet.ui
                    visible: sheet.front && sheet.c.many && sheet.level.shared !== true
                    enabled: whose.one
                    focusStop: visible && enabled
                    cursor: whose.one ? Qt.PointingHandCursor : Qt.ArrowCursor
                    anchors.verticalCenter: parent.verticalCenter
                    width: screen.implicitWidth + sheet.ui.d(whose.one ? 40 : 20); height: sheet.ui.d(29)
                    radius: sheet.ui.d(9)
                    label: screen.text
                    line: whose.one ? "Only this screen's. Press to see what can be copied across screens." : sheet.mine ? "What you set here holds on every screen." : "The same on every screen."
                    onPressed: {
                        const place = (sheet.level.at || [])[0] || "", here = sheet.c.shown.label || "This screen"
                        const info = R.copyInfo(place, here, ""), others = sheet.c.screens.filter(s => s.id !== sheet.c.display)
                        sheet.host.menu({ from: whose, name: here, line: info.about, items: [
                            { name: "Put this on every screen", icon: "select_all", line: info.put, act: () => sheet.host.run("alike") }, null
                        ].concat(others.map(s => ({ name: "Take the " + s.label + "'s", icon: "input", line: R.copyInfo(place, here, s.label).take, act: () => sheet.host.run("theirs", s.name) }))) })
                    }
                    Rectangle { anchors.fill: parent; radius: whose.radius; color: whose.one && whose.lit ? sheet.ui.g3 : sheet.ui.g2; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                    Label { id: screen; x: sheet.ui.d(10); anchors.verticalCenter: parent.verticalCenter; ui: sheet.ui; size: 15; weight: Font.DemiBold; dim: !(whose.one && whose.lit); elide: Text.ElideMiddle; text: whose.one ? sheet.c.shown.label || "This screen" : "Every screen" }
                    Sym { visible: whose.one; anchors { right: parent.right; rightMargin: sheet.ui.d(7); verticalCenter: parent.verticalCenter } ui: sheet.ui; size: 17; text: "expand_more"; color: sheet.ui.dim }
                }
                Repeater {
                    model: sheet.level.tools || []
                    PushChip { required property var modelData; ui: sheet.ui; high: 34; symbol: 19; quiet: modelData.quiet === true; text: modelData.name; icon: modelData.icon || ""; line: modelData.line || ""; onPressed: sheet.host.run(modelData.run, modelData.with) }
                }
            }
        }
        Flickable {
            id: flick
            anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; bottomMargin: sheet.ui.d(6) }
            contentWidth: width
            contentHeight: list.height + sheet.ui.d(36)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            Behavior on contentY { enabled: !flick.moving && !flick.dragging; NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
            RowList {
                id: list
                x: sheet.ui.d(26); y: sheet.ui.d(4)
                width: flick.width - 2 * x
                ui: sheet.ui; c: sheet.c; host: sheet.host
                groups: sheet.level.groups
            }
        }
        // (there's more under it)
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
            height: sheet.ui.d(40)
            radius: sheet.ui.d(30)
            topLeftRadius: 0; topRightRadius: 0
            visible: opacity > 0
            opacity: flick.contentHeight - flick.contentY - flick.height > 4 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
            gradient: Gradient { GradientStop { position: 0; color: C.alpha(sheet.ui.pal.surfaceLowest, 0) } GradientStop { position: 1; color: sheet.ui.pal.surfaceLowest } }
        }
    }
    // ---- while it's under another: its name, down its edge ----
    Press {
        ui: sheet.ui
        visible: !sheet.front
        focusStop: false
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: sheet.ui.d(48)
        label: sheet.level.name
        line: "Back to " + sheet.level.name + "."
        onPressed: sheet.host.go(sheet.level.at)
        Label {
            ui: sheet.ui; size: 15; weight: Font.DemiBold; dim: !parent.lit
            text: sheet.level.name
            rotation: -90
            transformOrigin: Item.TopLeft
            x: sheet.ui.d(12); y: sheet.ui.d(26) + implicitWidth
        }
    }
}
