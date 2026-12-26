import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import Atom
import Rice

// A widget of the taskbar with a panel of its own: a Plasma widget that takes its colours and sizes from Rice and draws its
// panel on Atom's sheet.
PlasmoidItem {
    id: root
    readonly property string screenName: root.Window.window ? Screen.name : ""
    RicePalette { id: pal; output: Screen.name }                // the screen's colours, as they change
    BarContext { id: ctx; widget: root }                        // the taskbar it's on: ctx.upright, the room at an island's ends
    readonly property real ui: pal.uiScale * ctx.grow           // everything on a taskbar is drawn this many times its size

    readonly property int goal: Prefs.moduleOpt("you.cups", "goal")
    property date now: new Date()
    readonly property string today: Qt.formatDate(now, "yyyy-MM-dd")
    readonly property int cups: Plasmoid.configuration.day === today ? Plasmoid.configuration.cups : 0
    function drink(n) {
        Plasmoid.configuration.cups = Math.max(0, cups + n)
        Plasmoid.configuration.day = today
    }
    Timer { interval: 60000; repeat: true; running: Shell.barShown(root.screenName); triggeredOnStart: true; onTriggered: root.now = new Date() }

    // off the taskbar while its add-on is off
    Plasmoid.status: Prefs.moduleEnabled("you.cups") ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.HiddenStatus
    toolTipMainText: "Cups"
    toolTipSubText: cups + " of " + goal + " today"
    preferredRepresentation: compactRepresentation

    // (a click on the Island below opens it; it grows out of there)
    PortalHost { widget: root; kind: "you.cups"; screenName: root.screenName; popup: root.popup; ownIsland: true }

    readonly property real along: (ctx.padStart + (ctx.upright ? 18 : 14) + ctx.padEnd) * ui
    readonly property var riceFit: [along]                      // what it takes of the taskbar, for when there's little room
    compactRepresentation: Island {
        kind: "you.cups"
        Layout.minimumWidth: ctx.upright ? 0 : Math.ceil(root.along)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: ctx.upright ? Math.ceil(root.along) : 0
        Layout.preferredHeight: Layout.minimumHeight
        Layout.fillWidth: ctx.upright
        Layout.fillHeight: !ctx.upright
        Cup {
            anchors.centerIn: parent
            width: 14 * root.ui
            height: 18 * root.ui
            full: root.cups / root.goal
            ink: pal.fg
            water: pal.primary
        }
    }

    fullRepresentation: Item {}         // (never shown, but Plasma draws nothing of a taskbar widget without one)

    property Component popup: Component {
        Item {
            implicitWidth: 300
            implicitHeight: content.implicitHeight + 2 * Tokens.space.lg
            ColumnLayout {
                id: content
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.lg }
                spacing: Tokens.space.lg
                PopupHeader { Layout.fillWidth: true; palette: pal; title: "Cups"; subtitle: root.toolTipSubText }
                Flow {
                    Layout.fillWidth: true
                    spacing: Tokens.space.md
                    Repeater {
                        model: Math.max(root.goal, root.cups)
                        Cup { required property int index; width: 21; height: 27; full: index < root.cups ? 1 : 0; ink: pal.fg; water: pal.primary }
                    }
                }
                RowLayout {
                    spacing: Tokens.space.sm
                    Pill { palette: pal; icon: "add"; text: "One more"; onClicked: root.drink(1) }
                    Pill { palette: pal; icon: "undo"; visible: root.cups > 0; tooltip: "One less"; onClicked: root.drink(-1) }
                }
            }
        }
    }
}
