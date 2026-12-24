import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import Atom
import Atom.Native
import Rice

// An app's tray menu (right click on its icon in the status island), drawn on the shell's sheet in the
// rice's own look instead of a stock menu: the app's name, then its entries (checks, separators,
// submenus that open in place with a way back). A click runs the entry and closes it.
// args: { key } (the icon's Tray key, so a shifted row still finds it)
// A menu (and a submenu) starts empty: Atom.Native asks the app from the event loop, never from these handlers
// (tray.cpp), and its entries arrive a moment later. The app may quit meanwhile: the panel then closes.
FocusScope {
    id: tm
    property RicePalette ricePalette: null
    property string screenName: ""
    property real ui: 1
    property string kind: ""
    property var args: ({})
    readonly property RicePalette pal: ricePalette
    function u(n) { return Math.round(n * ui) }

    readonly property int row: {
        for (let r = 0; r < Tray.count; r++) if (Tray.data(Tray.index(r, 0), Qt.UserRole + 1) === args.key) return r
        return -1
    }
    readonly property string title: row >= 0 ? Tray.data(Tray.index(row, 0), Qt.UserRole + 3) : ""
    property var stack: []                      // the menus opened so far (root first)
    readonly property var menu: stack.length ? stack[stack.length - 1] : null    // (null once its object is gone)
    property bool hadApp: false
    function load() {
        if (tm.row < 0) { if (tm.hadApp) Shell.close("traymenu"); return }     // the app quit
        tm.hadApp = true
        if (tm.stack.length) return
        const m = Tray.menu(tm.row)
        if (m) tm.stack = [m]
    }
    Component.onCompleted: tm.load()
    onRowChanged: tm.load()                     // (an icon still on its way in, or gone)
    function openSub(i) {
        const m = tm.menu
        const sub = m ? m.submenu(i) : null
        if (sub) tm.stack = tm.stack.concat([sub])
    }
    function run(i) {
        const m = tm.menu
        if (m) m.trigger(i)
        Shell.close("traymenu")
    }
    function enter() { forceActiveFocus() }
    Keys.onEscapePressed: event => { if (stack.length > 1) { stack = stack.slice(0, -1); event.accepted = true } else event.accepted = false }

    implicitWidth: u(280)
    implicitHeight: col.implicitHeight

    ColumnLayout {
        id: col
        width: tm.width
        spacing: tm.u(2)
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: tm.u(6)
            spacing: tm.u(8)
            Rectangle {
                visible: tm.stack.length > 1
                implicitWidth: tm.u(28); implicitHeight: implicitWidth; radius: implicitWidth / 2
                Accessible.role: Accessible.Button
                Accessible.name: "Back"
                Accessible.onPressAction: tm.stack = tm.stack.slice(0, -1)
                color: C.alpha(tm.pal.fg, backM.containsMouse ? 0.13 : 0.06)
                Text { anchors.centerIn: parent; text: "arrow_back"; color: tm.pal.fg; font.family: Tokens.font.icons; font.pixelSize: tm.u(16) }
                MouseArea { id: backM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tm.stack = tm.stack.slice(0, -1) }
            }
            Text {
                Layout.fillWidth: true
                text: tm.title
                elide: Text.ElideRight
                color: tm.pal.fg
                font.family: Tokens.font.display
                font.weight: Font.DemiBold
                font.pixelSize: tm.u(15)
            }
        }
        Text {      // waiting for the app; then nothing in it
            visible: !tm.menu || tm.menu.count === 0
            text: !tm.menu ? "No menu" : tm.menu.ready ? "Empty" : "…"
            color: tm.pal.muted
            font.family: Tokens.font.ui
            font.pixelSize: tm.u(12)
        }
        Repeater {
            model: tm.menu
            delegate: Item {
                id: entry
                required property int index
                required property var model             // (not one property per role: `enabled` is every Item's own)
                readonly property string text: model.text || ""
                readonly property string iconName: model.iconName || ""
                readonly property string iconSource: model.iconSource || ""
                readonly property bool on: model.enabled !== false
                readonly property bool checkable: !!model.checkable
                readonly property bool checked: !!model.checked
                readonly property bool separator: !!model.separator
                readonly property bool hasSubmenu: !!model.hasSubmenu
                Layout.fillWidth: true
                implicitHeight: separator ? tm.u(11) : tm.u(36)
                function press() { if (separator || !on) return; if (hasSubmenu) tm.openSub(index); else tm.run(index) }
                Accessible.role: separator ? Accessible.Separator : checkable ? Accessible.CheckBox : Accessible.MenuItem
                Accessible.name: text + (hasSubmenu ? ", more" : "")
                Accessible.checked: checked
                Accessible.onPressAction: press()
                Rectangle {
                    visible: entry.separator
                    anchors.centerIn: parent
                    width: parent.width - tm.u(16); height: 1
                    color: C.alpha(tm.pal.edge, Tokens.alpha.outline)
                }
                Rectangle {
                    visible: !entry.separator
                    anchors.fill: parent
                    radius: tm.u(10)
                    color: em.containsMouse && entry.on ? C.alpha(tm.pal.primary, em.pressed ? 0.26 : 0.16) : "transparent"
                    Behavior on color { ColorAnimation { duration: Tokens.fast } }
                }
                RowLayout {
                    visible: !entry.separator
                    anchors { fill: parent; leftMargin: tm.u(10); rightMargin: tm.u(8) }
                    spacing: tm.u(10)
                    opacity: entry.on ? 1 : 0.45
                    Item {
                        implicitWidth: tm.u(18); implicitHeight: implicitWidth
                        Text {
                            anchors.centerIn: parent
                            visible: entry.checkable
                            text: entry.checked ? "check" : ""
                            color: tm.pal.primary
                            font.family: Tokens.font.icons
                            font.pixelSize: tm.u(18)
                        }
                        Kirigami.Icon {
                            anchors.fill: parent
                            visible: !entry.checkable && entry.iconName !== ""
                            source: entry.iconName
                        }
                        Image {     // a picture the app sent (data: URL): Kirigami.Icon can't load those
                            anchors.fill: parent
                            visible: !entry.checkable && entry.iconName === "" && entry.iconSource !== ""
                            source: visible ? entry.iconSource : ""
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: entry.text
                        elide: Text.ElideRight
                        color: tm.pal.fg
                        font.family: Tokens.font.ui
                        font.pixelSize: tm.u(13)
                    }
                    Text {
                        visible: entry.hasSubmenu
                        text: "chevron_right"
                        color: tm.pal.fgDim
                        font.family: Tokens.font.icons
                        font.pixelSize: tm.u(18)
                    }
                }
                MouseArea {
                    id: em
                    objectName: "trayEntry" + entry.index         // (tests/qml/traymenu.qml clicks it)
                    anchors.fill: parent
                    enabled: !entry.separator && entry.on
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: entry.press()
                }
            }
        }
    }
}
