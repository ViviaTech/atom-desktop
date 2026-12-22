pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice

// The Theme page's Materials, for the screen being edited (or all of them), read from the top down: where (the screen's
// five places, each a small live picture of what it wears now), which material (a card each: that place wearing it),
// and its options there (its colour, how much of it, Liquid glass's frost, text kept readable; the docked taskbar and
// the keyboard's keys have their own; the material's parameters are the same wherever it's worn). After the materials, the
// mixes: a material and such options kept under a name, to wear on any place in one press. atom/materials.py has the model; Prefs.adds() reads it back live, so every picture here follows a change as the desktop does.
Column {
    id: mc
    required property Item studio
    readonly property var lk: studio.look
    readonly property var model: studio.model
    readonly property var tp: studio.targetPal
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    readonly property bool all: model.target === "all"
    readonly property var place: model.place
    readonly property string area: model.materialArea
    readonly property bool inner: model.materialInner && !!place.inner
    readonly property var worn: (model.rev, model.draft, model.wearing(studio.targetScreen))
    readonly property string mat: worn[place.id] || "solid"
    readonly property var info: model.materialCatalog.find(m => m.id === mc.mat) || ({ name: "", params: [] })
    readonly property bool liquid: mat === "liquid"
    readonly property bool bar: place.id === "taskbar"
    readonly property bool keys: area === "keys"
    // what's chosen for the place, on the screen edited (every screen: on this one, as the pictures show)
    readonly property var adds: Prefs.adds(area, tp)
    readonly property bool modified: Prefs.isModified(area, tp)
    readonly property var own: Prefs.glass("", tp, bar)
    // whether text there needs help at all (KWin's blur under apps: their own fills are heavy there)
    readonly property bool helps: !keys && Prefs.materialSeeThrough(mat) && !(place.id === "windows" && Prefs.materialBlurs(mat))
    readonly property string on: all ? "on every screen" : "on the " + studio.targetName
    // a mix in words
    function told(mix) {
        const a = mix.adds, name = model.materialNames[mix.material] || "", colour = { surface: "surface", accent: "accent", primary: "primary", tertiary: "tertiary" }[a.tint]
        return [name, a.tint ? (colour ? "the " + colour + " colour" : a.tint) : "", a.amount !== undefined ? Math.round(a.amount * 100) + "% of it" : "",
                a.frost !== undefined ? "frost " + Math.round(a.frost) + " px" : "", a.readable === false ? "text left as it is" : ""].filter(Boolean).join(", ")
    }

    Scenes {
        id: scenes
        studio: mc.studio
        wallpaper: mc.studio.targetThumb ? "file://" + mc.studio.targetThumb : ""
        light: !!mc.tp.light
        w: placesRow.picW; h: placesRow.picH
    }

    // ---------------------------------------------------------------- where
    Row {
        id: placesRow
        readonly property real gap: mc.studio.cd(18)
        readonly property real picW: Math.min(mc.d(380), (mc.width - gap * (mc.model.places.length - 1)) / mc.model.places.length)
        readonly property real picH: Math.round(picW * 158 / 280)
        spacing: gap
        Repeater {
            model: mc.model.places
            Focusable {
                id: pc
                required property var modelData
                readonly property string wears: mc.worn[modelData.id] || ""
                readonly property bool chosen: mc.place.id === modelData.id
                studio: mc.studio
                width: placesRow.picW
                height: placesRow.picH + mc.d(10) + words.height
                fkey: "mp:" + modelData.id
                lensItem: shot
                lensRadius: mc.d(14)
                act: "Choose its material"
                desc: "<b>" + modelData.name + "</b> " + mc.studio.cap1(modelData.what) + ": " + (mc.model.materialNames[wears] || "") + " " + mc.on + "."
                onActivated: if (!chosen) { mc.model.materialInner = false; mc.model.materialPlace = modelData.id }
                RoundPic {
                    id: shot
                    studio: mc.studio
                    width: placesRow.picW; height: placesRow.picH
                    PlacePicture {
                        anchors.fill: parent
                        studio: mc.studio
                        scenes: scenes
                        area: pc.chosen && mc.inner && mc.bar ? "taskbar_docked" : pc.modelData.id
                        material: pc.wears || "solid"
                        pal: mc.tp
                        animate: pc.focused || pc.hovered
                    }
                    Rectangle {
                        anchors.fill: parent; radius: mc.d(14); color: "transparent"
                        border.width: pc.chosen ? mc.d(3) : mc.d(1)
                        border.color: pc.chosen ? mc.lk.primary : Qt.rgba(1, 1, 1, mc.lk.light ? 0.30 : 0.14)
                        Behavior on border.color { ColorAnimation { duration: Tokens.ms(220) } }
                    }
                }
                Row {
                    id: words
                    y: placesRow.picH + mc.d(10)
                    spacing: mc.d(9)
                    Text { id: placeName; text: pc.modelData.name; color: mc.lk.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mc.d(17) }
                    Text {
                        anchors.baseline: placeName.baseline
                        width: Math.min(implicitWidth, placesRow.picW - placeName.width - words.spacing)
                        elide: Text.ElideRight
                        text: mc.model.materialNames[pc.wears] || ""
                        color: mc.lk.fgDim; font.family: Tokens.font.ui; font.pixelSize: mc.d(14.5)
                    }
                }
            }
        }
    }
    Item { width: 1; height: mc.d(26) }

    // ---------------------------------------------------------------- which material
    Item {
        width: mc.width; height: Math.max(cap.height, mc.d(46))
        StudioCap { id: cap; studio: mc.studio; anchors.verticalCenter: parent.verticalCenter; text: "Material"; note: "for " + mc.place.what + ", " + mc.on }
        StudioChip {
            anchors.right: parent.right
            visible: !!mc.mat && mc.model.places.some(p => mc.worn[p.id] !== mc.mat)
            studio: mc.studio
            fkey: "mat:everywhere"
            icon: "select_all"
            text: mc.info.name + " everywhere"
            act: "Use it everywhere"
            desc: "<b>" + mc.info.name + " everywhere</b> Puts it on all five, " + mc.on + "."
            onActivated: mc.model.wear(mc.mat, mc.model.places.map(p => p.id))
        }
    }
    Item { width: 1; height: mc.d(8) }
    Grid {
        id: cards
        readonly property int count: mc.model.materialCatalog.length
        readonly property real least: mc.d(158)
        columns: Math.max(3, Math.min(Math.max(7, Math.min(count, 8)), Math.floor((mc.width + columnSpacing) / (least + columnSpacing))))
        columnSpacing: mc.studio.cd(14)
        rowSpacing: mc.d(14)
        readonly property real picW: (mc.width - columnSpacing * (columns - 1)) / columns
        Repeater {
            model: (mc.studio.row("materials") || { items: [] }).items
            StudioCard {
                id: card
                required property var modelData
                studio: mc.studio
                picW: Math.min(mc.d(240), cards.picW); picH: Math.round(picW * 158 / 280)
                fkey: "mat:" + modelData.style
                name: modelData.name
                note: modelData.user ? "Yours" : ""
                current: mc.mat === modelData.style
                desc: "<b>" + modelData.name + "</b> " + modelData.desc + (modelData.user && modelData.author ? " By " + modelData.author + "." : "")
                act: current ? "In use" : "Wear it"
                onActivated: if (!current || mc.all) mc.model.apply(modelData)
                RoundPic {
                    studio: mc.studio
                    anchors.fill: parent
                    PlacePicture {
                        anchors.fill: parent
                        studio: mc.studio
                        scenes: scenes
                        area: mc.bar && mc.inner ? "taskbar_docked" : mc.place.id
                        material: card.modelData.style
                        pal: mc.tp
                        animate: card.focused || card.hovered
                    }
                    Rectangle { anchors.fill: parent; radius: mc.d(14); color: "transparent"; border.width: mc.d(1); border.color: Qt.rgba(1, 1, 1, mc.lk.light ? 0.30 : 0.14) }
                }
            }
        }
    }
    Item { width: 1; height: mc.d(22); visible: mixes.visible }
    StudioCap { studio: mc.studio; visible: mixes.visible; text: "Your mixes"; note: "a material with its options, to wear on any place" }
    Item { width: 1; height: mc.d(12); visible: mixes.visible }
    Grid {
        id: mixes
        visible: Prefs.mixes.length > 0
        columns: cards.columns
        columnSpacing: cards.columnSpacing
        rowSpacing: cards.rowSpacing
        Repeater {
            model: Prefs.mixes
            StudioCard {
                id: mix
                required property var modelData
                readonly property string on: mc.keys ? mc.place.id : mc.area        // (the keys lie over it)
                studio: mc.studio
                picW: Math.min(mc.d(240), cards.picW); picH: Math.round(picW * 158 / 280)
                fkey: "mix:" + modelData.id
                name: modelData.name
                current: Prefs.wearsMix(modelData, on, mc.tp, mc.mat)
                desc: "<b>" + modelData.name + "</b> Your mix: " + mc.told(modelData) + "." + (mc.studio.moreKey ? " " + mc.studio.moreKey + " for more." : "")
                act: current ? "In use" : "Wear it"
                onActivated: if (!current || mc.all) mc.model.wearMix(modelData, on)
                onMenu: mc.studio.mixMenu(modelData, on, mix)
                RicePalette { id: mixPal; given: true; values: Prefs.valuesWith(mc.tp, mix.on, mix.modelData) }
                RoundPic {
                    studio: mc.studio
                    anchors.fill: parent
                    PlacePicture {
                        anchors.fill: parent
                        studio: mc.studio
                        scenes: scenes
                        area: mix.on
                        material: mix.modelData.material
                        pal: mixPal
                        animate: mix.focused || mix.hovered
                    }
                    Rectangle { anchors.fill: parent; radius: mc.d(14); color: "transparent"; border.width: mc.d(1); border.color: Qt.rgba(1, 1, 1, mc.lk.light ? 0.30 : 0.14) }
                }
            }
        }
    }
    Item { width: 1; height: mc.d(26) }

    // ---------------------------------------------------------------- its options there
    readonly property real labelW: Math.max(mc.d(96), Math.min(mc.d(130), width * 0.11))
    component Option: Row {
        id: op
        property string label: ""
        property bool shown: true
        default property alias control: slot.data
        visible: shown
        height: shown ? slot.height : 0
        Text {
            width: mc.labelW
            anchors.verticalCenter: parent.verticalCenter
            text: op.label
            color: mc.lk.fgDim; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: mc.d(16)
        }
        Item { id: slot; width: mc.width - mc.labelW; height: childrenRect.height }
    }
    readonly property real sliderW: Math.min(mc.d(960), width - labelW)

    Item {
        width: mc.width; height: mc.d(46)
        StudioCap {
            id: optCap
            studio: mc.studio
            anchors.verticalCenter: parent.verticalCenter
            text: "Options"
            note: mc.place.inner ? "" : "for " + mc.info.name + " here"
        }
        Row {           // the place's two halves
            visible: !!mc.place.inner
            x: mc.labelW
            spacing: mc.d(10)
            Repeater {
                model: !mc.place.inner ? [] : mc.bar ? [["At rest", "dock_to_bottom", "The taskbar with nothing over it: its islands on the wallpaper."],
                                                        ["Docked", "bottom_panel_open", "The taskbar with a window up against it: one bar from side to side."]]
                                                     : [["Keyboard", "keyboard", "The keyboard's own plate."], ["Keys", "keyboard_keys", "What the keys are made of, over the keyboard."]]
                StudioChip {
                    required property var modelData
                    required property int index
                    studio: mc.studio
                    fkey: "mi:" + index
                    icon: modelData[1]
                    text: modelData[0]
                    chosen: mc.inner === (index === 1)
                    act: "Show its options"
                    desc: "<b>" + modelData[0] + "</b> " + modelData[2]
                    onActivated: mc.model.materialInner = index === 1
                }
            }
        }
        Row {
            anchors.right: parent.right
            visible: mc.modified
            spacing: mc.d(10)
            StudioChip {
                id: keep
                visible: !mc.keys && !Prefs.mixes.some(m => Prefs.wearsMix(m, mc.area, mc.tp, mc.mat))
                studio: mc.studio
                fkey: "mix:save"
                icon: "bookmark_add"
                text: "Keep as a mix"
                act: "Name it"
                desc: "<b>Keep as a mix</b> " + mc.info.name + " with these options, under a name: a card below the materials, to wear on any place."
                onActivated: mc.studio.saveMix(keep, mc.mat, mc.area)
            }
            StudioChip {
                studio: mc.studio
                fkey: "mo:reset"
                icon: "restart_alt"
                text: "Reset"
                act: "Reset"
                desc: "<b>Reset</b> " + (mc.keys ? "The keys as they come" : mc.info.name + " as it comes") + ", " + mc.on + "."
                onActivated: mc.model.resetPlace(mc.area)
            }
        }
    }
    Item { width: 1; height: mc.d(14) }

    Column {
        spacing: mc.d(14)
        Option {
            label: "Material"
            shown: mc.keys
            Flow {
                width: parent.width
                spacing: mc.d(10)
                Repeater {
                    model: [{ id: "", name: "The keyboard's", desc: "The keys are a light fill over the keyboard's own material." }]
                        .concat(mc.model.materialCatalog.filter(m => m.kind === "opaque" || m.kind === "wallpaper"))
                    StudioChip {
                        required property var modelData
                        studio: mc.studio
                        fkey: "mo:keys:" + modelData.id
                        text: modelData.name
                        chosen: mc.adds.material === modelData.id
                        act: "Use it for the keys"
                        desc: "<b>" + modelData.name + "</b> " + modelData.desc
                        onActivated: mc.model.setPlace("keys", "material", modelData.id || "auto")
                    }
                }
            }
        }
        Option {
            label: "Colour"
            Flow {
                width: parent.width
                spacing: mc.d(10)
                Repeater {
                    model: [["", "Its own"], ["surface", "Surface"], ["accent", "Accent"], ["primary", "Primary"], ["tertiary", "Tertiary"]]
                    StudioChip {
                        required property var modelData
                        studio: mc.studio
                        fkey: "mo:tint:" + (modelData[0] || "own")
                        text: modelData[1]
                        dots: modelData[0] ? [Prefs.tintColor(modelData[0], mc.tp)] : mc.liquid && !mc.keys ? [mc.own.color] : []
                        chosen: mc.adds.tint === modelData[0]
                        act: "Use this colour"
                        desc: "<b>" + modelData[1] + "</b> " + (modelData[0] ? "The screen's " + ({ surface: "darkest surface", accent: "darkest surface with a breath of its accent",
                                                                 primary: "main accent", tertiary: "third accent" })[modelData[0]] + ", so it follows the wallpaper."
                                                               : mc.keys ? "The keys' own grey." : mc.info.name + " with no colour added.")
                        onActivated: mc.model.setPlace(mc.area, "tint", modelData[0] || "auto")
                    }
                }
                StudioChip {
                    id: pick
                    readonly property bool mine: mc.adds.tint.startsWith("#")
                    studio: mc.studio
                    fkey: "mo:tint:pick"
                    icon: mine ? "" : "colorize"
                    text: mine ? mc.adds.tint : "Pick one"
                    dots: mine ? [mc.adds.tint] : []
                    chosen: mine
                    act: "Pick a colour"
                    desc: "<b>Pick one</b> A colour of your own, whatever the wallpaper."
                    onActivated: mc.studio.editAccent({ role: "place:" + mc.area, name: "", current: mine, editTitle: mc.keys ? "The keys' colour" : mc.place.name + " colour",
                                                        hex: C.hex(mine ? mc.adds.tint : mc.adds.tint ? Prefs.tintColor(mc.adds.tint, mc.tp) : mc.tp.primary) }, pick)
                }
            }
        }
        Option {
            label: mc.keys ? "Solid" : "Amount"
            shown: mc.keys || mc.liquid || !!mc.adds.tint
            StudioSlider {
                readonly property real own: mc.keys ? (mc.adds.material ? 0 : Prefs.ownKeys.amount) : mc.liquid ? mc.own.amount : Prefs.tintAmount
                studio: mc.studio
                width: mc.sliderW
                fkey: "mo:amount"
                value: mc.adds.amount !== null ? mc.adds.amount : own
                min: 0; max: 1; step: 0.02; def: own
                defLabel: "Its own"
                fmt: function (v) { return Math.round(Number(v) * 100) + "%" }
                desc: mc.keys ? "<b>Solid</b> How much of the keyboard behind them the keys cover."
                              : "<b>Amount</b> How much of the colour lies over what's behind. Left and right to change it."
                onCommit: v => mc.model.setPlace(mc.area, "amount", Math.abs(v - own) < 0.005 ? "auto" : v)
            }
        }
        Option {
            label: "Frost"
            shown: mc.liquid && !mc.keys
            StudioSlider {
                readonly property real own: mc.own.frost
                studio: mc.studio
                width: mc.sliderW
                fkey: "mo:frost"
                value: mc.adds.frost !== null ? mc.adds.frost : own
                min: 0; max: 24; step: 1; def: own
                defLabel: "Its own"
                fmt: function (v) { return Math.round(Number(v)) + " px" }
                desc: "<b>Frost</b> How blurred what's behind the glass is: clear at 0, only its colours at the end."
                onCommit: v => mc.model.setPlace(mc.area, "frost", Math.abs(v - own) < 0.05 ? "auto" : v)
            }
        }
        Option {
            label: "Outline"
            shown: mc.keys
            StudioSlider {
                readonly property real own: Prefs.ownKeys.outline
                studio: mc.studio
                width: mc.sliderW
                fkey: "mo:outline"
                value: mc.adds.outline !== null ? mc.adds.outline : own
                min: 0; max: 1; step: 0.05; def: own
                defLabel: "Its own"
                fmt: function (v) { return Math.round(Number(v) * 100) + "%" }
                desc: "<b>Outline</b> How strong the line round each key is."
                onCommit: v => mc.model.setPlace("keys", "outline", Math.abs(v - own) < 0.005 ? "auto" : v)
            }
        }
        Option {
            label: "Text"
            shown: mc.helps
            StudioToggle {
                studio: mc.studio
                fkey: "mo:readable"
                text: "Keep it readable"
                chosen: mc.adds.readable
                desc: "<b>Keep it readable</b> Adds just enough shade for text to read over whatever is behind. Off: " + mc.info.name + " as it is, hard to read over a bright window."
                onActivated: mc.model.setPlace(mc.area, "readable", !mc.adds.readable)
            }
        }
        Repeater {          // the material's own, the same wherever it's worn
            model: mc.keys ? [] : mc.info.params
            Option {
                id: prm
                required property var modelData
                required property int index
                label: modelData.name
                StudioSlider {
                    studio: mc.studio
                    width: mc.sliderW
                    fkey: "mo:own:" + prm.modelData.id
                    value: Prefs.materialParams(mc.mat)[["x", "y", "z", "w"][prm.index]]
                    min: prm.modelData.min; max: prm.modelData.max; step: prm.modelData.step; def: prm.modelData.default
                    defLabel: "Default"
                    fmt: function (v) { return Number(v).toFixed(prm.modelData.step < 0.1 ? 2 : prm.modelData.step < 1 ? 1 : 0) }
                    desc: "<b>" + mc.info.name + " · " + prm.modelData.name + "</b> The material's own: it changes everywhere " + mc.info.name + " is worn."
                    onCommit: v => mc.model.setMaterialParam(mc.mat, prm.modelData.id, v)
                }
            }
        }
    }
}
