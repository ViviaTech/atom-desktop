import QtQml

// A stand-in for plasmashell's scripting API, to run Atom's plasmashell scripts (atom/js/*.js) in tests without
// Plasma: qml6 plasma.qml -- SCRIPT_FILE STATE_FILE. STATE: {screens: [[x, y, w, h]...], panels: [{id, type,
// screen, location, height, floating, lengthMode, config: {"Group/Sub": {key: value}}, widgets: [{id, type,
// config}]}]}. It runs the script against it and prints one JSON line: {printed: [...], state: STATE after,
// error}. Only what Atom's scripts use is here (tests/test_bar.py).
QtObject {
    function read(path) {
        const x = new XMLHttpRequest()
        x.open("GET", "file://" + path, false)
        x.send()
        return x.responseText
    }
    Component.onCompleted: {
        const args = Qt.application.arguments
        const script = read(args[args.length - 2])
        const state = JSON.parse(read(args[args.length - 1]))
        // (ids go up, also over the scripts of one test)
        let next = 1000
        for (const p of state.panels) for (const o of [p].concat(p.widgets || [])) next = Math.max(next, o.id + 1)
        const printed = []
        function configurable(o) {
            o.config = o.config || {}
            return {
                currentConfigGroup: [],
                readConfig(k) { const g = o.config[this.currentConfigGroup.join("/")] || {}; return g[k] === undefined ? "" : g[k] },
                writeConfig(k, v) { const n = this.currentConfigGroup.join("/"); (o.config[n] = o.config[n] || {})[k] = v },
                reloadConfig() { o.reloaded = (o.reloaded || 0) + 1 },
                // the current group's keys, and the names of the groups right under it ("" = the root)
                get configKeys() { return Object.keys(o.config[this.currentConfigGroup.join("/")] || {}) },
                get configGroups() {
                    const here = this.currentConfigGroup.join("/"), out = []
                    for (const n of Object.keys(o.config)) {
                        if (!n || (here && !n.startsWith(here + "/"))) continue
                        const sub = (here ? n.slice(here.length + 1) : n).split("/")[0]
                        if (sub && out.indexOf(sub) < 0) out.push(sub)
                    }
                    return out
                }
            }
        }
        function widget(w) {
            const api = configurable(w)
            Object.defineProperty(api, "id", { get: () => w.id })
            Object.defineProperty(api, "type", { get: () => w.type })
            Object.defineProperty(api, "globalShortcut", { get: () => w.shortcut || "", set: v => { w.shortcut = v } })
            api.remove = () => { for (const p of state.panels) p.widgets = p.widgets.filter(x => x !== w) }
            return api
        }
        function panel(p) {
            p.widgets = p.widgets || []
            const api = configurable(p)
            for (const k of ["id", "type"])
                Object.defineProperty(api, k, { get: () => p[k] })
            for (const k of ["screen", "location", "height", "floating", "floatingApplets", "lengthMode", "alignment", "hiding",
                             "opacity", "offset", "length", "minimumLength", "maximumLength"])
                Object.defineProperty(api, k, { get: () => p[k], set: v => { p[k] = v } })
            api.widgets = type => p.widgets.filter(w => !type || w.type === type).map(widget)
            api.addWidget = type => { const w = { id: next++, type: type }; p.widgets.push(w); return widget(w) }
            api.remove = () => { state.panels = state.panels.filter(x => x !== p) }
            return api
        }
        const env = {
            panels: () => state.panels.map(panel),
            panelById: id => { const p = state.panels.find(x => x.id === id); return p ? panel(p) : null },
            // (Plasma picks a new panel's screen and a free edge itself: here screen 0, the bottom)
            Panel: function (type) { const p = { id: next++, type: type || "org.kde.panel", screen: 0, location: "bottom", widgets: [] }; state.panels.push(p); return panel(p) },
            ConfigFile: function (base, group) {
                const file = typeof base === "string" ? base : base._file
                const prefix = typeof base === "string" ? [] : base._path
                const path = group ? prefix.concat([group]) : prefix.slice()
                return {
                    _file: file, _path: path,
                    get group() { return this._path[this._path.length - 1] || "" },
                    set group(g) { this._path = g ? [g] : [] },
                    readEntry(k) { const g = ((state.config || {})[file] || {})[this._path.join("/")] || {}; return g[k] === undefined ? "" : String(g[k]) }
                }
            },
            gridUnit: 18,
            locked: !!state.locked,
            languageId: "en",
            screenCount: state.screens.length,
            screenGeometry: i => { const s = state.screens[i] || state.screens[0]; return { x: s[0], y: s[1], width: s[2], height: s[3] } },
            print: s => printed.push(String(s))
        }
        let error = ""
        try {
            const names = Object.keys(env)
            new Function(...names, script)(...names.map(n => env[n]))
        } catch (e) {
            error = String(e)
        }
        console.log("SCRIPTING " + JSON.stringify({ printed: printed, state: state, error: error }))
        Qt.quit()
    }
}
