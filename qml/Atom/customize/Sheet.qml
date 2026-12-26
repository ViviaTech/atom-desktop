import QtQuick
import Rice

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

    height: Math.min(sheet.room, head.height + list.height + ui.d(44))
    Behavior on height { enabled: sheet.here && sheet.open; Glide { ui: sheet.ui; of: 420 } }
    transformOrigin: Item.Left
    x: (sheet.slides ? (1 - sheet.come) * ui.d(70) : 0) - sheet.deep * ui.d(42) + (sheet.back ? sheet.off * ui.d(40) : 0)
    scale: 1 - sheet.deep * 0.035
    opacity: Math.min(1, sheet.come * 1.15) * (1 - sheet.off) * Math.max(0, Math.min(1, 3 - sheet.deep))
    visible: opacity > 0
    enabled: !sheet.gone

    Rectangle {                                 // (over another one it lets nothing of that through)
        anchors.fill: parent
        radius: sheet.ui.d(30)
        color: sheet.front ? C.alpha(sheet.ui.plate, sheet.level.at.length > 1 ? 1 : sheet.ui.plate.a) : C.mix(sheet.ui.pal.surfaceLowest, sheet.ui.pal.surfaceHigh, 0.4)
        border { width: 1; color: sheet.ui.rim }
        Behavior on color { enabled: sheet.here; ColorAnimation { duration: sheet.ui.ms(240) } }
    }
    MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: event => event.accepted = true }      // (the picture behind doesn't take what misses a row)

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
            PushChip { id: back; visible: sheet.level.at.length > 1; anchors { left: parent.left; leftMargin: sheet.ui.d(18); verticalCenter: parent.verticalCenter; verticalCenterOffset: sheet.ui.d(4) } ui: sheet.ui; quiet: true; icon: "arrow_back"; label: "Back"; line: "Back to where you came from."; onPressed: sheet.host.back() }
            Label {
                anchors { left: back.visible ? back.right : parent.left; leftMargin: sheet.ui.d(back.visible ? 6 : 26); right: tools.left; rightMargin: sheet.ui.d(10); verticalCenter: back.verticalCenter }
                ui: sheet.ui; wide: true; size: 27; weight: 620
                text: sheet.level.name
            }
            Row {
                id: tools
                anchors { right: parent.right; rightMargin: sheet.ui.d(22); verticalCenter: back.verticalCenter }
                spacing: sheet.ui.d(6)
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
