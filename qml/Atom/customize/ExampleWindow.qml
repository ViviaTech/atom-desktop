pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice

// A window to look at while windows, fonts or motion are chosen: its frame as it's set, with pictures in it or a page of text. What it's made of
// lies under it (Stage: Worn). A choice of motion plays on it.
Item {
    id: win
    required property Here c
    required property RicePalette pal
    property bool words: false                  // a page of text, for the fonts
    property real u: 1                          // the page it was drawn for was 1252 high
    readonly property bool measured: win.c.get("windows.frame") === (win.c.option("windows.frame") || {}).default
    readonly property string bar: win.words ? "none" : win.measured ? win.c.get("windows.bar") : "normal"
    readonly property real corner: (Number(win.c.get("windows.corners")) || 0) * win.u
    readonly property real shade: win.measured ? win.c.get("windows.shadow") / 100 : 0.9
    readonly property string border: win.c.get("windows.border")
    readonly property bool left_: win.c.get("windows.side") === "left"
    readonly property var buttons: win.c.get("windows.buttons") === "close" ? ["close"] : ["remove", "crop_square", "close"]
    readonly property string text: win.c.get("fonts.ui") || ""
    function d(n) { return Math.round(n * win.u) }
    width: d(900); height: d(500)

    // ---- its title and its buttons ----
    Item {
        id: head
        visible: win.bar !== "none"
        width: parent.width; height: win.d(win.bar === "slim" ? 40 : win.bar === "none" ? 0 : 58)
        Text {
            x: win.left_ ? buttons.width + win.d(40) : win.d(20)
            anchors.verticalCenter: parent.verticalCenter
            text: "Pictures"
            color: win.pal.fg
            font { family: win.text; pixelSize: win.d(17); weight: Font.DemiBold }
        }
        Row {
            id: buttons
            x: win.left_ ? win.d(20) : parent.width - width - win.d(20)
            anchors.verticalCenter: parent.verticalCenter
            spacing: win.d(14)
            layoutDirection: win.left_ ? Qt.RightToLeft : Qt.LeftToRight
            Repeater {
                model: win.buttons
                Text { required property string modelData; text: modelData; color: win.pal.fg; font { family: Tokens.font.icons; pixelSize: win.d(20) } }
            }
        }
    }
    Grid {
        visible: !win.words
        x: win.d(30); y: head.height + win.d(30)
        columns: 5
        spacing: win.d(20)
        Repeater {
            model: ["Valley", "Night", "Torii", "Lab", "Cat"]
            Column {
                id: tile
                required property string modelData
                spacing: win.d(10)
                Rectangle {
                    width: (win.width - 2 * win.d(30) - 4 * win.d(20)) / 5; height: win.d(86)
                    radius: win.d(12)
                    gradient: Gradient { GradientStop { position: 0; color: win.pal.primary } GradientStop { position: 1; color: C.mix(win.pal.primary, win.pal.surfaceLowest, 0.4) } }
                }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: tile.modelData; color: win.pal.fg; font { family: win.text; pixelSize: win.d(15) } }
            }
        }
    }

    // ---- or what's written ----
    Column {
        id: page
        readonly property real size: (Number(win.c.get("fonts.size")) || 10) * 2.1
        visible: win.words
        x: win.d(60); y: win.d(48)
        width: win.width - 2 * x
        spacing: win.d(26)
        Text { width: parent.width; text: "The quick brown fox"; color: win.pal.fg; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 10; font { family: win.c.get("fonts.wide") || ""; pixelSize: win.d(page.size * 2); weight: Font.Bold } }
        Text {
            width: parent.width
            text: "jumps over the lazy dog, 0123456789. Menus, windows and panels are written like this."
            wrapMode: Text.WordWrap
            lineHeight: 1.25
            color: win.pal.fg
            font { family: win.text; pixelSize: win.d(page.size) }
        }
        Rectangle {
            width: parent.width; height: code.height + win.d(44)
            radius: win.d(18)
            color: C.alpha(win.pal.fg, 0.1)
            Text {
                id: code
                x: win.d(26); y: win.d(22)
                width: parent.width - 2 * x
                text: "const cat = await pointer.load(\"orange\");\nif (cat.idle > 1200) cat.loaf(); // 0O 1lI"
                lineHeight: 1.25
                color: win.pal.fg
                font { family: win.c.get("fonts.mono") || "monospace"; pixelSize: win.d(page.size * 0.92) }
            }
        }
    }
    Rectangle {                                 // the line round the one in use
        visible: win.border !== "none"
        anchors.fill: parent
        radius: win.corner
        color: "transparent"
        border { width: Math.max(1.5, 1.5 * win.u); color: win.border === "accent" ? win.pal.primary : C.alpha(win.pal.fg, 0.24) }
    }

    // ---- what moves, on it: how it opens, where it goes, what it does under the hand ----
    property real grown: 1
    property real seen: 1
    property real gone: 0                       // on its way down, 0..1
    property real pulled: 0
    property real bent: 0
    readonly property string into: win.c.get("motion.minimize")
    readonly property real pace: Number(win.c.get("motion.speed"))
    function ms(n) { return Math.round(n / Math.max(0.1, win.pace)) }
    function play(path) {
        for (const a of [opens, away, drags]) a.stop()
        win.grown = win.seen = 1; win.gone = win.pulled = win.bent = 0
        if (!(win.pace > 0)) return
        if (path === "motion.minimize") away.restart()
        else if (path === "motion.move") { if (win.c.get(path) !== "none") drags.restart() }
        else if (path !== "motion.desks") {
            const how = win.c.get("motion.open")
            win.grown = how === "grow" ? 0.8 : 1; win.gone = how === "rise" ? 0.1 : 0; win.seen = 0
            opens.restart()
        }
    }
    readonly property string says: ["motion.open", "motion.minimize", "motion.move", "motion.speed"].map(p => win.c.get(p)).join(" ")
    property var was: null
    onSaysChanged: {
        const now = win.says.split(" "), had = win.was
        win.was = now
        if (!had) return
        const i = now.findIndex((v, n) => v !== had[n])
        if (i >= 0) win.play(["motion.open", "motion.minimize", "motion.move", "motion.speed"][i])
    }
    Component.onCompleted: win.was = win.says.split(" ")
    ParallelAnimation {
        id: opens
        NumberAnimation { target: win; property: "grown"; to: 1; duration: win.ms(420); easing.type: Easing.OutExpo }
        NumberAnimation { target: win; property: "gone"; to: 0; duration: win.ms(420); easing.type: Easing.OutExpo }
        NumberAnimation { target: win; property: "seen"; to: 1; duration: win.ms(300); easing.type: Easing.OutCubic }
    }
    SequentialAnimation {
        id: away
        ParallelAnimation {
            NumberAnimation { target: win; property: "gone"; to: win.into === "fade" ? 0 : 1; duration: win.ms(420); easing.type: Easing.InOutCubic }
            NumberAnimation { target: win; property: "grown"; to: win.into === "fade" ? 1 : win.into === "island" ? 0.06 : 0.3; duration: win.ms(420); easing.type: Easing.InOutCubic }
            NumberAnimation { target: win; property: "seen"; to: 0; duration: win.ms(420); easing.type: Easing.InQuart }
        }
        PauseAnimation { duration: 420 }
        ParallelAnimation {
            NumberAnimation { target: win; property: "gone"; to: 0; duration: win.ms(420); easing.type: Easing.OutCubic }
            NumberAnimation { target: win; property: "grown"; to: 1; duration: win.ms(420); easing.type: Easing.OutCubic }
            NumberAnimation { target: win; property: "seen"; to: 1; duration: win.ms(260); easing.type: Easing.OutCubic }
        }
    }
    SequentialAnimation {
        id: drags
        readonly property bool see: win.c.get("motion.move") === "see"
        ParallelAnimation {
            NumberAnimation { target: win; property: "pulled"; to: 1; duration: 460; easing.type: Easing.InOutCubic }
            NumberAnimation { target: win; property: "seen"; to: drags.see ? 0.6 : 1; duration: 200 }
            NumberAnimation { target: win; property: "bent"; to: drags.see ? 0 : 1; duration: 460; easing.type: Easing.InOutSine }
        }
        ParallelAnimation {
            NumberAnimation { target: win; property: "pulled"; to: 0; duration: 520; easing.type: Easing.InOutCubic }
            NumberAnimation { target: win; property: "bent"; to: 0; duration: 900; easing.type: Easing.OutElastic; easing.amplitude: 1.1; easing.period: 0.32 }
        }
        NumberAnimation { target: win; property: "seen"; to: 1; duration: 200 }
    }
}
