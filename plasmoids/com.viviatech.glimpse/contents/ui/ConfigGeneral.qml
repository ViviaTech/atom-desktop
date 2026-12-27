import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import Atom

KCM.SimpleKCM {
    property string cfg_launcherMark

    component Choice: QQC2.ComboBox {
        id: box
        property string value
        signal picked(string v)
        textRole: "text"
        valueRole: "value"
        // indexOfValue() only works once the model is in, so sync after completion and on every change
        function sync() { currentIndex = Math.max(0, indexOfValue(value)) }
        Component.onCompleted: sync()
        onValueChanged: sync()
        onModelChanged: sync()
        onActivated: picked(currentValue)
    }

    Kirigami.FormLayout {
        Choice {
            Kirigami.FormData.label: i18n("Running apps on the bar:")
            model: [{ text: i18n("Dots"), value: "dots" }, { text: i18n("Glow"), value: "glow" }, { text: i18n("Underline"), value: "underline" }]
            value: cfg_launcherMark
            onPicked: v => cfg_launcherMark = v
        }
        // (the app drawer belongs to every screen, whatever taskbar this is: its look, size and what's in it are on the Customize page)
        QQC2.Button {
            Kirigami.FormData.label: i18n("App drawer (the open windows):")
            text: i18n("Customize it…")
            icon.name: "preferences-desktop-theme-global"
            onClicked: Shell.customize(["taskbar", "strip"], "")
        }
    }
}
