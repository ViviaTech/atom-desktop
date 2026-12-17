import QtQuick
import QtQuick.Effects
import Atom
import Rice

// The Theme page's Materials (the screen being edited, or all of them): what its taskbar, launcher and windows are
// made of (atom/materials.py; each screen keeps the three apart). "Wear it on" picks where a material goes:
// everything, or one part; then a card per material, saying where it is worn now. Each card's picture is drawn by
// the same material as the real surfaces (Atom Material, LiquidGlass, a blur), over the edited screen's wallpaper
// with a window behind: whether that window shows through is the point (see-through windows were unreadable on the
// TV). The picture shows the part chosen: the taskbar's islands, the launcher, or a window. The cards come from the
// catalog (Atom's own, then yours from `atom material add`, marked "Yours"); a material that moves runs its clock
// on its card while the card has the focus or the pointer. Under the cards, the parameters of the materials worn
// where a pick goes now, a slider each (a parameter is the material's own, the same everywhere it's worn).
Column {
    id: mc
    required property Item studio
    readonly property var lk: studio.look
    readonly property var model: studio.model
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    readonly property real gap: studio.cd(18)
    readonly property int cols: Math.max(2, Math.min(4, Math.floor((mc.width + gap) / (mc.d(245) + gap))))
    readonly property real cardW: Math.min(mc.d(300), (mc.width - gap * (cols - 1)) / cols)
    readonly property real cardH: cardW * 152 / 286
    readonly property var mats: (studio.row("materials") || { items: [] }).items
    readonly property string part: model.materialPart
    readonly property bool all: model.target === "all"
    readonly property string who: all ? "every screen's" : studio.targetName + "'s"
    readonly property string what: part === "all" ? (all ? "every part of every screen" : "every part of the " + studio.targetName)
        : part === "windows" ? who + " windows: apps, Atom Settings, notifications, the game menu and the on-screen keyboard"
        : who + " " + part
    readonly property string wall: studio.targetThumb ? "file://" + studio.targetThumb : ""

    // ---- what lies behind every picture: the screen's wallpaper and a window on it (one copy, shared)
    Item {
        width: 0; height: 0
        Item {
            id: scene
            width: mc.cardW; height: mc.cardH
            Image {
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                source: mc.wall
                sourceSize.width: 480
                smooth: true
                onStatusChanged: if (status === Image.Ready) Qt.callLater(() => { sceneSrc.scheduleUpdate(); blurSrc.scheduleUpdate() })
            }
            Rectangle {         // a window behind, full of text
                x: parent.width * 0.06; y: parent.height * 0.12
                width: parent.width * 0.56; height: parent.height * 0.62
                radius: mc.d(8)
                color: mc.lk.light ? "#f4f5f8" : "#1d1f2a"
                Column {
                    x: mc.d(10); y: mc.d(10)
                    spacing: mc.d(5)
                    Repeater {
                        model: 7
                        Rectangle {
                            required property int index
                            width: (index % 3 === 0 ? 0.8 : index % 3 === 1 ? 0.62 : 0.7) * (scene.width * 0.56 - mc.d(20))
                            height: mc.d(4.5); radius: height / 2
                            color: mc.lk.light ? "#3a3d4a" : "#d8dbe6"
                        }
                    }
                }
            }
        }
        ShaderEffectSource { id: sceneSrc; sourceItem: scene; hideSource: true; live: false; smooth: true; mipmap: true }
        Item {
            id: blurred
            width: mc.cardW; height: mc.cardH
            ShaderEffectSource { anchors.fill: parent; sourceItem: scene; live: false; smooth: true; id: blurIn }
            layer.enabled: true
            layer.effect: MultiEffect { autoPaddingEnabled: false; blurEnabled: true; blur: 0.8; blurMax: 32 }
        }
        ShaderEffectSource { id: blurSrc; sourceItem: blurred; hideSource: true; live: false; smooth: true }
    }
    onCardWChanged: Qt.callLater(() => { sceneSrc.scheduleUpdate(); blurIn.scheduleUpdate(); blurSrc.scheduleUpdate() })
    onWallChanged: Qt.callLater(() => { sceneSrc.scheduleUpdate(); blurIn.scheduleUpdate(); blurSrc.scheduleUpdate() })

    StudioCap { studio: mc.studio; text: "Wear it on"; note: "one part, or everything at once" }
    Item { width: 1; height: mc.d(12) }
    Row {
        spacing: mc.d(12)
        Repeater {
            model: [["all", "select_all"], ["taskbar", "dock_to_bottom"], ["launcher", "apps"], ["windows", "web_asset"]]
            StudioChip {
                required property var modelData
                studio: mc.studio
                fkey: "mp:" + modelData[0]
                icon: modelData[1]
                text: mc.model.partNames[modelData[0]]
                count: (mc.model.rev, mc.model.materialValue(modelData[0]))
                chosen: mc.part === modelData[0]
                act: "Wear materials here"
                desc: "<b>" + mc.model.partNames[modelData[0]] + "</b> "
                    + (modelData[0] === "all" ? "A material picked below goes on the taskbar, the launcher and the windows."
                       : modelData[0] === "windows" ? "A material picked below goes on the windows: apps, Atom Settings, notifications, the game menu and the on-screen keyboard."
                       : "A material picked below goes on the " + modelData[0] + " only.")
                onActivated: mc.model.materialPart = modelData[0]
            }
        }
    }
    Item { width: 1; height: mc.d(28) }
    StudioCap { studio: mc.studio; text: "Material"; note: "for " + mc.what }
    Item { width: 1; height: mc.d(12) }
    Grid {
        columns: mc.cols
        columnSpacing: mc.gap
        rowSpacing: mc.gap
        Repeater {
            model: mc.mats
            StudioCard {
                id: card
                required property var modelData
                readonly property string st: modelData.style
                studio: mc.studio
                picW: mc.cardW; picH: mc.cardH
                fkey: "mat:" + st
                name: modelData.name
                note: modelData.user ? "Yours" : ""
                where: modelData.tag || ""
                current: !!modelData.current
                desc: "<b>" + modelData.name + "</b> " + modelData.desc + (modelData.user && modelData.author ? " By " + modelData.author + "." : "")
                    + " " + mc.studio.actKey + (mc.studio.actKey ? " puts" : "Puts") + " it on " + mc.what + "."
                act: modelData.current ? "In use" : "Wear it"
                onActivated: mc.model.apply(modelData)
                RoundPic {
                    id: pic
                    studio: mc.studio
                    anchors.fill: parent
                    ShaderEffect {     // the wallpaper and the window behind
                        anchors.fill: parent
                        readonly property var source: sceneSrc
                    }
                    // the surface wearing it: the taskbar's islands (a notch along the bottom), the launcher (all of
                    // it), or a window over the one behind
                    readonly property rect r: mc.part === "taskbar" ? Qt.rect(width * 0.1, height * 0.8, width * 0.8, height * 0.2 + mc.d(16))
                                            : mc.part === "launcher" ? Qt.rect(0, 0, width, height)
                                            : Qt.rect(width * 0.38, height * 0.26, width * 0.56, height * 0.6)
                    readonly property real rad: mc.part === "launcher" ? -1 : mc.d(mc.part === "taskbar" ? 8 : 9)
                    Frost {             // a live material of yours lies over the blur, as on the real surfaces
                        visible: !!card.modelData.live && card.st !== "clear"
                        x: pic.r.x; y: pic.r.y; width: pic.r.width; height: pic.r.height
                        backdrop: blurSrc
                        radius: Math.max(0, pic.rad)
                        tintAlpha: 0
                        rimAlpha: 0
                        sheen: 0
                        lift: 0
                    }
                    Material {
                        visible: card.st !== "liquid" && card.st !== "clear"
                        animate: card.focused || card.hovered
                        x: pic.r.x; y: pic.r.y; width: pic.r.width; height: pic.r.height
                        material: card.st
                        pal: mc.studio.targetPal
                        screenPos: Qt.point(x, y)
                        screenSize: Qt.size(pic.width, pic.height)
                        radius: pic.rad
                        veil: mc.part === "launcher" ? (card.st === "matte" || card.st === "none" ? 0.3 : 0.06) : Prefs.surfaceVeil(card.st)
                        sheen: mc.part === "launcher" ? 0 : 0.06
                        rimA: mc.lk.primary; rimB: mc.lk.tertiary
                        rimAlpha: mc.part === "launcher" ? 0 : 0.45
                    }
                    Frost {             // Blur: what's behind, blurred, under a tint
                        visible: card.st === "clear"
                        x: pic.r.x; y: pic.r.y; width: pic.r.width; height: pic.r.height
                        backdrop: blurSrc
                        radius: Math.max(0, pic.rad)
                        tint: mc.lk.light ? Tokens.neutral.light : Tokens.neutral.dark
                        tintAlpha: mc.part === "launcher" ? 0.36 : 0.5
                        rimA: mc.lk.primary; rimB: mc.lk.tertiary
                        rimAlpha: mc.part === "launcher" ? 0 : 0.45
                        lift: 0
                    }
                    LiquidGlass {       // Liquid glass: a card (the launcher, a window) or a lens (the islands)
                        visible: card.st === "liquid"
                        x: pic.r.x; y: pic.r.y; width: pic.r.width; height: pic.r.height
                        body: mc.part === "launcher" ? Qt.rect(-mc.d(60), -mc.d(60), width + mc.d(120), height + mc.d(120)) : Qt.rect(0, 0, width, height)
                        material: mc.part === "taskbar" ? "lens" : "card"
                        radius: Math.max(0, pic.rad)
                        frost: mc.part === "launcher" ? 6 : material === "card" ? 3 : 0
                        shadow: 0
                        dark: !mc.lk.light
                        backdrop: card.st === "liquid" ? sceneSrc : null
                        backdropRect: Qt.rect(0, 0, pic.width, pic.height)
                        screenPos: Qt.point(x, y)
                        viewport: Qt.size(pic.width, pic.height)
                    }
                    // what the surface holds (so it reads as one): a window's title and lines, the islands' icons,
                    // the launcher's ring
                    Item {
                        x: pic.r.x; y: pic.r.y; width: pic.r.width; height: pic.r.height
                        Column {
                            visible: mc.part === "windows" || mc.part === "all"
                            x: mc.d(10); y: mc.d(10)
                            spacing: mc.d(6)
                            Rectangle { width: pic.r.width * 0.42; height: mc.d(6); radius: height / 2; color: mc.lk.fg; opacity: 0.85 }
                            Repeater {
                                model: 3
                                Rectangle { required property int index; width: pic.r.width * (0.7 - index * 0.12); height: mc.d(4.5); radius: height / 2; color: mc.lk.fgDim; opacity: 0.7 }
                            }
                        }
                        Row {
                            visible: mc.part === "taskbar"
                            x: mc.d(12); y: mc.d(7)
                            spacing: mc.d(10)
                            Repeater {
                                model: 5
                                Rectangle { required property int index; width: mc.d(12); height: width; radius: mc.d(3.5); color: index === 0 ? mc.lk.primary : C.alpha(mc.lk.fg, 0.6) }
                            }
                        }
                        Item {
                            visible: mc.part === "launcher"
                            anchors.fill: parent
                            Rectangle { x: parent.width * 0.08; y: parent.height * 0.42; width: parent.width * 0.26; height: mc.d(9); radius: mc.d(4); color: C.alpha(mc.lk.fg, 0.86) }
                            Rectangle { x: parent.width * 0.08; y: parent.height * 0.42 + mc.d(15); width: parent.width * 0.16; height: mc.d(5); radius: mc.d(3); color: C.alpha(mc.lk.fgDim, 0.6) }
                            Rectangle {
                                x: parent.width * 0.62; y: parent.height * 0.22
                                width: parent.height * 0.56; height: width; radius: width / 2
                                color: "transparent"; border.width: mc.d(1.2); border.color: C.alpha(mc.lk.fg, 0.4)
                                Rectangle { anchors.centerIn: parent; width: parent.width * 0.34; height: width; radius: width / 2; color: C.alpha(mc.lk.primary, 0.85) }
                            }
                        }
                    }
                    Rectangle {         // the card's hairline
                        anchors.fill: parent; radius: mc.d(14); color: "transparent"
                        border.width: mc.d(1); border.color: Qt.rgba(1, 1, 1, mc.lk.light ? 0.30 : 0.14)
                    }
                }
            }
        }
    }

    // ---- the parameters of what's worn here
    Repeater {
        model: (mc.model.rev, mc.model.materialTuning())
        Column {
            id: tune
            required property var modelData
            Item { width: 1; height: mc.d(28) }
            StudioCap { studio: mc.studio; text: tune.modelData.name; note: "its own, wherever it's worn" }
            Item { width: 1; height: mc.d(12) }
            Column {
                spacing: mc.d(12)
                Repeater {
                    model: tune.modelData.params
                    Column {
                        id: prm
                        required property var modelData
                        required property int index
                        spacing: mc.d(6)
                        Text {
                            text: prm.modelData.name
                            color: mc.lk.fgDim
                            font.family: Tokens.font.ui; font.pixelSize: mc.d(14)
                        }
                        StudioSlider {
                            studio: mc.studio
                            width: Math.min(mc.d(960), mc.width)
                            fkey: "mp:" + tune.modelData.id + ":" + prm.modelData.id
                            // (read live from the settings: Atom Prefs, as every surface wearing it does)
                            value: Prefs.materialParams(tune.modelData.id)[["x", "y", "z", "w"][prm.index]]
                            min: prm.modelData.min; max: prm.modelData.max; step: prm.modelData.step
                            def: prm.modelData.default
                            defLabel: "Default"
                            fmt: function (v) { return Number(v).toFixed(prm.modelData.step < 0.1 ? 2 : prm.modelData.step < 1 ? 1 : 0) }
                            desc: "<b>" + tune.modelData.name + " · " + prm.modelData.name + "</b> Left and right to change it, everywhere "
                                + tune.modelData.name + " is worn."
                            onCommit: v => mc.model.setMaterialParam(tune.modelData.id, prm.modelData.id, v)
                        }
                    }
                }
            }
        }
    }
}
