import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.ksysguard.sensors as Sensors
import org.kde.plasma.plasma5support as P5Support
import Atom
import Rice

// CPU / RAM / GPU as gradient rings, in the same style as the modules' meters, plus the battery while
// unplugged. The popup adds each GPU, a three-minute history of each meter (tabs) and what uses the most of it
// right now. GPUs are found at runtime, any number and vendor (Gpus.qml, atom/gpus.py): the bar's one GPU ring is
// the busiest awake GPU's (a fixed width whatever wakes or sleeps); none without a GPU that can tell its load. With
// settings bar.gpus "each" (Prefs.barGpus; Theme page > Desktop) the bar has a ring per such GPU instead, in the
// order they were found, a sleeping one's empty with its glyph dimmed (still a fixed width); the popup keeps one.
PlasmoidItem {
    id: root

    // its panel lives on the shell's sheet (Atom.Shell kind "stats"), grown out of this island
    readonly property string myScreenName: root.Window.window ? Screen.name : ""
    PortalHost { id: portal; widget: root; kind: "stats"; screenName: root.myScreenName; popup: root.popup }
    readonly property bool panelOpen: portal.open
    function islandRect() { return portal.rect() }
    function togglePanel() { portal.toggle() }
    function openPanel() { portal.show() }
    function closePanel() { portal.close() }
    function hoverPanel() { portal.hover() }

    RicePalette { id: pal; output: Screen.name }
    Account { id: me }
    readonly property real uiScale: pal.uiScale

    RiceShell {
        id: sh
        onNewData: (source, data) => {
            if (source.indexOf("#up") >= 0) root.uptime = parseFloat(data["stdout"] ?? "0") || 0;
            else if (source.indexOf("#top") >= 0) root.topProcs = root.parseTop(data["stdout"] ?? "");
            else if (source.indexOf("#smi") >= 0) gpus.takeSmi(data["stdout"] ?? "");
            else if (source.indexOf("#gpus") >= 0) root.tookGpus(data["stdout"] ?? "");
            disconnectSource(source);
        }
    }
    property real uptime: 0
    onPanelOpenChanged: if (panelOpen) sh.connectSource('cut -d" " -f1 /proc/uptime #up')

    // a bar whose islands are on another screen (kwin/rice_islands) samples slowly: its graph stays filled
    readonly property int rate: panelOpen ? 1000 : Shell.barShown(myScreenName) ? 2500 : 10000
    Sensors.Sensor { id: cpu;     sensorId: "cpu/all/usage";               updateRateLimit: root.rate }
    Sensors.Sensor { id: cpuTemp; sensorId: "cpu/all/averageTemperature";  updateRateLimit: root.rate }
    Sensors.Sensor { id: mem;     sensorId: "memory/physical/usedPercent"; updateRateLimit: root.rate }
    Sensors.Sensor { id: memUsed; sensorId: "memory/physical/used";        updateRateLimit: root.rate }
    Sensors.Sensor { id: memTot;  sensorId: "memory/physical/total";       updateRateLimit: 60000 }
    function num(s) { const v = Number(s.value); return isFinite(v) ? v : 0 }

    // The GPUs (not ksystemstats: its NVIDIA reader keeps `nvidia-smi dmon` running, so a laptop's dGPU never
    // sleeps). Found once per session by the first bar to show the islands (bin/gpus.py find) and shared by every
    // bar through Shell.gpus with what was read of each; only the shown bar (or the open popup) reads them.
    Gpus {
        id: gpus
        found: Shell.gpus ? Shell.gpus.found : null
        memo: Shell.gpus ? Shell.gpus.memo : ({})
        running: root.sampling || root.panelOpen
        interval: root.panelOpen ? 1000 : 2500
        eager: root.panelOpen
        // one fixed command line while the same GPUs are awake: a repeating name for RiceShell
        onSmi: argv => sh.connectSource(argv.map(a => sh.q(a)).join(" ") + " 2>/dev/null #smi")
        onLost: { if (Shell.gpus) Shell.gpus.asked = false; root.findGpus() }
    }
    Component.onCompleted: {
        if (!Shell.gpus) Shell.gpus = ({ found: null, memo: {}, asked: false })
        if (root.sampling) root.findGpus()
    }
    function findGpus() {
        const share = Shell.gpus
        if (!share || share.asked) return
        share.asked = true
        sh.connectSource('python3 "$HOME/.config/plasma-rice/bin/gpus.py" find #gpus')
    }
    function tookGpus(out) {
        let found = null
        try { found = JSON.parse(out) } catch (e) { console.warn("sysstats: bin/gpus.py find:", e) }
        Shell.gpus = ({ found: found && Array.isArray(found.gpus) ? found : { gpus: [], smi: null }, memo: {}, asked: true })
    }
    // a GPU ring while the GPUs aren't known yet (most machines have one: no widening a moment after login)
    readonly property bool hasGpu: !gpus.ready || gpus.readable
    readonly property int statCount: hasGpu ? 3 : 2
    function gpuSub() {
        const b = gpus.busiest
        if (!b) return gpus.list.length && gpus.list.every(e => e.asleep) ? "asleep" : ""
        const t = b.temp !== null ? Math.round(b.temp) + "°C" : ""
        return gpus.list.length > 1 ? b.short + (t ? " · " + t : "") : t
    }
    readonly property var stats: [
        { key: "cpu", label: "CPU", icon: "memory", value: num(cpu), from: "primary", to: "secondary",
          sub: cpuTemp.value ? Math.round(num(cpuTemp)) + "°C" : "" },
        { key: "mem", label: "RAM", icon: "memory_alt", value: num(mem), from: "secondary", to: "tertiary",
          sub: (num(memUsed) / 1073741824).toFixed(1) + " / " + Math.round(num(memTot) / 1073741824) + " GB" },
    ].concat(hasGpu ? [
        { key: "gpu", label: "GPU", icon: "stadia_controller", value: gpus.load, from: "tertiary", to: "primary",
          sub: gpuSub() },
    ] : [])
    // the bar's rings: `stats`, or with a ring per GPU (bar.gpus "each", 2+ GPUs that can tell their load) the GPU
    // one split, each GPU by its own load (0 asleep)
    readonly property var ringGpus: gpus.gpuList.filter(g => g.smi || g.missing.indexOf("load") < 0)
    readonly property bool eachGpu: Prefs.barGpus === "each" && ringGpus.length > 1
    readonly property var barStats: !eachGpu ? stats : stats.slice(0, 2).concat(ringGpus.map(g => {
        const e = gpus.list.find(x => x.id === g.id)
        const asleep = !e || e.asleep
        return { key: "gpu", label: g.short || "GPU", icon: g.integrated ? "developer_board" : "stadia_controller",
                 value: asleep || e.load === null ? 0 : e.load, from: "tertiary", to: "primary", asleep: asleep }
    }))
    readonly property int barCount: eachGpu ? 2 + ringGpus.length : statCount
    // the screen's own colour family; past 70 / 90 % the (harmonized) warning colours take over
    function heat(v, base) { return v >= 90 ? pal.bad : v >= 70 ? pal.warn : pal[base] }
    // the battery the other way round: under 20 / 10 % charge
    function tint(stat, base) {
        return stat.key !== "bat" ? heat(stat.value, base) : stat.value <= 10 ? pal.bad : stat.value <= 20 ? pal.warn : pal[base];
    }

    // the charge, as a fourth ring on the bar only while the laptop runs on battery. Plasma's power
    // engine follows UPower's signals, so nothing is polled
    P5Support.DataSource {
        engine: "powermanagement"
        connectedSources: ["Battery"]
        onNewData: (source, data) => root.batt = data
    }
    property var batt: ({})
    readonly property bool unplugged: batt["Has Battery"] === true && batt["State"] === "Discharging"
    readonly property var battery: {
        const v = Number(batt["Percent"]) || 0;
        return { key: "bat", label: "Battery", value: v, from: "secondary", to: "primary",
                 icon: v <= 10 ? "battery_alert" : v >= 95 ? "battery_full" : "battery_" + Math.round(v / 100 * 6) + "_bar",
                 sub: leftText(Number(batt["Smoothed Remaining msec"]) || 0) };
    }
    function leftText(ms) {
        const m = Math.round(ms / 60000), h = Math.floor(m / 60);
        return m > 0 ? (h ? h + "h " : "") + m % 60 + "m left" : "";
    }

    // three minutes of each, sampled every 2 s all the time (data only: nothing is drawn while the
    // popup is closed), so the graph is full the moment it opens. Every bar has this widget but the islands
    // show on one screen (kwin/rice_islands): only that bar samples, and the history goes with the islands
    // (Shell.stats: the bar arriving picks up where the one leaving stopped)
    readonly property int samples: 90
    readonly property bool sampling: Shell.barShown(myScreenName)
    property var history: [[], [], []]
    onSamplingChanged: {
        if (sampling && Shell.stats) history = Shell.stats
        if (sampling) findGpus()
    }
    Timer {
        interval: 2000; running: root.sampling; repeat: true; triggeredOnStart: true
        onTriggered: {
            const now = [root.num(cpu), root.num(mem), gpus.load]
            root.history = now.map((v, i) => root.history[i].concat([v]).slice(-root.samples))
            Shell.stats = root.history
        }
    }
    property int tab: 0                 // which history the popup shows: cpu / mem / gpu
    onStatCountChanged: if (tab >= statCount) tab = 0

    // the top three for the shown tab, refreshed every 2 s while open. GPUs: every vendor's (bin/gpus.py top: the
    // DRM clients' engine time, nvidia-smi pmon for an awake NVIDIA; a sleeping one isn't woken for it)
    property var topProcs: []
    function topCommand() {
        return tab === 2
            ? 'python3 "$HOME/.config/plasma-rice/bin/gpus.py" top 2>/dev/null'
            : "ps -eo " + (tab === 1 ? "rss" : "pcpu") + ",comm --no-headers --sort=-" + (tab === 1 ? "rss" : "pcpu") + " | head -3"
    }
    function readTop() { sh.connectSource(topCommand() + " #top") }
    function parseTop(out) {
        return out.split("\n").map(l => l.trim()).filter(l => l).map(l => {
            const i = l.indexOf(" ");
            const v = Number(l.slice(0, i));
            // rss is in KiB (a GPU share comes weighted by the clock like the ring: bin/gpus.py)
            return { name: l.slice(i + 1).trim(), value: tab === 1 ? v / 1048576 : v }
        });
    }
    Timer { interval: 2000; running: root.panelOpen; repeat: true; triggeredOnStart: true; onTriggered: root.readTop() }
    onTabChanged: { topProcs = []; readTop() }
    function openMonitor() {
        // through systemd, not as the shell's own child, which would give it the shell's memory settings (lean.cpp)
        sh.connectSource("kstart --application org.kde.plasma-systemmonitor >/dev/null 2>&1 #run");
        root.closePanel();
    }

    function upText(s) {
        const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60);
        return "up " + (d ? d + "d " : "") + (h ? h + "h " : "") + m + "m";
    }

    // ---------- fitting the bar (Rice/BarFit.qml): rings only, no numbers on the bar (the user, 2026-11-14:
    // they live in the popup and the tooltip), so the same width at every step
    BarFit { id: fit; widget: root }
    readonly property real ringW: 22 * uiScale
    readonly property real barWidth: {
        const cells = barCount + (unplugged ? 1 : 0)
        return 2 * Tokens.space.md * uiScale + cells * ringW + (cells - 1) * Tokens.space.sm * uiScale
    }
    readonly property var riceFit: [barWidth, barWidth, barWidth, barWidth, barWidth]

    toolTipMainText: "System"
    // the GPUs each by name when there are several ("RTX 4060 asleep  ·  Radeon 680M 3%")
    toolTipSubText: stats.slice(0, 2).map(s => s.label + " " + Math.round(s.value) + "%")
                    .concat(gpus.list.length ? [gpus.summary()] : !gpus.ready && hasGpu ? ["GPU –"] : [])
                    .concat(unplugged ? [battery.label + " " + Math.round(battery.value) + "%"] : []).join("  ·  ")
                    + (unplugged && battery.sub ? " (" + battery.sub + ")" : "")
    preferredRepresentation: compactRepresentation

    compactRepresentation: MouseArea {
        id: compact
        hoverEnabled: true
        // the rings with the same side padding as every rice bar widget (root.barWidth)
        // whole pixels: the panel sizes a widget to the floor of a fractional width but keeps the room,
        // and the island's glass then parts at the joint (a hairline of wallpaper)
        Layout.minimumWidth: Math.ceil(root.barWidth)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.fillHeight: true
        onClicked: root.togglePanel()
        onContainsMouseChanged: if (containsMouse) root.hoverPanel(); else portal.unhover()

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: Tokens.space.sm * root.uiScale
            Repeater {
                // a count: `stats` is a new array on every sensor update, and using it as the model
                // destroyed and rebuilt (blank, then sweeping from 0) every ring each time.
                // After the meters (two without a GPU ring) comes the battery, hidden while plugged in
                model: root.barCount + 1
                Item {
                    id: cell
                    required property int index
                    readonly property var stat: index < root.barCount ? root.barStats[index] : root.battery
                    visible: index < root.barCount || (index === root.barCount && root.unplugged)
                    implicitWidth: root.ringW; implicitHeight: implicitWidth
                    Ring {
                        anchors.fill: parent
                        thickness: 2.5 * root.uiScale
                        instant: true    // a 1.1 s sweep per update kept the panel redrawing
                        value: cell.stat.value
                        from: root.tint(cell.stat, cell.stat.from)
                        to: root.tint(cell.stat, cell.stat.to)
                        track: C.alpha(pal.fg, 0.14)
                        showText: false
                    }
                    Text {
                        anchors.centerIn: parent
                        text: cell.stat.icon
                        color: cell.stat.asleep ? C.alpha(root.tint(cell.stat, cell.stat.from), 0.45) : root.tint(cell.stat, cell.stat.from)
                        font.family: Tokens.font.icons
                        font.pixelSize: Math.round(12 * root.uiScale)
                    }
                }
            }
        }
    }

    // the popup, drawn on the shell's sheet (Atom panels/Portal.qml makes it there, in this context, so it
    // reads this widget's data), grown out of this island
    property Component popup: Component {
        Item {
            implicitWidth: 460
            implicitHeight: content.implicitHeight + 2 * Tokens.space.lg

            PopupIn {
                anchors.fill: parent
                active: root.panelOpen
                ricePalette: pal

                ColumnLayout {
                    id: content
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.lg }
                    spacing: Tokens.space.lg

                    PopupHeader {
                        Layout.fillWidth: true
                        palette: pal
                        title: "System"
                        subtitle: me.host + "  ·  " + root.upText(root.uptime)
                                  + (root.unplugged ? "  ·  battery " + Math.round(root.battery.value) + "%"
                                                      + (root.battery.sub ? ", " + root.battery.sub : "") : "")
                        trailing: IconButton {
                            palette: pal
                            icon: "monitoring"
                            tooltip: "Open System Monitor"
                            size: 34
                            onClicked: root.openMonitor()
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Repeater {
                            model: root.statCount    // a count, see the compact Repeater
                            ColumnLayout {
                                id: big
                                required property int index
                                readonly property var stat: root.stats[index]
                                Layout.fillWidth: true
                                spacing: Tokens.space.xs + 2
                                Ring {
                                    Layout.alignment: Qt.AlignHCenter
                                    implicitWidth: 118; implicitHeight: 118
                                    thickness: 10
                                    value: big.stat.value
                                    label: big.stat.label
                                    from: root.heat(big.stat.value, big.stat.from)
                                    to: root.heat(big.stat.value, big.stat.to)
                                    track: C.alpha(pal.fg, 0.08)
                                    textColor: pal.fg
                                    subColor: pal.fgDim
                                    active: root.panelOpen
                                }
                                Text {
                                    // filling the width lets the columns share the row evenly
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: big.stat.sub
                                    color: pal.fgDim
                                    font.family: Tokens.font.ui
                                    font.pixelSize: Tokens.size.label
                                    font.features: { "tnum": 1 }
                                }
                            }
                        }
                    }

                    // every GPU: its name and load, then its memory, temperature and power, or that it sleeps (and
                    // isn't woken to be read); what it can't tell is said rather than left blank
                    GlassCard {
                        Layout.fillWidth: true
                        visible: gpus.list.length > 0
                        implicitHeight: gfxCol.implicitHeight + 2 * Tokens.space.md
                        palette: pal

                        ColumnLayout {
                            id: gfxCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.md }
                            spacing: Tokens.space.md
                            Repeater {
                                model: gpus.list.length    // a count: the list is a new array every tick
                                ColumnLayout {
                                    id: card
                                    required property int index
                                    readonly property var gpu: gpus.list[index] ?? null
                                    readonly property real load: card.gpu && card.gpu.load !== null && !card.gpu.asleep ? card.gpu.load : 0
                                    Layout.fillWidth: true
                                    spacing: Tokens.space.xs
                                    visible: card.gpu !== null
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Tokens.space.sm
                                        Text {
                                            Layout.fillWidth: true
                                            text: card.gpu ? card.gpu.name : ""
                                            elide: Text.ElideRight
                                            color: card.gpu && card.gpu.asleep ? pal.fgDim : pal.fg
                                            font.family: Tokens.font.ui
                                            font.pixelSize: Tokens.size.label
                                            font.weight: Font.Medium
                                        }
                                        Text {
                                            text: card.gpu ? gpus.loadText(card.gpu) : ""
                                            color: !card.gpu || card.gpu.asleep || card.gpu.load === null ? pal.muted : root.heat(card.load, "tertiary")
                                            font.family: Tokens.font.ui
                                            font.weight: card.gpu && !card.gpu.asleep ? Font.Bold : Font.Normal
                                            font.pixelSize: Tokens.size.label
                                            font.features: { "tnum": 1 }
                                        }
                                    }
                                    Rectangle {     // its load, in the GPU meter's colours
                                        Layout.fillWidth: true
                                        implicitHeight: 4
                                        radius: 2
                                        color: C.alpha(pal.fg, 0.08)
                                        Rectangle {
                                            height: parent.height
                                            radius: 2
                                            visible: card.load > 0
                                            width: Math.max(height, parent.width * Math.min(1, card.load / 100))
                                            Behavior on width { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0; color: root.heat(card.load, "tertiary") }
                                                GradientStop { position: 1; color: root.heat(card.load, "primary") }
                                            }
                                        }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: card.gpu ? gpus.details(card.gpu) : ""
                                        wrapMode: Text.Wrap
                                        color: pal.muted
                                        font.family: Tokens.font.ui
                                        font.pixelSize: Tokens.size.caption
                                        font.features: { "tnum": 1 }
                                    }
                                }
                            }
                        }
                    }

                    // history: one tab per meter, its line in that meter's colours
                    GlassCard {
                        id: hist
                        Layout.fillWidth: true
                        implicitHeight: histCol.implicitHeight + 2 * Tokens.space.md
                        palette: pal
                        readonly property var stat: root.stats[root.tab]
                        readonly property var points: root.history[root.tab]
                        readonly property color lineA: root.heat(stat.value, stat.from)
                        readonly property color lineB: root.heat(stat.value, stat.to)
                        function stat3() {
                            const d = points;
                            if (!d.length) return "";
                            const lo = Math.min(...d), hi = Math.max(...d), avg = d.reduce((a, b) => a + b, 0) / d.length;
                            return "min " + Math.round(lo) + "  ·  avg " + Math.round(avg) + "  ·  peak " + Math.round(hi);
                        }

                        ColumnLayout {
                            id: histCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.md }
                            spacing: Tokens.space.sm
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Tokens.space.xs + 2
                                Repeater {
                                    model: root.statCount
                                    Chip {
                                        required property int index
                                        palette: pal
                                        interactive: true
                                        selected: root.tab === index
                                        size: 24
                                        icon: root.stats[index].icon
                                        text: root.stats[index].label
                                        tint: pal[root.stats[index].from]
                                        onClicked: root.tab = index
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: Math.round(hist.stat.value) + "%"
                                    color: hist.lineA
                                    font.family: Tokens.font.ui
                                    font.weight: Font.Bold
                                    font.pixelSize: Tokens.size.body
                                    font.features: { "tnum": 1 }
                                }
                            }
                            Canvas {
                                id: graph
                                Layout.fillWidth: true
                                implicitHeight: 84
                                readonly property var points: hist.points
                                readonly property color a: hist.lineA
                                readonly property color b: hist.lineB
                                onPointsChanged: requestPaint()
                                onAChanged: requestPaint()
                                onBChanged: requestPaint()
                                onWidthChanged: requestPaint()
                                onPaint: {
                                    const ctx = getContext("2d");
                                    ctx.reset();
                                    const d = points, n = root.samples;
                                    // faint quarter lines, so the height reads as a percentage
                                    ctx.strokeStyle = C.alpha(pal.fg, 0.06);
                                    ctx.lineWidth = 1;
                                    for (const q of [0.25, 0.5, 0.75]) {
                                        ctx.beginPath(); ctx.moveTo(0, Math.round(height * q) + 0.5); ctx.lineTo(width, Math.round(height * q) + 0.5); ctx.stroke();
                                    }
                                    if (d.length < 2) return;
                                    const x = i => width * (i + n - d.length) / (n - 1);
                                    const y = v => 2 + (height - 4) * (1 - Math.max(0, Math.min(100, v)) / 100);
                                    const along = ctx.createLinearGradient(0, 0, width, 0);
                                    along.addColorStop(0, C.alpha(a, 0.9));
                                    along.addColorStop(1, b);
                                    const fall = ctx.createLinearGradient(0, 0, 0, height);
                                    fall.addColorStop(0, C.alpha(C.mix(a, b, 0.5), 0.34));
                                    fall.addColorStop(1, C.alpha(C.mix(a, b, 0.5), 0));
                                    ctx.beginPath();
                                    ctx.moveTo(x(0), height);
                                    for (let i = 0; i < d.length; i++) ctx.lineTo(x(i), y(d[i]));
                                    ctx.lineTo(x(d.length - 1), height);
                                    ctx.closePath();
                                    ctx.fillStyle = fall;
                                    ctx.fill();
                                    ctx.beginPath();
                                    for (let i = 0; i < d.length; i++) i ? ctx.lineTo(x(i), y(d[i])) : ctx.moveTo(x(i), y(d[i]));
                                    ctx.lineWidth = 2;
                                    ctx.lineJoin = "round";
                                    ctx.strokeStyle = along;
                                    ctx.stroke();
                                    // now: a dot at the end of the line
                                    ctx.beginPath();
                                    ctx.arc(x(d.length - 1), y(d[d.length - 1]), 3, 0, 2 * Math.PI);
                                    ctx.fillStyle = b;
                                    ctx.fill();
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "last 3 minutes"
                                    color: pal.muted
                                    font.family: Tokens.font.ui
                                    font.pixelSize: Tokens.size.caption
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: hist.stat3()
                                    color: pal.muted
                                    font.family: Tokens.font.ui
                                    font.pixelSize: Tokens.size.caption
                                    font.features: { "tnum": 1 }
                                }
                            }

                            // what uses the most of it now
                            SectionHeader {
                                Layout.topMargin: Tokens.space.xs
                                palette: pal
                                text: root.tab === 1 ? "Most memory" : root.tab === 2 ? "Most GPU" : "Most CPU"
                            }
                            Repeater {
                                model: 3
                                RowLayout {
                                    id: proc
                                    required property int index
                                    readonly property var item: root.topProcs[index] ?? null
                                    Layout.fillWidth: true
                                    spacing: Tokens.space.sm
                                    opacity: item ? 1 : 0.35
                                    Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
                                    Text {
                                        Layout.preferredWidth: 150
                                        text: proc.item ? proc.item.name : "–"
                                        elide: Text.ElideRight
                                        color: pal.fg
                                        font.family: Tokens.font.ui
                                        font.pixelSize: Tokens.size.label
                                        font.weight: Font.Medium
                                    }
                                    Rectangle {     // its share, in the meter's colours
                                        Layout.fillWidth: true
                                        implicitHeight: 4
                                        radius: 2
                                        color: C.alpha(pal.fg, 0.08)
                                        Rectangle {
                                            height: parent.height
                                            radius: 2
                                            readonly property real share: !proc.item ? 0
                                                : root.tab === 1 ? Math.min(1, proc.item.value / Math.max(1, root.num(memTot) / 1073741824))
                                                : Math.min(1, proc.item.value / 100)
                                            width: Math.max(height, parent.width * share)
                                            Behavior on width { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0; color: hist.lineA }
                                                GradientStop { position: 1; color: hist.lineB }
                                            }
                                        }
                                    }
                                    Text {
                                        Layout.preferredWidth: 64
                                        horizontalAlignment: Text.AlignRight
                                        text: !proc.item ? "" : root.tab === 1 ? proc.item.value.toFixed(1) + " GB" : Math.round(proc.item.value) + "%"
                                        color: pal.fgDim
                                        font.family: Tokens.font.ui
                                        font.pixelSize: Tokens.size.label
                                        font.features: { "tnum": 1 }
                                    }
                                }
                            }
                        }
                    }
                }
            }

        }
    }
    // never shown (the popup is the shell's), but a panel applet draws nothing without one
    fullRepresentation: Item {}
}
