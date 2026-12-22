import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property string cfg_panel

    Kirigami.FormLayout {
        QQC2.RadioButton {
            Kirigami.FormData.label: i18n("Click the system's icons for:")
            text: i18n("The control center")
            checked: cfg_panel !== "quick"
            onToggled: if (checked) cfg_panel = "control"
        }
        QQC2.RadioButton {
            text: i18n("Quick settings: sound, brightness and four switches")
            checked: cfg_panel === "quick"
            onToggled: if (checked) cfg_panel = "quick"
        }
    }
}
