pragma Singleton
import QtQuick
import org.kde.notificationmanager as NM
import org.kde.plasma.private.clipboard as Clip
import Rice
import "news.js" as News
import "switches/dnd/quiet.js" as Quiet

// The notifications' memory, for the whole shell: the history (every notification still around, newest first) grouped by
// app, the file copies and other jobs under way, and which apps have news you haven't seen: an app's notifications count
// as seen once its window has the focus, or once you've opened one of them in the panel. The status island draws the
// unseen ones as beads and its panel lists them all (panels/parts/NewsList.qml). Holding a Notifications model also keeps
// plasmashell the session's notification server (the stock tray's notifications applet is gone), and it
// keeps Klipper running (below).
QtObject {
    id: n

    property NM.Notifications history: NM.Notifications {
        showNotifications: true
        showJobs: false
        showExpired: true
        showDismissed: true
        groupMode: NM.Notifications.GroupDisabled
        sortMode: NM.Notifications.SortByDate
        sortOrder: Qt.DescendingOrder
        onRowsInserted: (parent, first, last) => { for (let r = first; r <= last; r++) n.hear(r) }
        onCountChanged: n.schedule()
        onDataChanged: n.schedule()
        onModelReset: n.schedule()
    }
    // The jobs: a copy stays here until it's done, whatever became of its card; one that failed until it's put away
    property NM.Notifications jobs: NM.Notifications {
        showNotifications: false
        showJobs: true
        showExpired: false
        showDismissed: true
        groupMode: NM.Notifications.GroupDisabled
        sortMode: NM.Notifications.SortByDate
        sortOrder: Qt.DescendingOrder
        onCountChanged: Qt.callLater(n.hearJobs)
        onDataChanged: Qt.callLater(n.hearJobs)
    }

    // Do Not Disturb: yours (the control center), one an app asks for (a presentation, a shared screen), or two screens
    // showing the same. Plasma leaves it to the shell to say so: it's what the cards go by, and what apps are told.
    property NM.Settings settings: NM.Settings {}
    // How long a card shows, where the app doesn't say (Customize > Panels > Notifications)
    readonly property int showMs: 1000 * ((Tokens.chosen.value || {})["notices.stay"] || 6)
    property int quietTick: 0                   // (yours ends by itself: looked at again then)
    readonly property bool quiet: {
        void quietTick
        return Quiet.on(settings.notificationsInhibitedUntil, new Date()) || settings.notificationsInhibitedByApplication
            || (settings.inhibitNotificationsWhenScreensMirrored && settings.screensMirrored)
    }
    onQuietChanged: { NM.Server.inhibited = quiet; if (Shell.debug) console.warn("ATOM quiet", quiet) }
    property Timer quietEnds: Timer {
        readonly property var until: n.settings.notificationsInhibitedUntil
        running: n.quiet && Quiet.on(until, new Date())
        repeat: true                            // (a day at most: longer than a timer can count)
        interval: running ? Math.max(1000, Math.min(86400000, until - new Date() + 500)) : 1000
        onTriggered: n.quietTick++
    }

    // Klipper (the clipboard's history, Meta+V) lives as long as something holds its model: with the stock
    // tray (and its clipboard applet) gone, this is it
    property Clip.HistoryModel clipboard: Clip.HistoryModel {}

    // app key -> when it was last seen (ms)
    property var seen: ({})
    // The list as it shows, newest app first (news.js groups): an app { gid, key, name, icon, entry, unread, items: [...] },
    // or, where one was just cleared, { gid, key, cleared }. An item: { id, entry, app, appIcon, icon, summary, body, created,
    // hasDefault, canReply, replyLabel, replyHint, actions: [{ name, label }] }
    property var groups: []
    property var info: ({})                     // gid -> its group
    property ListModel order: ListModel {}      // { gid }, in place: a list drawn from it keeps its rows
    readonly property var apps: groups.filter(g => !g.cleared)
    readonly property var unseen: apps.filter(g => g.unread > 0)
    property ListModel unseenOrder: ListModel {}        // { gid }, in place, for the island's icons
    onUnseenChanged: News.sync(unseenOrder, unseen.map(g => g.gid), "gid")
    readonly property int unreadTotal: unseen.reduce((s, g) => s + g.unread, 0)
    // anything to open the panel for
    readonly property bool any: groups.length > 0 || jobs.count > 0

    function role(r, name) { return history.data(history.index(r, 0), NM.Notifications[name + "Role"]) }
    function keyOf(entry, app) { return News.key(entry, app) }
    function schedule() { Qt.callLater(scan) }
    function scan() {
        const rows = []
        for (let r = 0; r < history.count; r++) {
            if (role(r, "Type") !== NM.Notifications.NotificationType) continue
            const names = role(r, "ActionNames") || [], labels = role(r, "ActionLabels") || [], actions = []
            for (let i = 0; i < names.length; i++) actions.push({ name: names[i], label: labels[i] || names[i] })
            const created = role(r, "Created")
            rows.push({ id: role(r, "Id"), entry: role(r, "DesktopEntry") || "", app: role(r, "ApplicationName") || "",
                        appIcon: role(r, "ApplicationIconName") || "", icon: role(r, "IconName") || "",
                        summary: role(r, "Summary") || "", body: role(r, "Body") || "", created: created ? created.getTime() : 0,
                        hasDefault: role(r, "HasDefaultAction") === true, canReply: role(r, "HasReplyAction") === true,
                        replyLabel: role(r, "ReplyActionLabel") || "", replyHint: role(r, "ReplyPlaceholderText") || "", actions: actions })
        }
        const gs = News.groups(rows, seen, held), by = {}
        for (const g of gs) by[g.gid] = g
        info = by
        groups = gs
        News.sync(order, gs.map(g => g.gid), "gid")
    }
    // does this app name (a window's app id, a tray icon's id...) belong to the group? Loose on purpose:
    // "slack" is "com.slack.Slack"'s, "discord" Discord's
    function matches(g, name) {
        const a = String(name || "").toLowerCase()
        if (a.length < 3) return false
        return a === g.key || a.indexOf(g.key) >= 0 || g.key.indexOf(a) >= 0 || a === String(g.name).toLowerCase()
    }
    // how many unseen for an app known by any of these names
    function unreadFor(names) {
        let n = 0
        for (const g of unseen)
            if ((names || []).some(a => matches(g, a))) n += g.unread
        return n
    }
    function markSeen(key) {
        if (!key) return
        const next = Object.assign({}, seen)
        next[key] = Date.now()
        seen = next
        scan()
    }

    // ------------------------------------------------------------------ what can be done with one, by its id
    function rowOf(id) {
        for (let r = 0; r < history.count; r++) if (role(r, "Id") === id) return history.index(r, 0)
        return null
    }
    function on(id, what, fn) {
        const idx = rowOf(id)
        if (Shell.debug) console.warn("ATOM news", what, idx ? "" : "(gone)")
        if (idx) fn(idx)
    }
    function dismiss(id) { on(id, "dismiss", idx => history.close(idx)) }
    // (the message goes as its button is pressed, as on a card)
    function invoke(id, name) { on(id, "press " + name, idx => { history.invokeAction(idx, name, NM.Notifications.Close) }) }
    function reply(id, text) {
        const next = Object.assign({}, drafts)
        delete next[id]
        drafts = next
        on(id, "reply", idx => history.reply(idx, text, NM.Notifications.Close))
    }
    // its app: at what the message is about where it says so, else its window, else a new one
    function openApp(item) {
        if (item.hasDefault) { on(item.id, "open", idx => history.invokeDefaultAction(idx, NM.Notifications.Close)); return }
        if (Shell.debug) { console.warn("ATOM news open app", item.entry || item.app); return }
        if (!Windows.summon(0, [item.entry, item.app])) launcher.exec("news", ["kstart", "--application", item.entry])
    }
    function canOpen(item) { const _ = Windows.tasks.count; return item.hasDefault || item.entry !== "" || Windows.windowOf(0, [item.app]) >= 0 }
    property RiceShell launcher: RiceShell {}
    // what's typed as an answer and not sent (id -> text): still there when the panel comes back
    property var drafts: ({})

    // A card's time is up: it goes from the screen and stays in the list. Plasma's own `expire` also takes its buttons away
    // (the app is told that nobody answers), so one that has any is only marked, and still answers from the list.
    function putAway(model, idx) {
        const has = r => model.data(idx, NM.Notifications[r + "Role"])
        if (has("Type") === NM.Notifications.JobType) { model.close(idx); return }
        if (!has("HasDefaultAction") && !has("HasReplyAction") && !(has("ActionNames") || []).length) { model.expire(idx); return }
        model.stopTimeout(idx)
        model.setData(idx, true, NM.Notifications.ExpiredRole)
    }

    // ------------------------------------------------------------------ clearing, with a way back
    // What's cleared leaves the list at once and is only closed five seconds later: until then `undo` brings it back
    // exactly as it was, order and what's new included (Plasma's history hasn't changed).
    readonly property int undoMs: 5000
    property var held: []                       // [{ key ("": everything), ids: { id: true }, until }]
    readonly property bool allHeld: held.some(h => h.key === "")
    function clearApp(key) { hold(key, g => g.key === key) }
    function clearAll() { hold("", g => true) }
    function hold(key, which) {
        const ids = {}
        for (const g of apps) if (which(g)) for (const i of g.items) ids[i.id] = true
        // (clearing it all takes along what was cleared a moment ago)
        for (const h of held) if (key === "" || h.key === key) Object.assign(ids, h.ids)
        held = held.filter(h => key !== "" && h.key !== key).concat([{ key: key, ids: ids, until: Date.now() + undoMs }])
        if (Shell.debug) console.warn("ATOM news clear", key || "all", Object.keys(ids).length)
        lapse.next()
        scan()
    }
    function undo(key) {
        held = held.filter(h => h.key !== key)
        if (Shell.debug) console.warn("ATOM news undo", key || "all")
        lapse.next()
        scan()
    }
    property Timer lapse: Timer {
        function next() {
            stop()
            if (!n.held.length) return
            interval = Math.max(1, Math.min(...n.held.map(h => h.until)) - Date.now())
            start()
        }
        onTriggered: {
            const now = Date.now() + 5, due = n.held.filter(h => h.until <= now)
            const ids = Object.assign({}, ...due.map(h => h.ids))
            for (let r = n.history.count - 1; r >= 0; r--) if (ids[n.role(r, "Id")]) n.history.close(n.history.index(r, 0))
            if (due.some(h => h.key === ""))
                for (let r = n.jobs.count - 1; r >= 0; r--) { const i = n.jobs.index(r, 0); if (n.over(n.jobs.data(i, NM.Notifications.JobStateRole))) n.jobs.close(i) }
            n.held = n.held.filter(h => h.until > now)
            if (Shell.debug) console.warn("ATOM news cleared for good", Object.keys(ids).length)
            next()
            n.scan()
        }
    }

    // ------------------------------------------------------------------ what's heard (Customize > Sounds; atom/sounds.py plays it)
    property double heard: 0                    // when the last one was
    property var jobsKnown: ({})
    readonly property bool sounds: (Tokens.chosen.value || {})["sounds.on"] !== false       // (KDE's own switch for all of them: kdekeys.py's mirror)
    function hear(r) {
        if (!sounds) return
        const created = role(r, "Created"), app = role(r, "DesktopEntry"), rc = role(r, "NotifyRcName"), hints = role(r, "Hints") || {}
        // (a row can come back into the list: only one that's new is heard)
        if (role(r, "Type") !== NM.Notifications.NotificationType || !created || Date.now() - created.getTime() > 3000) return
        const critical = role(r, "Urgency") === NM.Notifications.CriticalUrgency
        const which = News.sound({ low: role(r, "Urgency") === NM.Notifications.LowUrgency, hints: hints,
                                   silenced: quiet && !(critical && settings.criticalPopupsInDoNotDisturbMode)
                                             || settings.popupBlacklistedApplications.indexOf(app) >= 0 || settings.popupBlacklistedServices.indexOf(rc) >= 0 },
                                 Date.now() - heard)
        if (!which || which === "ours" && !Prefs.get("sounds.notice")) return
        heard = Date.now()
        if (which === "own") { const ix = history.index(r, 0); Shell.act("news", "sound of its own", () => history.playSoundHint(ix)) }
        else play(["notice", rc || "", hints["x-kde-eventId"] || ""])
    }
    function hearJobs() {
        const all = []
        for (let r = 0; r < jobs.count; r++) {
            const ix = jobs.index(r, 0), at = jobs.data(ix, NM.Notifications.CreatedRole)
            all.push({ id: jobs.data(ix, NM.Notifications.IdRole), over: over(jobs.data(ix, NM.Notifications.JobStateRole)),
                       failed: jobs.data(ix, NM.Notifications.JobErrorRole) > 0, created: at ? at.getTime() : Date.now() })
        }
        if (News.finished(all, jobsKnown, Date.now()).length && !quiet && sounds && Prefs.get("sounds.done")) play(["done"])
    }
    function play(which) { Shell.act("news", "sound " + which[0], () => launcher.exec("sound", ["python3", launcher.home + "/.config/plasma-rice/rice.py", "sound", "now"].concat(which))) }

    // ------------------------------------------------------------------ jobs
    function over(state) { return state === NM.Notifications.JobStateStopped }
    function paused(state) { return state === NM.Notifications.JobStateSuspended }
    // what a job says, from its row (`m`: a delegate's model): news.js job
    function jobText(m) {
        const d = m.jobDetails, url = d ? String(d.destUrl) || String(d.effectiveDestUrl) : ""
        if (!d) return News.job({ title: m.summary || m.applicationName })
        return News.job({ title: m.summary || m.applicationName, name: News.last(d.descriptionUrl), dest: News.place(url, m.body),
                          bytes: d.processedBytes, bytesAll: d.totalBytes, files: d.processedFiles || d.processedItems, filesAll: d.totalFiles || d.totalItems,
                          speed: d.speed, paused: paused(m.jobState), over: over(m.jobState), error: m.jobError ? News.plain(m.body) || "It didn't finish." : "" })
    }
    function jobAct(model, idx, what) {
        if (Shell.debug) console.warn("ATOM news job", what)
        if (what === "pause") model.suspendJob(idx)
        else if (what === "resume") model.resumeJob(idx)
        else if (what === "stop") model.killJob(idx)
        else model.close(idx)
    }

    // its window has the focus: its news has been seen
    property Connections focus: Connections {
        target: Windows
        function onActiveAppChanged() {
            const a = Windows.activeApp
            if (!a) return
            for (const g of n.unseen)
                if (n.matches(g, a))
                    n.markSeen(g.key)
        }
    }
    Component.onCompleted: { NM.Server.inhibited = quiet; schedule() }
}
