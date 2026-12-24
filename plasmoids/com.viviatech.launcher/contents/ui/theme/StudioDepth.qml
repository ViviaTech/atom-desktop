import QtQuick
import Atom
import Rice

// A depth effect's switch on the Theme page (the desk clock's, the lock screen's) with, beside it, what turning it on
// costs and then what the one job behind both is doing: the download as it goes, the pictures it looks at, or in words what
// stopped it, with a button to try again (without a connection it goes on by itself once there is one).
Row {
    id: dp
    required property Item studio
    property bool on: false
    property string fkey: ""
    property string desc: ""
    property string saysOn: "On"        // the line while there's nothing going on
    signal toggled()
    readonly property var lk: studio.look
    readonly property var costs: studio.model.depthInfo
    readonly property var job: on ? studio.model.depthStatus : null
    readonly property bool here: !!(costs && costs.installed)
    readonly property string cost: here ? "costs nothing, its model is already here" : "downloads " + (costs ? costs.modelMB + costs.runtimeMB + " MB" : "about 130 MB") + " once"
    readonly property bool failed: !!job && job.state === "error"
    readonly property bool busy: !!(job && (job.state === "setup" || job.state === "working"))
    readonly property string line: {
        const j = job
        if (!on) return here ? "Off · its model is already here" : "Off · turning it on " + cost
        if (j && j.state === "setup" && j.step === "model")
            return "Downloading the depth model · " + Math.round((j.done || 0) / 1e6) + " of " + Math.round((j.total || 0) / 1e6) + " MB"
        if (j && j.state === "setup") return "Installing its runtime (" + (costs ? costs.runtimeMB : 51) + " MB) · this takes a minute"
        if (j && j.state === "working") return "Finding what stands in front, on each screen's wallpaper"
        if (failed) return j.why && j.message ? j.message : "It couldn't be installed."
        return saysOn
    }
    spacing: studio.d(20)
    StudioToggle {
        id: toggle
        studio: dp.studio
        fkey: dp.fkey
        text: "Behind the scenery"
        chosen: dp.on
        desc: dp.desc
        onActivated: dp.toggled()
    }
    Column {
        anchors.verticalCenter: toggle.verticalCenter
        spacing: dp.studio.d(8)
        Text {
            text: dp.line
            width: Math.min(implicitWidth, dp.studio.mainWidth - toggle.width - dp.studio.d(20) - (again.visible ? again.width + dp.studio.d(20) : 0))
            wrapMode: Text.WordWrap; lineHeight: 1.15
            color: dp.failed ? dp.lk.fg : dp.lk.fgDim
            font.family: Tokens.font.ui; font.pixelSize: dp.studio.d(14.5)
        }
        Rectangle {         // how far it is: a thin line that fills
            visible: dp.busy
            width: dp.studio.d(260); height: dp.studio.d(4); radius: height / 2
            color: C.alpha(dp.lk.fg, 0.16)
            Rectangle {
                width: parent.width * Math.max(0.04, Math.min(1, Number(dp.job ? dp.job.progress : 0) || 0))
                height: parent.height; radius: parent.radius
                color: dp.lk.primary
                Behavior on width { NumberAnimation { duration: Tokens.ms(400); easing.type: Easing.OutCubic } }
            }
        }
    }
    StudioChip {
        id: again
        visible: dp.failed
        studio: dp.studio
        fkey: dp.fkey + ":again"
        icon: "refresh"
        text: "Try again"
        desc: "<b>Try again</b> It " + dp.cost + "."
        act: "Try again"
        onActivated: { dp.studio.focusKey(dp.fkey, "key"); dp.studio.model.retryDepth() }      // (it goes: the lens is on the switch then)
    }
}
