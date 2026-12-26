import QtQuick
import Atom
import Atom.Native
import Rice

// Clawd on the desktop (the `claude` module's figure): he stands on whatever he's put on, by himself on the clock's minutes, watches
// Claude's usage, activity and check-ins and the update check's news, holds up a speech bubble, and has his widget say what it's about.
// Where the widget doesn't show such a message (it's no clock), the bubble says it.
DeskFigure {
    id: ov
    readonly property bool active: !!widget && !!desk && spot.width > 0
    readonly property bool updateModOn: Prefs.moduleEnabled("update_check")
    readonly property bool dark: widget ? widget.dark : false
    readonly property real textSize: widget ? widget.textSize : 12
    readonly property bool toRight: widget ? widget.toRight : true
    readonly property color accent: widget ? widget.accent : "#7aa2f7"
    touch: [clawd, bubble]

    ClaudeUsage { id: limits; active: ov.active }
    ClaudeActivity { id: claude; active: ov.active }
    ClaudeAsk { id: checkIn; active: ov.active }
    ClaudeAsk {
        id: cachy
        active: ov.active && ov.updateModOn
        file: "cachy-update.json"
        ackCommand: 'python3 "$HOME/.config/plasma-rice/modules/update-check/bin/update-check.py" --ack'
    }
    RiceShell {
        id: sh
        onNewData: (source, data) => disconnectSource(source)
    }

    readonly property bool asking: ov.active && checkIn.asking
    readonly property string askMsg: checkIn.msg
    readonly property bool updating: ov.active && ov.updateModOn && cachy.asking
    readonly property string updateTitle: updating ? String(cachy.ask.title ?? "Important Cachy update!") : ""
    readonly property string updateMsg: updating ? cachy.msg : ""
    readonly property string updateLevel: updating ? String(cachy.ask.level ?? "important") : ""

    // (he always speaks for the updates: the update check's own message then stays away)
    function tell() {
        if (!widget) return
        widget.say("claude", Object.assign({ sees: ov.active ? ["updates"] : [], priority: asking ? 100 : 50 },
            asking ? { text: "!   " + askMsg, color: String(dark ? "#b4233c" : "#ff7d92") } : updating ? { text: updateMsg, color: String(accent), wrap: true } : {}))
    }
    onWidgetChanged: tell()
    onActiveChanged: tell()
    onAskingChanged: tell()
    onAskMsgChanged: tell()
    onUpdatingChanged: tell()
    onUpdateMsgChanged: tell()
    onAccentChanged: tell()
    Component.onDestruction: if (widget) widget.hush("claude")

    readonly property string sky: {
        const w = desk ? desk.weather : null
        const c = Number(w?.now?.code ?? -1)
        return (c >= 51 && c <= 67) || (c >= 80 && c <= 82) || c >= 95 ? "rain"
             : (c >= 71 && c <= 77) || c === 85 || c === 86 ? "snow" : ""
    }
    readonly property date nowDate: desk && desk.now ? desk.now : new Date()
    readonly property int hour: nowDate.getHours()
    readonly property string daypart: hour < 5 || hour >= 22 ? "night" : hour < 10 ? "morning" : hour < 18 ? "day" : "evening"
    readonly property bool weekend: nowDate.getDay() === 0 || nowDate.getDay() === 6
    readonly property string season: nowDate.getMonth() === 9 && nowDate.getDate() >= 24 ? "halloween"
        : nowDate.getMonth() === 11 && nowDate.getDate() <= 26 ? "xmas"
        : (nowDate.getMonth() === 11 && nowDate.getDate() === 31) || (nowDate.getMonth() === 0 && nowDate.getDate() === 1) ? "newyear" : ""

    // the bubble he holds up: an update, and a check-in where nothing else says it
    Item {
        id: bubble
        readonly property bool asks: ov.asking && !!ov.widget && !ov.widget.speaks
        readonly property bool shown: (ov.updating || asks) && clawd.visible
        readonly property string words: asks ? ov.askMsg : ov.updateTitle
        readonly property color fill: ov.dark ? Tokens.neutral.dark : Tokens.neutral.light
        width: Math.round(tag.width + icon.implicitWidth + ov.textSize * 2.1)
        height: Math.round(ov.textSize * 2.2)
        x: ov.toRight ? clawd.x - width - ov.textSize * 0.7 : clawd.x + clawd.width + ov.textSize * 0.7
        y: Math.max(ov.textSize * 0.4, clawd.y + clawd.height * 0.3 - height / 2)
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        scale: shown ? 1 : 0.7
        transformOrigin: ov.toRight ? Item.Right : Item.Left
        Behavior on opacity { NumberAnimation { duration: Tokens.base; easing.type: Tokens.enter } }
        Behavior on scale { NumberAnimation { duration: Tokens.slow; easing.type: Easing.OutBack } }

        Accessible.role: Accessible.Button
        Accessible.name: words
        Accessible.ignored: !shown
        Accessible.onPressAction: if (shown) done()
        function done() { if (asks) checkIn.done(); else cachy.done() }
        property real kick: 1
        transform: Scale { origin.x: ov.toRight ? bubble.width : 0; origin.y: bubble.height / 2; xScale: bubble.kick; yScale: bubble.kick }
        function tapped() {
            if (!shown) return
            knock.restart()
            if (ov.updateLevel === "urgent") ripple.restart()
        }
        SequentialAnimation {
            id: knock
            NumberAnimation { target: bubble; property: "kick"; to: 1.06; duration: 140; easing.type: Easing.OutCubic }
            NumberAnimation { target: bubble; property: "kick"; to: 1; duration: 360; easing.type: Easing.InOutSine }
        }
        Rectangle {
            id: ring
            anchors.centerIn: parent
            width: parent.width; height: parent.height
            radius: height / 2
            color: "transparent"
            border.width: Math.max(1, Math.round(ov.textSize * 0.12))
            border.color: ov.desk ? ov.desk.pal.red : "#ff5555"
            opacity: 0
            visible: opacity > 0
            ParallelAnimation {
                id: ripple
                NumberAnimation { target: ring; property: "scale"; from: 1; to: 1.22; duration: 760; easing.type: Easing.OutCubic }
                NumberAnimation { target: ring; property: "opacity"; from: 0.7; to: 0; duration: 760; easing.type: Easing.InQuad }
            }
        }
        Rectangle {
            width: Math.round(bubble.height * 0.42); height: width
            rotation: 45
            color: bubble.fill
            anchors.verticalCenter: parent.verticalCenter
            x: ov.toRight ? parent.width - width * 0.75 : -width * 0.25
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: bubble.fill
        }
        Row {
            anchors.centerIn: parent
            spacing: Math.round(ov.textSize * 0.35)
            Text {
                id: icon
                anchors.verticalCenter: parent.verticalCenter
                readonly property color base: !ov.desk ? "#7aa2f7"
                                            : ov.updateLevel === "urgent" ? ov.desk.pal.red
                                            : ov.updateLevel === "important" ? ov.desk.pal.orange : ov.desk.pal.primary
                text: bubble.asks ? "front_hand" : ov.updateLevel === "urgent" ? "gpp_maybe" : "upgrade"
                color: ov.dark ? C.mix(base, "#ffffff", 0.1) : C.mix(base, "#000000", 0.25)
                font.family: Tokens.font.icons
                font.pixelSize: Math.round(ov.textSize * 1.35)
            }
            Text {
                id: tag
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 300 * ov.u)
                elide: Text.ElideRight
                text: bubble.words
                color: ov.dark ? Tokens.neutral.light : Tokens.neutral.dark
                font.family: Tokens.font.ui
                font.weight: Font.Bold
                font.pixelSize: ov.textSize
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: bubble.shown
            cursorShape: Qt.PointingHandCursor
            onClicked: bubble.done()
        }
    }

    // himself (outside his widget's shadow, so his pixels stay crisp)
    Clawd {
        id: clawd
        visible: ov.active
        px: Math.max(2, Math.floor(45 * ov.u / 11))
        x: ov.spot.x + ov.spot.width / 2 - width / 2
        y: ov.spot.y - height
        continuous: false
        mood: limits.mood
        usage: limits.peak
        working: limits.working
        activity: claude.activity
        celebrate: limits.celebrate
        warm: limits.warm
        sand: limits.sand
        weather: ov.sky
        daypart: ov.daypart
        weekend: ov.weekend
        season: ov.season
        pal: ov.desk ? ov.desk.pal.values : ({})
        music: !!(ov.desk && ov.desk.player && ov.desk.player.playing === true)
        alert: ov.asking
        onAlertClicked: checkIn.done()
        noticeLevel: ov.updateLevel
        noticeSide: ov.toRight ? -1 : 1
        onNoticeTapped: bubble.tapped()
        onSummoned: sh.connectSource("kstart --application net.local.claude #claude")
        interactive: true
        animate: ov.active && ov.awake && !ov.still
    }
}
