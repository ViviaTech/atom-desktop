// Atom Kirigami.FormGroup: NO boxed card cage! Open Hubot Sans 24px heading + two-column .flow grid.
// The columns hold whole questions: the choices after an entry with a title that have none of their own stay under it.
// Wide entries (fullWidth, sliders, lists, FormActions, wide layouts) span both columns cleanly.
// FormSeparators are parked in a hidden sink so they never consume a grid column.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import org.kde.kirigami.forms.private.templates as FT
import AtomSkin 1.0
import AtomParts 1.0

FT.FormGroup {
    id: root

    default property alias entries: rawHolder.data

    Layout.fillWidth: true
    implicitWidth: Math.max(400, groupCol.implicitWidth)
    implicitHeight: shown ? groupCol.implicitHeight : 0
    Layout.preferredHeight: shown ? groupCol.implicitHeight : 0
    Layout.minimumHeight: shown ? groupCol.implicitHeight : 0
    opacity: shown ? 1 : 0
    clip: !shown

    // Kept for FT.Form compatibility
    readonly property real __maxTextLabelWidth: 0
    property real __assignedWidthForLabels: 0

    readonly property bool shown: {
        for (let i = 0; i < flowGrid.children.length; i++) {
            const c = flowGrid.children[i]
            if (c && c.visible && c.implicitHeight > 0)
                return true
        }
        return false
    }

    Item {
        id: sink
        visible: false
        width: 0
        height: 0
    }

    // Raw entry staging container; entries are adopted into the two-column grid dynamically
    Item {
        id: rawHolder
        visible: true
        width: 0
        height: 0
        onChildrenChanged: Qt.callLater(root.adoptEntries)
    }

    function isWideEntry(item) {
        if (!item) return false
        if (item.fullWidth === true) return true
        const typeStr = String(item)
        if (typeStr.indexOf("FormAction") >= 0) return true
        const ci = item.contentItem
        if (ci) {
            if (ci instanceof T.Slider) return true
            if (ci instanceof T.TextArea) return true
            const isCompact = (ci instanceof T.ComboBox)
                || (ci instanceof T.CheckBox)
                || (ci instanceof T.Switch)
                || (ci instanceof T.SpinBox)
                || (ci instanceof T.TextField)
                || (ci instanceof T.RadioButton)
                || (ci instanceof T.AbstractButton)
            if (!isCompact && ci.Layout && ci.Layout.fillWidth) return true
            if (ci.implicitWidth > 500) return true
            const cn = String(ci)
            if (cn.indexOf("Slider") >= 0 || cn.indexOf("ListView") >= 0 || cn.indexOf("ScrollView") >= 0)
                return true
        }
        return false
    }

    // "radio" or "check" for an entry that is a choice (or starts with one), else ""
    function choiceKind(item, depth) {
        if (!item || depth > 2) return ""
        if (item instanceof T.RadioButton) return "radio"
        if (item instanceof T.CheckBox || item instanceof T.Switch) return "check"
        const kids = depth > 0 && item instanceof T.AbstractButton ? [] : item.children || []
        return kids.length > 0 ? choiceKind(kids[0], depth + 1) : ""
    }

    // The entry whose question is open, and its cell once a second entry joined it (questionComp)
    property Item asking: null
    property Item question: null
    property bool labelled: false           // the last cell has a title

    function adoptEntries() {
        const list = Array.from(rawHolder.children)
        for (let i = 0; i < list.length; i++) {
            const child = list[i]
            if (!child || child instanceof Repeater)
                continue
            const name = String(child)
            if (name.indexOf("FormSeparator") >= 0) {
                child.parent = sink
                asking = null
                question = null
                continue
            }
            const kind = choiceKind(child.contentItem, 0)
            const titled = String(child.title || "").length > 0
            if (!titled && kind && asking) {
                if (!question) {
                    question = questionComp.createObject(flowGrid, { first: asking })
                    question.add(asking, choiceKind(asking.contentItem, 0))
                }
                question.add(child, kind)
                continue
            }
            child.parent = flowGrid
            child.Layout.fillWidth = true
            child.Layout.alignment = Qt.AlignTop | Qt.AlignLeft
            // (one without a title doesn't stand beside one that has it: they wouldn't line up)
            const alone = !titled && labelled
            child.Layout.columnSpan = Qt.binding(() => flowGrid.columns > 1 && (alone || root.isWideEntry(child)) ? flowGrid.columns : 1)
            labelled = titled
            asking = titled ? child : null
            question = null
        }
    }

    // A question with several answers: its label, then a row for each run of radios or of switches
    Component {
        id: questionComp
        ColumnLayout {
            id: cell
            required property Item first
            property Item row: null
            property string rowKind: ""

            readonly property bool shown: {
                for (let i = 0; i < children.length; i++)
                    if (children[i].entryRow === true && children[i].implicitHeight > 0) return true
                return false
            }
            readonly property bool wide: {          // (its longest row, on one line, doesn't fit a column)
                for (let i = 0; i < children.length; i++)
                    if (children[i].entryRow === true && (children[i].wide || children[i].wanted > (root.width - flowGrid.columnSpacing) / 2)) return true
                return false
            }

            function add(entry, kind) {
                if (!row || kind !== rowKind || !kind) row = rowComp.createObject(cell)
                rowKind = kind
                const line = row
                const wide = root.isWideEntry(entry)
                if (wide) line.wide = true
                entry.inQuestion = true
                entry.parent = line
                entry.width = Qt.binding(() => wide || line.stacked ? line.width : Math.min(line.width, entry.implicitWidth))
            }

            spacing: 0
            opacity: shown ? 1 : 0
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop | Qt.AlignLeft
            Layout.preferredHeight: shown ? -1 : 0
            Layout.maximumHeight: shown ? Infinity : 0
            Layout.columnSpan: flowGrid.columns > 1 && wide ? flowGrid.columns : 1

            AtomLabel {
                Layout.fillWidth: true
                labelText: cell.first ? cell.first.shownTitle : ""
                topSpace: 18
                bottomSpace: 10
            }
        }
    }

    Component {
        id: rowComp
        Flow {
            readonly property bool entryRow: true
            property bool wide: false
            readonly property bool noted: {         // (its answers have a line of text under them)
                for (let i = 0; i < children.length; i++)
                    if (children[i].visible && String(children[i].subtitle || "").length > 0) return true
                return false
            }
            readonly property real gap: noted ? 28 : 10
            readonly property real wanted: {
                let w = -gap
                for (let i = 0; i < children.length; i++)
                    if (children[i].visible) w += children[i].implicitWidth + gap
                return Math.max(0, w)
            }
            readonly property bool stacked: wide || (noted && wanted > width)
            Layout.preferredWidth: wanted           // (never its own width, which follows the page's)
            Layout.fillWidth: true
            Layout.bottomMargin: implicitHeight > 0 ? 10 : 0
            spacing: stacked ? 14 : gap
        }
    }

    Component.onCompleted: adoptEntries()

    ColumnLayout {
        id: groupCol
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
        }
        spacing: 6

        AtomHeading {
            id: sectionHead
            Layout.fillWidth: true
            title: root.title
            visible: text.length > 0 && root.shown
            topSpace: 30
            bottomSpace: 4
        }

        GridLayout {
            id: flowGrid
            Layout.fillWidth: true
            columns: root.width >= 960 ? 2 : 1
            columnSpacing: 44
            rowSpacing: 10
        }
    }
}
