/*
    SPDX-FileCopyrightText: 2013 Marco Martin <mart@kde.org>
    SPDX-FileCopyrightText: 2026 ViVia Technologies

    SPDX-License-Identifier: GPL-2.0-or-later
*/
import QtQuick
import QtQuick.Layouts

import org.kde.plasma.core as PlasmaCore
import org.kde.ksvg as KSvg
import org.kde.plasma.plasmoid
import org.kde.kquickcontrolsaddons
import org.kde.kirigami as Kirigami

// What Plasma wraps a bar widget's compact form in: its tooltip, its keys, its name for a screen reader, and the popup its full form opens
// in. libplasma takes this file from the container before its own (Containment::compactApplet), so it counts for whatever sits on an Atom
// Bar, KDE's widgets and people's own too. It's KDE's (the shell package's contents/applet/CompactApplet.qml, 6.8.4) with one difference:
// KDE makes every widget's popup window at once, shown or not, and each of them works its frame out anew for every colour of a new colour
// scheme (32 of them with four screens: the shell stood still for 2 to 3 s). Here a widget gets its window the first time it opens one, and
// one whose full form is empty (Atom's panels are the shell's own) never does. tools/nested/test-bar-popups.sh counts them.
// What Plasma sets from C++ (compactRepresentation, fullRepresentation, plasmoidItem) and the objectName (AppletSlot.tipArea) keep their names.
PlasmaCore.ToolTipArea {
    id: root
    objectName: "org.kde.desktop-CompactApplet"
    anchors.fill: parent

    mainText: root.plasmoidItem.toolTipMainText
    subText: root.plasmoidItem.toolTipSubText
    location: Plasmoid.location
    active: !root.plasmoidItem.expanded
    textFormat: root.plasmoidItem.toolTipTextFormat
    mainItem: root.plasmoidItem.toolTipItem ? root.plasmoidItem.toolTipItem : null

    readonly property bool vertical: root.location === PlasmaCore.Types.RightEdge || root.location === PlasmaCore.Types.LeftEdge

    property Item fullRepresentation
    property Item compactRepresentation
    property Item expandedFeedback: expandedItem
    property PlasmoidItem plasmoidItem

    // nothing in the full form: a plain Item with nothing in it (`fullRepresentation: Item {}`, what a widget without a popup has to say)
    readonly property bool hollow: !!root.fullRepresentation && root.fullRepresentation.children.length === 0
                                   && String(root.fullRepresentation).startsWith("QQuickItem")
    readonly property bool wanted: root.plasmoidItem.expanded && !!root.fullRepresentation && !root.hollow
    onWantedChanged: if (root.wanted) popup.active = true

    // opened with nothing to open (Meta on the launcher, Enter on a widget whose panel is the shell's): it's closed again
    readonly property bool idle: root.plasmoidItem.expanded && root.hollow
    onIdleChanged: if (root.idle) Qt.callLater(root.fold)
    function fold() {
        if (root.idle)
            root.plasmoidItem.expanded = false
    }

    onCompactRepresentationChanged: {
        if (root.compactRepresentation) {
            root.compactRepresentation.anchors.fill = null
            root.compactRepresentation.parent = compactRepresentationParent
            root.compactRepresentation.anchors.fill = compactRepresentationParent
            root.compactRepresentation.visible = true
        }
        root.visible = true
    }

    // Plasma may make the full form ahead of its first opening: it waits out of sight until there's a window for it
    onFullRepresentationChanged: {
        if (!root.fullRepresentation)
            return
        if (popup.item) {
            popup.item.take()
        } else {
            root.fullRepresentation.anchors.fill = null
            root.fullRepresentation.parent = shelf
        }
    }
    Item {
        id: shelf
        visible: false
    }

    FocusScope {
        id: compactRepresentationParent
        anchors.fill: parent
        activeFocusOnTab: true
        onActiveFocusChanged: {
            // When the scope gets the active focus, try to focus its first descendant,
            // if there is on which has activeFocusOnTab
            if (!activeFocus)
                return
            const nextItem = nextItemInFocusChain()
            let candidate = nextItem
            while (candidate.parent) {
                if (candidate === compactRepresentationParent) {
                    nextItem.forceActiveFocus()
                    return
                }
                candidate = candidate.parent
            }
        }

        objectName: "expandApplet"
        Accessible.name: root.mainText
        Accessible.description: i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:whatsthis Accessible description for panel widget %1", "Open %1", root.subText)
        Accessible.role: Accessible.Button
        Accessible.onPressAction: Plasmoid.activated()

        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Space:
            case Qt.Key_Enter:
            case Qt.Key_Return:
            case Qt.Key_Select:
                Plasmoid.activated()
                break
            }
        }
    }

    KSvg.FrameSvgItem {
        id: expandedItem
        z: -100

        property var containerMargins: {
            let item = root
            while (item.parent) {
                item = item.parent
                if (item.isAppletContainer)
                    return item.getMargins
            }
            return undefined
        }

        anchors {
            fill: parent
            property bool returnAllMargins: true
            // The above makes sure margin is returned even for side margins, that
            // would be otherwise turned off.
            bottomMargin: !root.vertical && expandedItem.containerMargins ? -expandedItem.containerMargins('bottom', returnAllMargins) : 0
            topMargin: !root.vertical && expandedItem.containerMargins ? -expandedItem.containerMargins('top', returnAllMargins) : 0
            leftMargin: root.vertical && expandedItem.containerMargins ? -expandedItem.containerMargins('left', returnAllMargins) : 0
            rightMargin: root.vertical && expandedItem.containerMargins ? -expandedItem.containerMargins('right', returnAllMargins) : 0
        }
        imagePath: "widgets/tabbar"
        visible: opacity > 0
        prefix: {
            let prefix
            switch (Plasmoid.location) {
            case PlasmaCore.Types.LeftEdge:
                prefix = "west-active-tab"
                break
            case PlasmaCore.Types.TopEdge:
                prefix = "north-active-tab"
                break
            case PlasmaCore.Types.RightEdge:
                prefix = "east-active-tab"
                break
            default:
                prefix = "south-active-tab"
            }
            if (!hasElementPrefix(prefix))
                prefix = "active-tab"
            return prefix
        }
        opacity: root.wanted ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: Kirigami.Units.shortDuration
                easing.type: Easing.InOutQuad
            }
        }
    }

    Timer {
        id: expandedSync
        interval: 100
        onTriggered: root.plasmoidItem.expanded = !!popup.item && popup.item.visible
    }

    Connections {
        target: Plasmoid.internalAction("configure")
        function onTriggered() {
            if (root.plasmoidItem.hideOnWindowDeactivate)
                root.plasmoidItem.expanded = false
        }
    }

    Connections {
        target: root.Plasmoid
        function onContextualActionsAboutToShow() { root.hideImmediately() }
    }

    // the popup's window: from its first opening on (kept then, as KDE does: what it shows stays where it was)
    Loader {
        id: popup
        active: false
        sourceComponent: PlasmaCore.AppletPopup {
            id: dialog
            objectName: "popupWindow"

            // the full form comes in before the window shows, or it would open at the wrong size
            property bool ready: false
            Component.onCompleted: {
                dialog.take()
                dialog.ready = true
            }
            function take() {
                const full = root.fullRepresentation
                if (!full)
                    return
                full.anchors.fill = null
                full.parent = appletParent
                full.anchors.fill = appletParent

                // This avoids the content being drawn underneath the
                // separator between the panel and the applet.
                if (!separator.visible)
                    return
                if (Plasmoid.location === PlasmaCore.Types.TopEdge)
                    full.anchors.topMargin = separator.height
                else if (Plasmoid.location === PlasmaCore.Types.BottomEdge)
                    full.anchors.bottomMargin = separator.height
                else if (Plasmoid.location === PlasmaCore.Types.LeftEdge)
                    full.anchors.leftMargin = separator.width
                else if (Plasmoid.location === PlasmaCore.Types.RightEdge)
                    full.anchors.rightMargin = separator.width
            }

            popupDirection: {
                switch (Plasmoid.location) {
                case PlasmaCore.Types.TopEdge:
                    return Qt.BottomEdge
                case PlasmaCore.Types.LeftEdge:
                    return Qt.RightEdge
                case PlasmaCore.Types.RightEdge:
                    return Qt.LeftEdge
                default:
                    return Qt.TopEdge
                }
            }
            margin: (Plasmoid.containmentDisplayHints & PlasmaCore.Types.ContainmentPrefersFloatingApplets) ? Kirigami.Units.largeSpacing : 0

            Behavior on margin {
                NumberAnimation {
                    // Since the panel animation won't be perfectly in sync,
                    // using a duration larger than the panel animation results
                    // in a better-looking animation.
                    duration: Kirigami.Units.veryLongDuration
                    easing.type: Easing.OutCubic
                }
            }

            floating: Plasmoid.location === PlasmaCore.Types.Floating
            removeBorderStrategy: Plasmoid.location === PlasmaCore.Types.Floating
                ? PlasmaCore.AppletPopup.AtScreenEdges
                : PlasmaCore.AppletPopup.AtScreenEdges | PlasmaCore.AppletPopup.AtPanelEdges

            hideOnWindowDeactivate: root.plasmoidItem.hideOnWindowDeactivate
            visible: dialog.ready && root.wanted
            visualParent: root.compactRepresentation
            backgroundHints: (Plasmoid.containmentDisplayHints & PlasmaCore.Types.ContainmentPrefersOpaqueBackground) ? PlasmaCore.AppletPopup.SolidBackground : PlasmaCore.AppletPopup.StandardBackground
            appletInterface: root.plasmoidItem

            property var oldStatus: PlasmaCore.Types.UnknownStatus

            onVisibleChanged: {
                if (!visible) {
                    expandedSync.restart()
                    Plasmoid.status = oldStatus
                } else {
                    oldStatus = Plasmoid.status
                    Plasmoid.status = PlasmaCore.Types.RequiresAttentionStatus
                    // This call currently fails and complains at runtime:
                    // QWindow::setWindowState: QWindow::setWindowState does not accept Qt::WindowActive
                    dialog.requestActivate()
                }
            }
            // It's a MouseEventListener to get all the events, so the eventfilter will be able to catch them
            mainItem: MouseEventListener {
                id: appletParent

                focus: true

                // Workaround for QTBUG-146992
                enabled: dialog.visible

                Keys.onEscapePressed: root.plasmoidItem.expanded = false

                property real extraWidth: 0
                property real extraHeight: 0

                Layout.minimumWidth: root.fullRepresentation ? root.fullRepresentation.Layout.minimumWidth + extraWidth : 0
                Layout.minimumHeight: root.fullRepresentation ? root.fullRepresentation.Layout.minimumHeight + extraHeight : 0

                Layout.maximumWidth: root.fullRepresentation ? root.fullRepresentation.Layout.maximumWidth + extraWidth : Infinity
                Layout.maximumHeight: root.fullRepresentation ? root.fullRepresentation.Layout.maximumHeight + extraHeight : Infinity

                implicitWidth: {
                    if (root.fullRepresentation !== null) {
                        if (root.fullRepresentation.Layout.preferredWidth > 0)
                            return root.fullRepresentation.Layout.preferredWidth + extraWidth
                        if (root.fullRepresentation.implicitWidth > 0)
                            return root.fullRepresentation.implicitWidth + extraWidth
                    }
                    return Kirigami.Units.iconSizes.sizeForLabels * 35
                }
                implicitHeight: {
                    if (root.fullRepresentation !== null) {
                        if (root.fullRepresentation.Layout.preferredHeight > 0)
                            return root.fullRepresentation.Layout.preferredHeight + extraHeight
                        if (root.fullRepresentation.implicitHeight > 0)
                            return root.fullRepresentation.implicitHeight + extraHeight
                    }
                    return Kirigami.Units.iconSizes.sizeForLabels * 25
                }

                onActiveFocusChanged: {
                    if (activeFocus && root.fullRepresentation)
                        root.fullRepresentation.forceActiveFocus()
                }

                // Draws a line between the applet dialog and the panel
                KSvg.SvgItem {
                    id: separator
                    // Only draw for popups of panel applets, not desktop applets
                    visible: [PlasmaCore.Types.TopEdge, PlasmaCore.Types.LeftEdge, PlasmaCore.Types.RightEdge, PlasmaCore.Types.BottomEdge]
                        .includes(Plasmoid.location) && !dialog.margin
                    anchors {
                        topMargin: -dialog.topPadding
                        leftMargin: -dialog.leftPadding
                        rightMargin: -dialog.rightPadding
                        bottomMargin: -dialog.bottomPadding
                    }
                    z: 999 /* Draw the line on top of the applet */
                    elementId: (Plasmoid.location === PlasmaCore.Types.TopEdge || Plasmoid.location === PlasmaCore.Types.BottomEdge) ? "horizontal-line" : "vertical-line"
                    imagePath: "widgets/line"
                    states: [
                        State {
                            when: Plasmoid.location === PlasmaCore.Types.TopEdge
                            AnchorChanges {
                                target: separator
                                anchors {
                                    top: separator.parent.top
                                    left: separator.parent.left
                                    right: separator.parent.right
                                }
                            }
                            PropertyChanges {
                                separator.height: 1
                                appletParent.extraHeight: 1
                                appletParent.extraWidth: 0
                            }
                        },
                        State {
                            when: Plasmoid.location === PlasmaCore.Types.LeftEdge
                            AnchorChanges {
                                target: separator
                                anchors {
                                    left: separator.parent.left
                                    top: separator.parent.top
                                    bottom: separator.parent.bottom
                                }
                            }
                            PropertyChanges {
                                separator.width: 1
                                appletParent.extraHeight: 0
                                appletParent.extraWidth: 1
                            }
                        },
                        State {
                            when: Plasmoid.location === PlasmaCore.Types.RightEdge
                            AnchorChanges {
                                target: separator
                                anchors {
                                    top: separator.parent.top
                                    right: separator.parent.right
                                    bottom: separator.parent.bottom
                                }
                            }
                            PropertyChanges {
                                separator.width: 1
                                appletParent.extraHeight: 0
                                appletParent.extraWidth: 1
                            }
                        },
                        State {
                            when: Plasmoid.location === PlasmaCore.Types.BottomEdge
                            AnchorChanges {
                                target: separator
                                anchors {
                                    left: separator.parent.left
                                    right: separator.parent.right
                                    bottom: separator.parent.bottom
                                }
                            }
                            PropertyChanges {
                                separator.height: 1
                                appletParent.extraHeight: 1
                                appletParent.extraWidth: 0
                            }
                        }
                    ]
                }

                LayoutMirroring.enabled: Application.layoutDirection === Qt.RightToLeft
                LayoutMirroring.childrenInherit: true
            }
        }
    }
}
