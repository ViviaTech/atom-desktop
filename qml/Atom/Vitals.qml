import QtQuick
import Rice

// How hard the machine works, for whoever draws it (the taskbar's system rings, the desktop's): the processor and the memory from
// KDE's sensors (Sensed.qml, the whole shell's), the graphics cards from Gpus.qml.
//
//   Vitals { id: vitals; running: shown; eager: popupOpen }
//     vitals.stats     [{ key: "cpu" | "mem" | "gpu", label, icon, value (%), from, to (the palette's names), sub }], the last one only
//                      where a GPU can tell its load: it's the busiest awake one's
//     vitals.loads     the three values, 0 for what isn't known; vitals.memory: how much there is (bytes)
//     vitals.gpus      each of them (Gpus.qml)
//     vitals.heat(v, base, pal)      the colour for so much: past 70 / 90 % the palette's warning ones
//
// The GPUs aren't ksystemstats': its NVIDIA reader keeps `nvidia-smi dmon` running, so a laptop's never sleeps. They're found once a
// session (bin/gpus.py find) and shared by everything in the shell (Shell.gpus) with what was read of each.
Item {
    id: vitals
    visible: false
    property bool running: true                 // somebody can see it: read them every 2.5 s (not at all while every screen is off)
    property bool eager: false                  // every second
    readonly property Gpus gpus: cards
    readonly property bool reading: running && !Shell.screensOff
    readonly property int me: Sensed.newcomer()
    readonly property int asks: !reading ? 0 : eager ? 2 : 1
    onAsksChanged: Sensed.ask(me, "machine", asks)
    Component.onDestruction: Sensed.ask(me, "machine", 0)
    // what they said last: while nobody can see this it stays as it is, though the sensors go on for others
    property var said: ({ cpu: 0, cpuTemp: 0, mem: 0, memUsed: 0, memTotal: 0 })
    Binding {
        target: vitals; property: "said"; when: vitals.reading; restoreMode: Binding.RestoreNone
        value: ({ cpu: vitals.num(Sensed.cpu), cpuTemp: vitals.num(Sensed.cpuTemp), mem: vitals.num(Sensed.mem),
                  memUsed: vitals.num(Sensed.memUsed), memTotal: vitals.num(Sensed.memTotal) })
    }
    function num(s) { const v = Number(s.value); return isFinite(v) ? v : 0 }

    RiceShell {
        id: sh
        onNewData: (source, data) => {
            if (source.indexOf("#smi") >= 0) cards.takeSmi(data["stdout"] ?? "")
            else if (source.indexOf("#gpus") >= 0) vitals.took(data["stdout"] ?? "")
        }
    }
    Gpus {
        id: cards
        found: Shell.gpus ? Shell.gpus.found : null
        memo: Shell.gpus ? Shell.gpus.memo : ({})
        running: vitals.reading
        interval: vitals.eager ? 1000 : 2500
        eager: vitals.eager
        // one fixed command line while the same GPUs are awake: a repeating name for RiceShell
        onSmi: argv => sh.connectSource(argv.map(a => sh.q(a)).join(" ") + " 2>/dev/null #smi")
        onLost: { if (Shell.gpus) Shell.gpus.asked = false; vitals.find() }
    }
    Component.onCompleted: {
        Sensed.ask(me, "machine", asks)
        if (!Shell.gpus) Shell.gpus = ({ found: null, memo: {}, asked: false })
        if (reading) find()
    }
    onReadingChanged: if (reading) find()
    function find() {
        const share = Shell.gpus
        if (!share || share.asked) return
        share.asked = true
        sh.connectSource('python3 "$HOME/.config/plasma-rice/bin/gpus.py" find #gpus')
    }
    function took(out) {
        let found = null
        try { found = JSON.parse(out) } catch (e) { console.warn("atom: bin/gpus.py find:", e) }
        Shell.gpus = ({ found: found && Array.isArray(found.gpus) ? found : { gpus: [], smi: null }, memo: {}, asked: true })
    }

    // a GPU's while they aren't known yet (most machines have one: no widening a moment after login)
    readonly property bool hasGpu: !cards.ready || cards.readable
    readonly property var loads: [said.cpu, said.mem, cards.load]
    readonly property real memory: said.memTotal
    readonly property var stats: [
        { key: "cpu", label: "CPU", icon: "memory", value: loads[0], from: "primary", to: "secondary",
          sub: said.cpuTemp ? Math.round(said.cpuTemp) + "°C" : "" },
        { key: "mem", label: "RAM", icon: "memory_alt", value: loads[1], from: "secondary", to: "tertiary",
          sub: (said.memUsed / 1073741824).toFixed(1) + " / " + Math.round(said.memTotal / 1073741824) + " GB" },
    ].concat(hasGpu ? [
        { key: "gpu", label: "GPU", icon: "stadia_controller", value: loads[2], from: "tertiary", to: "primary", sub: gpuSub() },
    ] : [])
    function gpuSub() {
        const b = cards.busiest
        if (!b) return cards.list.length && cards.list.every(e => e.asleep) ? "asleep" : ""
        const t = b.temp !== null ? Math.round(b.temp) + "°C" : ""
        return cards.list.length > 1 ? b.short + (t ? " · " + t : "") : t
    }
    function heat(v, base, pal) { return v >= 90 ? pal.bad : v >= 70 ? pal.warn : pal[base] }
}
