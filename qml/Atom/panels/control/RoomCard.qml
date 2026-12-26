import QtQuick
import QtQuick.Layouts
import Atom
import "../parts"

// The room's lights, while its drivers answer (Atom RoomLight): how bright each is, and on or off; the rest is on the Room panel.
Card {
    id: card
    property Item focusItem: null
    readonly property var room: RoomLight
    readonly property int stopCol: -1
    readonly property string extras: JSON.stringify(room.extraLights.map(l => l.id))
    title: room.roomTitle
    action: "Colours & more"
    actionIcon: "palette"

    component Light: Level {
        id: lvl
        property string who: ""                 // (what a test's log calls it)
        property var set: v => {}               // 0 to 100
        property var flip: () => {}
        Layout.fillWidth: true
        pal: card.pal; ui: card.ui
        focused: card.focusItem === lvl
        onMoved: v => Shell.act("control", who + " " + Math.round(v * 100), () => set(v * 100))
        onIconClicked: Shell.act("control", who, flip)
    }
    Light {
        who: "lamp"
        visible: card.room.lampReachable
        icon: card.room.lampOn ? card.room.lampIcon : card.room.lampOffIcon
        label: card.room.lampLabel
        sub: card.room.lampOn ? "" : "off"
        value: card.room.lampBright / 100
        dim: !card.room.lampOn
        set: v => card.room.setLampBright(v)
        flip: () => card.room.setLamp(!card.room.lampOn)
    }
    Light {
        who: "room screen"
        visible: card.room.screenEnabled
        icon: card.room.screenTrouble ? "bluetooth_disabled" : card.room.displayIcon
        label: card.room.displayLabel
        sub: card.room.screenTrouble ? "can't reach it" : card.room.screenOn ? card.room.screenShowing : "off"
        value: card.room.screenBright / 100
        dim: !card.room.screenOn || card.room.screenTrouble
        set: v => card.room.setScreenBright(v)
        flip: () => card.room.setScreen(!card.room.screenOn)
    }
    Light {
        who: "strip"
        visible: card.room.stripEnabled
        icon: card.room.stripTrouble ? "bluetooth_disabled" : card.room.stripIcon
        label: card.room.stripLabel
        sub: card.room.stripTrouble ? "can't reach it" : card.room.stripOn ? "" : "off"
        value: card.room.stripBright / 100
        dim: !card.room.stripOn || card.room.stripTrouble
        set: v => card.room.setStripBright(v)
        flip: () => card.room.setStrip(!card.room.stripOn)
    }
    Repeater {      // the hub's extra lights (by id: the rows change only when the set does)
        model: card.room.present ? JSON.parse(card.extras) : []
        Light {
            id: xl
            required property string modelData
            readonly property var l: card.room.extraLights.find(x => x.id === modelData) || ({ label: "", icon: "", offIcon: "", on: false, wantOn: false, bright: 0, unplugged: false, trouble: false, summary: "" })
            who: "light " + modelData
            icon: l.unplugged ? "usb_off" : l.on ? l.icon : l.offIcon
            label: l.label
            sub: l.unplugged || l.trouble ? l.summary.toLowerCase() : l.on ? "" : "off"
            value: l.bright / 100
            dim: !l.on
            set: v => card.room.setLightBright(modelData, v)
            flip: () => { if (!l.unplugged) card.room.setLight(modelData, { on: !l.wantOn }) }
        }
    }
}
