import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Atom.Native
import Rice

// The first steps while their card is away (Welcome): how many were tried, a click brings the card back, the cross ends
// them. Above the taskbar in the corner by the launcher, over the windows but under a fullscreen one; it never takes the
// keyboard. The card grows out of it and folds back into it (`spot`).
Window {
    id: win
    required property var screenObj
    readonly property string screenName: screenObj ? screenObj.name : ""
    RicePalette { id: pal; output: win.screenName; live: win.visible }
    function u(n) { return Math.round(n * pal.uiScale) }

    readonly property int gap: u(12)
    readonly property bool shown: !!screenObj && !Welcome.open
    screen: screenObj
    x: screenObj ? screenObj.virtualX : 0           // (Qt's idea of the position: this screen's)
    y: screenObj ? screenObj.virtualY : 0
    onScreenChanged: if (screenObj && screen?.name !== screenObj.name) screen = screenObj
    width: Math.ceil(row.implicitWidth) + u(20)
    height: u(40)
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    visible: shown
    onVisibleChanged: if (visible) { plate.opacity = 0; come.restart() }

    LayerShell.Window.scope: "atom-first-steps"
    LayerShell.Window.layer: LayerShell.Window.LayerTop
    LayerShell.Window.anchors: LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft
    LayerShell.Window.margins: ({ left: win.gap, top: 0, right: 0, bottom: win.gap })
    LayerShell.Window.exclusionZone: 0              // beside the taskbar, whichever edge that's on
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: false
    LayerShell.Window.wantsToBeOnActiveScreen: false

    // where it is on the desktop, as good as we can tell (KWin places it): above an island at the screen's foot
    readonly property var spot: {
        const s = screenObj
        if (!s) return null
        const i = Shell.island("launcher", screenName) ?? Shell.statusIsland(screenName)
        const side = Object.values(Shell.sideBars).find(b => b.screen === screenName && b.edge === "left")
        const foot = i && !Shell.sideBarAt(i, screenName) && i.y > s.virtualY + s.height * 0.75 ? i.y : s.virtualY + s.height
        return { x: (side ? side.x + side.width : s.virtualX) + gap, y: foot - gap - height, width: width, height: height }
    }
    onSpotChanged: if (Shell.debug && spot) console.warn("ATOM welcome small at", Math.round(spot.x + spot.width / 2), Math.round(spot.y + spot.height / 2), "cross", Math.round(spot.x + spot.width - u(20)))

    Glass {
        id: plate
        anchors.fill: parent
        radius: height / 2
        fill: Tokens.neutral.dark
        fillAlpha: 0.92
        rimA: pal.primary
        rimB: pal.tertiary
        rimAlpha: hover.hovered ? 0.7 : 0.4
        Behavior on rimAlpha { NumberAnimation { duration: Tokens.fast } }
        sheen: 0
        lift: 0
        NumberAnimation on opacity { id: come; running: false; from: 0; to: 1; duration: Tokens.ms(320); easing.type: Easing.OutCubic }
        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: Welcome.bring(win.screenName, {}) }
        Row {
            id: row
            x: win.u(14)
            height: parent.height
            spacing: win.u(8)
            readonly property bool out: Welcome.all && Welcome.left.length > 0
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: row.out ? "logout" : Welcome.all ? "check_circle" : "flag"
                color: pal.primary
                font.family: Tokens.font.icons
                font.pixelSize: win.u(18)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: row.out ? "Log out once to finish" : Welcome.all ? "First steps, all tried" : "First steps"
                color: "white"
                font.family: Tokens.font.ui
                font.weight: Font.DemiBold
                font.pixelSize: win.u(13)
            }
            Text {
                visible: !Welcome.all
                anchors.verticalCenter: parent.verticalCenter
                text: Welcome.count + " of " + Welcome.steps.length
                color: Qt.rgba(1, 1, 1, 0.66)
                font.family: Tokens.font.ui
                font.pixelSize: win.u(13)
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: win.u(26); height: width; radius: width / 2
                color: Qt.rgba(1, 1, 1, cross.containsMouse ? 0.16 : 0)
                Text { anchors.centerIn: parent; text: "close"; color: Qt.rgba(1, 1, 1, 0.75); font.family: Tokens.font.icons; font.pixelSize: win.u(16) }
                MouseArea { id: cross; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Welcome.finish() }
                Accessible.role: Accessible.Button
                Accessible.name: "Done with the first steps"
                Accessible.onPressAction: Welcome.finish()
            }
        }
    }
    BlurBehind { window: win; shapes: plate.opacity > 0.9 ? [{ x: 0, y: 0, width: win.width, height: win.height, radius: win.height / 2 }] : [] }
}
