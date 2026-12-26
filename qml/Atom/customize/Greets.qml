pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Atom
import Rice

// What you see from the start of the computer to the desktop, as it's set, as large as the screen: "boot" starting up, "login" signing in,
// "splash" while the desktop loads, "lock" locked. The pictures of it, that is: nothing here asks for a password.
Rectangle {
    id: view
    required property Here c
    required property RicePalette pal
    required property string which
    readonly property real u: height / 1252
    function d(n) { return n * view.u }
    property date now: new Date()
    Timer { interval: 20000; repeat: true; running: true; onTriggered: view.now = new Date() }
    readonly property string splash: view.c.get("login.splash")
    readonly property string face: view.c.get("lock.face")
    // whose it is: Atom's, or what the system has
    readonly property bool ours: view.which === "boot" ? view.c.greets.start : view.which === "login" ? view.c.greets.login : view.which === "splash" ? view.splash === "atom" : true
    color: view.ours ? "#000000" : view.splash === "none" && view.which === "splash" ? "#000000" : "#0b0d10"
    clip: true
    Account { id: me }

    component Said: Text { color: "#ffffff"; font { family: Tokens.font.display; pixelSize: view.d(30); weight: Font.DemiBold } }
    component Words: Text { color: Qt.rgba(1, 1, 1, 0.62); font { family: Tokens.font.ui; pixelSize: view.d(24) } }
    component Wide: Image { anchors.fill: parent; fillMode: Image.PreserveAspectCrop; asynchronous: true }
    // where a password goes, without being one
    component Password: Rectangle {
        property bool arrow: true
        width: view.d(320); height: view.d(56); radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.5)
        Text { x: view.d(20); anchors.verticalCenter: parent.verticalCenter; text: "Password"; color: Qt.rgba(1, 1, 1, 0.75); font { family: Tokens.font.ui; pixelSize: view.d(18) } }
        Text { visible: parent.arrow; anchors { right: parent.right; rightMargin: view.d(18); verticalCenter: parent.verticalCenter } text: "arrow_forward"; color: Qt.rgba(1, 1, 1, 0.75); font { family: Tokens.font.icons; pixelSize: view.d(24) } }
    }
    component You: Rectangle {
        id: you
        width: view.d(170); height: width; radius: width / 2
        color: Qt.rgba(1, 1, 1, 0.16)
        Text { visible: picture.status !== Image.Ready; anchors.centerIn: parent; text: "person"; color: "#ffffff"; font { family: Tokens.font.icons; pixelSize: you.width * 0.54 } }
        Item {
            anchors.fill: parent
            visible: picture.status === Image.Ready
            layer.enabled: visible
            layer.effect: MultiEffect { maskEnabled: true; maskSource: round; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
            Image { id: picture; anchors.fill: parent; source: me.face; fillMode: Image.PreserveAspectCrop; sourceSize.width: 512; asynchronous: true }
        }
        Rectangle { id: round; anchors.fill: parent; radius: width / 2; visible: false; layer.enabled: true }
    }
    // the mark, and the comet that goes round while it waits (the boot screen's own layout: Tokens.bootLayout)
    component Mark: Item {
        id: mark
        readonly property var lay: Tokens.bootLayout
        readonly property real unit: view.height / 1080
        anchors.fill: parent
        Emblem { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height / 2 + mark.lay.mark_y * mark.unit - height / 2; scale: mark.lay.mark_scale * mark.unit; c1: "#ffffff"; c2: "#ffffff"; c3: "#ffffff"; c4: "#ffffff"; glow: "#ffffff" }
        Image {
            width: mark.lay.ring * mark.unit; height: width
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height / 2 + mark.lay.ring_y * mark.unit - height / 2
            source: "../../../lnf/com.viviatech.rice/contents/splash/images/comet.png"
            RotationAnimator on rotation { from: 0; to: 360; duration: 1600; loops: Animation.Infinite; running: view.visible && Tokens.speed > 0 }
        }
    }
    component Gear: Text {
        text: "settings"
        color: Qt.rgba(1, 1, 1, 0.7)
        font { family: Tokens.font.icons; pixelSize: view.d(130) }
        RotationAnimator on rotation { from: 0; to: 360; duration: 4000; loops: Animation.Infinite; running: view.visible && Tokens.speed > 0 }
    }

    // ---- starting up ----
    Item {
        visible: view.which === "boot"
        anchors.fill: parent
        Wide { visible: view.ours; source: "../../../lnf/com.viviatech.rice/contents/splash/images/backdrop.png"; fillMode: Image.Stretch }
        Mark { visible: view.ours }
        Column {
            visible: !view.ours
            anchors.centerIn: parent
            spacing: view.d(30)
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "computer"; color: Qt.rgba(1, 1, 1, 0.7); font { family: Tokens.font.icons; pixelSize: view.d(130) } }
            Words { anchors.horizontalCenter: parent.horizontalCenter; text: "The computer maker's own" }
        }
    }
    // ---- signing in ----
    Item {
        visible: view.which === "login"
        anchors.fill: parent
        Wide { visible: view.ours; source: view.which === "login" && view.pal.wallpaper ? "file://" + view.pal.wallpaper : "" }
        Rectangle { visible: view.ours; anchors.fill: parent; color: "#000000"; opacity: 0.4 }
        Column {
            anchors.centerIn: parent
            spacing: view.d(30)
            You { anchors.horizontalCenter: parent.horizontalCenter }
            Said { anchors.horizontalCenter: parent.horizontalCenter; text: me.displayName || "Welcome"; font.pixelSize: view.d(52) }
            Password { anchors.horizontalCenter: parent.horizontalCenter; arrow: view.ours }
            Words { visible: !view.ours; anchors.horizontalCenter: parent.horizontalCenter; text: "KDE's own" }
        }
    }
    // ---- while it loads ----
    Item {
        visible: view.which === "splash"
        anchors.fill: parent
        Wide { visible: view.ours; source: view.pal.values._glassFull ? "file://" + view.pal.values._glassFull : ""; fillMode: Image.Stretch }
        Rectangle { visible: view.ours; anchors.fill: parent; color: Tokens.boot.base; opacity: 0.55 }
        Mark { visible: view.ours }
        Said { visible: view.ours; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height / 2 + Tokens.bootLayout.label_y * parent.height / 1080; text: "Welcome back, " + me.displayName; opacity: 0.9; font.pixelSize: Tokens.size.heading * parent.height / 1080 }
        Gear { visible: view.splash === "kde"; anchors.centerIn: parent }
        Words { visible: view.splash === "none"; anchors.centerIn: parent; text: "Black for a moment, then the desktop" }
    }
    // ---- locked ----
    Item {
        visible: view.which === "lock"
        anchors.fill: parent
        Wide { source: view.pal.values._wallFit || view.pal.wallpaper ? "file://" + (view.pal.values._wallFit || view.pal.wallpaper) : "" }
        FaceView { anchors.fill: parent; c: view.c; face: view.c.thing("face", view.face); lock: true; small: false; now: view.now }
        Column {
            visible: view.face === "plasma"
            anchors.horizontalCenter: parent.horizontalCenter
            y: view.d(190)
            Said { anchors.horizontalCenter: parent.horizontalCenter; text: Region.time(view.now); font { pixelSize: view.d(150); weight: Font.Normal } }
            Said { anchors.horizontalCenter: parent.horizontalCenter; text: Region.date(view.now, "dddd, d MMMM"); font { pixelSize: view.d(36); weight: Font.Normal } }
        }
        Row {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: view.d(120) }
            spacing: view.d(16)
            Rectangle {
                width: view.d(60); height: width; radius: width / 2
                color: Qt.rgba(0, 0, 0, 0.5)
                Text { anchors.centerIn: parent; text: "person"; color: "#ffffff"; font { family: Tokens.font.icons; pixelSize: view.d(30) } }
            }
            Password { anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
