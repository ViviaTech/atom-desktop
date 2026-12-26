// Atom Settings — Root Frameless Window & Unified Spatial Focus Orchestrator.
// Matches studies/settings-final.html and guide/01-14 with explicit Apply + dirty navigation guard.
import QtQuick
import QtQuick.Window
import QtQuick.Shapes
import QtQuick.Effects
import org.kde.layershell as LayerShell
import Atom
import Atom.Native
import AtomSkin 1.0
import AtomSettingsBackend 1.0
import Rice
import "Nav.js" as Nav
import "doors.js" as Doors

Window {
    id: win

    title: "Atom Settings"
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint
    visible: true

    width: Math.min(1906, Screen.desktopAvailableWidth > 0 ? Screen.desktopAvailableWidth - 40 : 1906)
    height: Math.min(1100, Screen.desktopAvailableHeight > 0 ? Screen.desktopAvailableHeight - 40 : 1100)
    minimumWidth: 1080
    minimumHeight: 680

    readonly property bool isMaximizedOrFull: visibility === Window.Maximized || visibility === Window.FullScreen
    readonly property real winRadius: isMaximizedOrFull ? 0 : 26
    readonly property bool instantMode: Host.grabMode === true

    // Ensure Hubot Sans is loaded even if not installed system-wide
    FontLoader {
        id: hubotFontLoader
        source: Qt.resolvedUrl("../../plasmoids/com.viviatech.launcher/contents/fonts/HubotSans.ttf")
    }

    // Screen palette & Host.activeScreenName sync
    RicePalette {
        id: rootPal
        output: win.screen ? win.screen.name : ""
    }

    function syncScreenName() {
        const sname = win.screen ? win.screen.name : ""
        if (sname && Host.activeScreenName !== sname)
            Host.activeScreenName = sname
    }
    onScreenChanged: syncScreenName()

    // ======================== NAVIGATION & DIRTY STATE ========================
    property string currentGroupId: ""
    property string currentPageId: ""
    property string searchQuery: ""
    property string inputMode: "keys"       // "keys" | "pad" | "pointer"
    property bool focusReady: Host.grabMode === true
    property bool forceClosing: false

    // what it opens on first (StartView: no pages of its own), then Atom's group and KDE's
    readonly property var allGroups: [{ id: "start", name: "Start", pages: [] }].concat(Host.groups || [])
    readonly property bool atStart: currentGroupId === "start" && !inPage
    property bool fromStart: false          // the open page was opened from there: back leads there
    readonly property var currentGroupObj: {
        for (let i = 0; i < allGroups.length; i++)
            if (allGroups[i].id === currentGroupId) return allGroups[i]
        return allGroups.length > 0 ? allGroups[0] : null
    }
    readonly property var currentPageObj: {
        if (!currentPageId) return null
        const info = Host.pageInfo(currentPageId)
        if (info && info.id) return info
        for (let i = 0; i < allGroups.length; i++) {
            const ps = allGroups[i].pages || []
            for (let j = 0; j < ps.length; j++)
                if (ps[j].id === currentPageId) return ps[j]
        }
        return null
    }

    readonly property Item kcmSlot: inPage && !inSearch && pageViewLoader.item ? pageViewLoader.item.kcmSlotItem : null

    readonly property bool inSearch: searchQuery.trim().length > 0
    readonly property bool inPage: currentPageId.length > 0

    readonly property bool editablePage: {
        if (!inPage || inSearch) return false
        if (currentPageId === "kcm_kscreen") return true
        if (atomPage)
            return true
        if (currentPageObj && (currentPageObj.door || currentPageObj.ext))
            return false
        return currentPageId !== "atom_keys"        // (a key is KDE's at once)
    }

    readonly property bool atomPage: currentPageId === "atom_features" || currentPageId === "atom_battery"
        || currentPageId === "atom_pad" || currentPageId === "atom_place" || currentPageId.startsWith("atom_module_")

    readonly property bool isDirty: {
        if (!inPage) return false
        if (currentPageId === "kcm_kscreen") return DisplayBackend.dirty === true
        if (atomPage)
            return AtomBackend.dirty === true
        if (currentPageObj && (currentPageObj.door || currentPageObj.ext))
            return false
        return Host.needsSave === true
    }

    readonly property string activeViewKey: inSearch
        ? "search"
        : (inPage ? ("page:" + currentPageId + ":" + Host.subDepth) : ("home:" + currentGroupId))

    // Pending deferred action behind the "Unsaved changes" modal
    property var pendingNavAction: null
    property bool waitingKeepAfterUnsaved: false

    function guardDirty(actionFn) {
        if (typeof actionFn !== "function") return
        if (!isDirty) {
            actionFn()
            return
        }
        pendingNavAction = actionFn
        openModalMode("unsaved")
    }

    // Atom's own pages save through rice.py: `then` runs once everything is saved, never after a failure
    property var afterApply: null

    function applyCurrent(then) {
        if (!isDirty) return
        if (currentPageId === "kcm_kscreen") {
            DisplayBackend.applyChanges()
            Host.refreshValues("kcm_kscreen")
        } else if (atomPage) {
            afterApply = typeof then === "function" ? then : null
            AtomBackend.applyChanges()
        } else {
            Host.applyPage()
            Host.refreshValues(currentPageId)
            showToast("Changes applied", "check")
        }
    }

    function discardCurrent() {
        if (!isDirty) return
        if (currentPageId === "kcm_kscreen") {
            DisplayBackend.discardChanges()
        } else if (atomPage) {
            AtomBackend.discardChanges()
        } else {
            Host.discardPage()
        }
        showToast("Changes discarded", "undo")
    }

    function showToast(text, glyph) {
        toastPill.show(text, glyph || "info")
    }

    function requestQuit() {
        if (isDirty && !forceClosing) {
            guardDirty(() => {
                forceClosing = true
                Host.prepareQuit()
                Qt.quit()
            })
        } else {
            forceClosing = true
            Host.prepareQuit()
            Qt.quit()
        }
    }

    onClosing: close => {
        if (isDirty && !forceClosing) {
            close.accepted = false
            requestQuit()
        } else {
            Host.prepareQuit()
        }
    }

    // ======================== FOCUS CONTROLLER (`nav`) ========================
    readonly property Item winContent: winBox
    property var registeredMarks: []
    property var focusedTarget: null        // FocusMark or KDE KCM Item
    property var zoneLastKey: ({})
    property var viewMemKey: ({})
    property var viewScrollPos: ({})
    property string topFromKey: ""
    property string beforeSearchKey: ""
    property string beforeModalKey: ""
    property Item beforeModalItem: null     // the page's control that had it (KDE's have no key)
    property real lastPtrX: -9999
    property real lastPtrY: -9999

    // Pending search setting highlight after opening a page
    property var pendingSettingTarget: null

    property string lostFocusKey: ""

    function registerMark(mark) {
        if (!mark) return
        if (registeredMarks.indexOf(mark) < 0)
            registeredMarks.push(mark)
    }

    function restoreLostFocus() {
        if (focusedTarget || !lostFocusKey) return
        const k = lostFocusKey
        lostFocusKey = ""
        const m = markByKey(k)
        if (m) setFocusMark(m, { quiet: true, scroll: false })
    }

    function unregisterMark(mark) {
        const idx = registeredMarks.indexOf(mark)
        if (idx >= 0) registeredMarks.splice(idx, 1)
        if (focusedTarget === mark) {
            lostFocusKey = mark.fkey || ""
            focusedTarget = null
            if (lostFocusKey) Qt.callLater(restoreLostFocus)
        }
    }

    function setInput(mode) {
        if (inputMode !== mode)
            inputMode = mode
    }

    function targetZoneOf(t) {
        if (!t) return "rail"
        return t.isFocusMark ? t.zone : "main"
    }

    function targetKeyOf(t) {
        if (!t) return ""
        return t.isFocusMark ? t.fkey : ""
    }

    function targetActionOf(t) {
        if (!t) return "none"
        if (t.isFocusMark) return t.actionKind
        return Nav.actionKindOfKcm(t)
    }

    readonly property var focusedCaption: {
        const t = focusedTarget
        if (!t) return { tip: "", help: "" }
        if (t.isFocusMark) return { tip: t.tip || "", help: t.help || "" }
        const cap = Nav.harvestCaption(t)
        const own = Nav.takesAway(t) === "removes" ? Host.atomsOwn(Nav.rowNameOf(t)) : ""
        return own ? { tip: cap.tip, help: own } : cap
    }

    // for a screen reader: what the focus is on, and what became of it (switched, moved along)
    readonly property string spoken: {
        const t = focusedTarget
        if (!focusReady || !t || inputMode === "pointer" || typingField || typingInPage) return ""
        const kind = targetActionOf(t), on = t.isFocusMark ? t.isOn : t.checked === true, cap = focusedCaption
        const said = { tog: on ? "switch, on" : "switch, off", ruler: "slider, " + (t.isFocusMark ? t.valueText : Math.round((t.value ?? 0) * 100) / 100), field: "text field",
                       opt: on ? "chosen" : "", page: "page", group: "group", none: "" }[kind] ?? "button"
        return [cap.tip, cap.help === "On" || cap.help === "Off" ? "" : cap.help, said].filter(w => w).join(", ")
    }
    onSpokenChanged: if (spoken) Reader.say(winBox, spoken)

    function markByKey(key, allowFading) {
        if (!key) return null
        for (let i = 0; i < registeredMarks.length; i++) {
            const m = registeredMarks[i]
            if (!m || m.fkey !== key || !m.focusEnabled) continue
            if (allowFading ? (m.visible && m.width > 1 && m.height > 1) : Nav.isItemShowing(m, winBox))
                return m
        }
        return null
    }

    function activeCandidates(zoneFilter) {
        const out = []
        const inModal = modalSheet.open
        for (let i = 0; i < registeredMarks.length; i++) {
            const m = registeredMarks[i]
            if (!m || !m.focusEnabled) continue
            if (inModal && m.zone !== "modal") continue
            if (!inModal && m.zone === "modal") continue
            if (zoneFilter && m.zone !== zoneFilter) continue
            const visualItem = m.lensTarget || m
            if (!Nav.isItemShowing(visualItem, winBox)) continue
            out.push({
                target: m,
                item: visualItem,
                zone: m.zone,
                chosen: m.chosen === true,
                groupTag: m.groupTag || "",
                heroAct: m.heroAct === true,
                isKcm: false
            })
        }

        // Merge live KDE KCM focusables when in "main" on a KCM page
        if (!inModal && (!zoneFilter || zoneFilter === "main") && kcmSlot) {
            const kcmCands = Nav.collectKcmFocusables(kcmSlot, winBox)
            for (let j = 0; j < kcmCands.length; j++)
                out.push(kcmCands[j])
        }
        return out
    }

    function candidateFor(target) {
        if (!target) return null
        if (target.isFocusMark) {
            const visualItem = target.lensTarget || target
            return {
                target: target,
                item: visualItem,
                zone: target.zone,
                chosen: target.chosen === true,
                groupTag: target.groupTag || "",
                heroAct: target.heroAct === true,
                isKcm: false
            }
        }
        return {
            target: target,
            item: target,
            zone: "main",
            chosen: target.atomChosen === true,
            groupTag: target.atomGroupTag || "",
            heroAct: false,
            isKcm: true
        }
    }

    // Rail auto-settle timer (170ms group, 220ms page) for keyboard/pad navigation
    property var railSettleFn: null
    Timer {
        id: railSettleTimer
        repeat: false
        onTriggered: win.flushRailSettle()
    }

    function cancelRailSettle() {
        railSettleTimer.stop()
        railSettleFn = null
    }

    function flushRailSettle() {
        railSettleTimer.stop()
        const fn = railSettleFn
        railSettleFn = null
        if (typeof fn === "function") fn()
    }

    function setFocusMark(target, opts) {
        if (!target) return
        const o = opts || ({})
        const prev = focusedTarget
        if (prev && prev !== target) {
            const pk = targetKeyOf(prev)
            if (pk) zoneLastKey[targetZoneOf(prev)] = pk
        }
        focusedTarget = target
        const z = targetZoneOf(target)
        const k = targetKeyOf(target)
        if (k) {
            zoneLastKey[z] = k
            if (z === "main") viewMemKey[activeViewKey] = k
        }

        // The keys stay here, whatever the highlight is on: with the keyboard's focus, a button of KDE's takes Space and
        // Enter itself, a list the arrows, and their page scrolls with them. A field has them only while it's typed in.
        if (!target.isFocusMark) {
            takeKeys()
        } else if (target.fkey !== "t:search") {
            topBar.blurSearchInput()
            endTyping()
        }

        // Scroll reveal
        if (o.scroll !== false) {
            const revealTarget = o.head || (target.isFocusMark ? (target.lensTarget || target) : target)
            if (z === "main") revealMainItem(revealTarget, !!o.head)
            else if (z === "rail") railPanel.revealItem(revealTarget)
            else if (z === "modal") modalSheet.revealModalItem(revealTarget)
        }

        // Rail settle timer (keys/pad only; paused if page is dirty so arrowing doesn't spam modals)
        cancelRailSettle()
        if (!o.quiet && inputMode !== "pointer" && !modalSheet.open && z === "rail" && target.isFocusMark) {
            if (target.actionKind === "group") {
                const gid = target.fkey.slice(4)
                railSettleFn = () => {
                    if (focusedTarget === target && gid && gid !== currentGroupId)
                        doOpenGroup(gid)
                }
                if (instantMode) flushRailSettle()
                else { railSettleTimer.interval = 170; railSettleTimer.start() }
            } else if (target.actionKind === "page" && !isDirty) {
                const pid = target.fkey.slice(4)
                railSettleFn = () => {
                    if (focusedTarget === target && pid && pid !== currentPageId)
                        doOpenPage(pid, { stay: true })
                }
                if (instantMode) flushRailSettle()
                else { railSettleTimer.interval = 220; railSettleTimer.start() }
            }
        }
    }

    // The field on a page that is being typed in (controls/AtomField.qml), and the end of it
    property Item typingField: null
    function endTyping() {
        if (typingField) typingField.release()      // (a focus scope gives the keyboard back to the child that had it)
        takeKeys()
    }

    // The keys come here again, not to the control of a page that had them
    function takeKeys() {
        for (let i = 0; i < 12 && activeFocusItem && activeFocusItem !== keyScope && Nav.isAncestor(keyScope, activeFocusItem); i++)
            activeFocusItem.focus = false
        keyScope.forceActiveFocus()
    }

    // A field or a number box of a KDE page has the keys: a click or Enter starts it, Enter or Esc ends it
    readonly property bool typingInPage: !!kcmSlot && Nav.isAncestor(kcmSlot, activeFocusItem) && Nav.takesTyping(activeFocusItem)

    // A page of KDE's gives the focus to what's clicked, or to what it likes when it opens: with the highlight in the page
    // the keys come back here, and it goes along to a button that asks first
    onActiveFocusItemChanged: {
        const it = activeFocusItem
        if (!it || modalSheet.open || !kcmSlot || !Nav.isAncestor(kcmSlot, it) || Nav.takesTyping(it)) return
        Qt.callLater(() => {
            if (!it || win.activeFocusItem !== it || Nav.isRecording(it)) return
            if (Nav.asksFirst(it)) win.setFocusMark(it)
            else if (win.targetZoneOf(win.focusedTarget) === "main") win.takeKeys()
        })
    }

    // Real pointer move only (content scrolling under a stationary cursor never moves the lens)
    function pointerMovedOn(mark, wx, wy) {
        if (!mark || !mark.focusEnabled || typingField || typingInPage) return      // (a nudge of the mouse doesn't end the typing)
        if (modalSheet.open && mark.zone !== "modal") return
        if (!modalSheet.open && mark.zone === "modal") return
        if (Math.abs(wx - lastPtrX) < 1.5 && Math.abs(wy - lastPtrY) < 1.5) return
        lastPtrX = wx
        lastPtrY = wy
        setInput("pointer")
        if (focusedTarget !== mark)
            setFocusMark(mark, { scroll: false, quiet: true })
    }

    function pointerClicked(mark) {
        if (!mark || !mark.focusEnabled) return
        setInput("pointer")
        if (topBar.searchField.activeFocus && mark.fkey !== "t:search")
            topBar.blurSearchInput()
        setFocusMark(mark, { scroll: false, quiet: true })
        mark.activated("pointer")
    }

    function railActiveMark() {
        if (inPage) {
            const m = markByKey("r:p:" + currentPageId)
            if (m) return m
        } else {
            const g = markByKey("r:g:" + currentGroupId)
            if (g) return g
        }
        const cands = activeCandidates("rail")
        return cands.length > 0 ? cands[0].target : null
    }

    function entryTarget(zone) {
        if (zone === "rail") return railActiveMark()
        if (zone === "modal") {
            const pk = modalSheet.preferredFocusKey()
            const pm = pk ? markByKey(pk) : null
            if (pm) return pm
            const mc = activeCandidates("modal")
            return mc.length > 0 ? mc[0].target : null
        }
        // Main zone: remembered key for this view, else where the page starts (Nav.entry)
        const memKey = viewMemKey[activeViewKey]
        if (memKey) {
            const mm = markByKey(memKey)
            if (mm && mm.zone === "main") return mm
        }
        const start = Nav.entry(activeCandidates("main"), winBox)
        return start ? start.target : null
    }

    function moveFocus(dir) {
        const cur = focusedTarget
        if (!cur || !Nav.isItemShowing(cur.isFocusMark ? (cur.lensTarget || cur) : cur, winBox)) {
            const fallback = entryTarget(modalSheet.open ? "modal" : "rail")
            if (fallback) setFocusMark(fallback)
            return
        }

        const z = targetZoneOf(cur)
        const act = targetActionOf(cur)

        // Rulers step value on Left/Right
        if (act === "ruler" && (dir === "left" || dir === "right")) {
            if (cur.isFocusMark) {
                cur.nudged(dir === "right" ? 1 : -1)
                return
            }
            const was = cur.value
            if (dir === "right") cur.increase()
            else cur.decrease()
            if (cur.value !== was) cur.moved()
            return
        }

        // Spatial search inside current zone
        const curCand = candidateFor(cur)
        const sameZone = activeCandidates(z)
        const nextCand = Nav.best(curCand, sameZone, dir, winBox)
        if (nextCand) {
            setFocusMark(nextCand.target)
            return
        }

        if (z === "modal") return

        // Zone transitions
        if (dir === "left" && z === "main") {
            const r = railActiveMark()
            if (r) setFocusMark(r, { quiet: true })
            return
        }
        if (dir === "right" && z === "rail") {
            const all = activeCandidates("main")
            const m = entryTarget("main") || (all.length > 0 ? all[0].target : null)
            if (m) setFocusMark(m)
            return
        }
        if (dir === "down" && z === "main" && editablePage && isDirty) {
            const ap = markByKey("f:apply")
            if (ap) {
                setFocusMark(ap, { scroll: false })
                return
            }
        }
        if (dir === "up" && z === "footer") {
            const m = entryTarget("main")
            if (m) setFocusMark(m)
            return
        }
        if (dir === "left" && z === "footer") {
            const d = markByKey("f:discard")
            if (d && cur !== d) { setFocusMark(d, { scroll: false }); return }
            const r = railActiveMark()
            if (r) setFocusMark(r, { quiet: true })
            return
        }
        if (dir === "up" && z !== "top") {
            topFromKey = targetKeyOf(cur)
            const s = markByKey("t:search")
            if (s) setFocusMark(s, { scroll: false })
            return
        }
        if (dir === "down" && z === "top") {
            const backM = topFromKey ? markByKey(topFromKey) : null
            setFocusMark(backM || entryTarget("rail"), { quiet: true })
        }
    }

    function activateFocused(how) {
        const cur = focusedTarget
        if (!cur) return
        if (cur.isFocusMark) {
            cur.activated(how || inputMode)
            return
        }
        if (typingInPage) {
            takeKeys()
            return
        }
        askFirst(cur, () => pressKcm(cur))
    }

    // Live KDE KCM control activation
    function pressKcm(cur) {
        try {
            if (Nav.takesTyping(cur)) {
                cur.forceActiveFocus(Qt.TabFocusReason)
            } else if (typeof cur.atomActivate === "function") {
                cur.atomActivate()
            } else if (typeof cur.atomOpenPicker === "function") {
                cur.atomOpenPicker()
            } else if (typeof cur.click === "function") {
                cur.click()             // (animateClick only clicks a button at the left edge of its row: Qt 6.12)
            } else if (typeof cur.toggle === "function") {
                cur.toggle()
            } else if (typeof cur.clicked === "function") {
                cur.clicked()
            } else {
                cur.forceActiveFocus(Qt.TabFocusReason)
            }
        } catch (e) {
            console.warn("AtomSettings KCM activate error:", e)
        }
    }

    // What a page of KDE's removes or resets with one press asks first, with the highlight on keeping it, unless KDE asks
    // itself. `item`: the button, or a page's action ({ text, icon, index }); `then` does it.
    property var askedThen: null
    function askFirst(item, then) {
        const takes = Nav.asksFirst(item) ? Nav.takesAway(item) : ""
        const row = item.parent ? Nav.rowNameOf(item) : ""
        const own = takes === "removes" ? Host.atomsOwn(row) : ""
        const words = Nav.wordsOf(item)
        if (!takes || (!own && (/(…|\.\.\.)$/.test(words) || Host.asksItself()))) {
            then()
            return
        }
        askedThen = then
        const verb = takes === "resets" ? "Reset" : /^delete\b/i.test(words) ? "Delete" : "Remove"
        modalSheet.askTitle = row && words.indexOf(row) < 0 ? verb + " “" + row + "”?" : (words || verb + " this") + "?"
        modalSheet.askBody = (own ? own + "\n\n" : "") + (Host.waitsForApply
            ? "It may happen right away, before Apply, with no way back."
            : "It happens right away: this page has no Apply, and no way back.")
        modalSheet.askYes = own ? verb + " anyway" : verb
        modalSheet.askNo = modalSheet.askGlyph = ""
        openModalMode("ask")
    }
    // A question of one of Atom's own pages: { title, body, yes, no, glyph }, the highlight on "no"
    function askOwn(q, then) {
        askedThen = then
        modalSheet.askTitle = q.title
        modalSheet.askBody = q.body || ""
        modalSheet.askYes = q.yes
        modalSheet.askNo = q.no || ""
        modalSheet.askGlyph = q.glyph || ""
        openModalMode("ask")
    }

    // Section jump (Tab / Shift+Tab / LB / RB)
    function jumpSection(delta) {
        if (modalSheet.open) return
        if (!inPage && !inSearch) {
            if (allGroups.length === 0) return
            let idx = 0
            for (let i = 0; i < allGroups.length; i++)
                if (allGroups[i].id === currentGroupId) { idx = i; break }
            const nextG = allGroups[(idx + delta + allGroups.length) % allGroups.length]
            doOpenGroup(nextG.id)
            Qt.callLater(() => {
                const gm = markByKey("r:g:" + nextG.id)
                if (gm) setFocusMark(gm, { quiet: true })
            })
            return
        }

        // Collect unique sections in "main"
        const mainCands = activeCandidates("main")
        const secs = []
        const firstInSec = []
        for (let i = 0; i < mainCands.length; i++) {
            const c = mainCands[i]
            if (!c.target.isFocusMark || !c.target.sectionItem) continue
            const sec = c.target.sectionItem
            const si = secs.indexOf(sec)
            if (si < 0) {
                secs.push(sec)
                firstInSec.push(c.target)
            }
        }
        if (secs.length < 2) return
        let curSecIdx = -1
        if (focusedTarget && focusedTarget.isFocusMark && focusedTarget.sectionItem)
            curSecIdx = secs.indexOf(focusedTarget.sectionItem)
        const nextIdx = curSecIdx < 0
            ? (delta > 0 ? 0 : secs.length - 1)
            : Math.max(0, Math.min(secs.length - 1, curSecIdx + delta))
        if (nextIdx === curSecIdx) return
        setFocusMark(firstInSec[nextIdx], { head: secs[nextIdx] })
    }

    // Page step (PgUp / PgDn / LT / RT)
    function stepPage(delta) {
        if (modalSheet.open || !inPage || inSearch) return
        const g = currentGroupObj
        if (!g || !g.pages || g.pages.length < 2) return
        let idx = 0
        for (let i = 0; i < g.pages.length; i++)
            if (g.pages[i].id === currentPageId) { idx = i; break }
        const nextP = g.pages[(idx + delta + g.pages.length) % g.pages.length]
        const fromRail = targetZoneOf(focusedTarget) === "rail"
        requestOpenPage(nextP.id, { stay: fromRail })
    }

    // Back / Escape
    function goBack() {
        if (modalSheet.open) {
            modalSheet.cancelCurrent()
            return
        }
        if (topBar.searchField.activeFocus || inSearch) {
            clearSearch(true)
            return
        }
        if (typingInPage) {
            takeKeys()
            return
        }
        const z = targetZoneOf(focusedTarget)
        if (z === "top") {
            const backM = topFromKey ? markByKey(topFromKey) : null
            setFocusMark(backM || entryTarget("rail"), { quiet: true })
            return
        }
        if (z === "footer") {
            const m = entryTarget("main")
            if (m) { setFocusMark(m); return }
        }
        if (inPage && Host.subDepth > 0) {
            Host.popSubPage()
            Qt.callLater(() => {
                const m = entryTarget("main")
                if (m) setFocusMark(m)
            })
            return
        }
        if (z === "main" && inPage) {
            const r = railActiveMark()
            if (r) { setFocusMark(r, { quiet: true }); return }
        }
        if (inPage) {
            requestGoHome()
            return
        }
        if (z === "main") {
            const r = railActiveMark()
            if (r) { setFocusMark(r, { quiet: true }); return }
        }
        requestQuit()
    }

    // ======================== NAVIGATION ACTIONS ========================
    function requestOpenGroup(gid, how) {
        if (!gid) return
        guardDirty(() => {
            doOpenGroup(gid)
            if (how !== "pointer") {
                Qt.callLater(() => {
                    const e = entryTarget("main")
                    if (e) setFocusMark(e)
                })
            } else {
                Qt.callLater(() => {
                    const gm = markByKey("r:g:" + gid)
                    if (gm) setFocusMark(gm, { quiet: true, scroll: false })
                })
            }
        })
    }

    function doOpenGroup(gid) {
        if (currentGroupId === gid && !inPage && !inSearch) return
        saveCurrentScroll()
        if (inPage) Host.unloadPage()
        currentGroupId = gid
        currentPageId = ""
        searchQuery = ""
        topBar.clearSearchInput()
        triggerMainTransition()
    }

    function requestOpenPage(pid, opts) {
        if (!pid) return
        const o = opts || ({})
        if (pid === currentPageId && !inSearch && !o.force) return
        guardDirty(() => doOpenPage(pid, o))
    }

    function doOpenPage(pid, opts) {
        const o = opts || ({})
        saveCurrentScroll()
        const info = Host.pageInfo(pid)
        let targetGroup = (info && info.group) ? info.group : ""
        if (!targetGroup) {
            for (let i = 0; i < allGroups.length; i++) {
                const ps = allGroups[i].pages || []
                for (let j = 0; j < ps.length; j++) {
                    if (ps[j].id === pid) { targetGroup = allGroups[i].id; break }
                }
                if (targetGroup) break
            }
        }
        if (!inPage) fromStart = currentGroupId === "start"
        if (targetGroup) currentGroupId = targetGroup
        Host.pageOpened(pid)

        if (inSearch) {
            searchQuery = ""
            topBar.clearSearchInput()
        }

        currentPageId = pid

        // Load backend for the page
        if (pid === "kcm_kscreen") {
            Host.unloadPage()
            DisplayBackend.reload()
        } else if (pid.startsWith("atom_")) {
            Host.unloadPage()
            AtomBackend.reload()
        } else if (info && info.ext) {
            Host.unloadPage()
        } else {
            Host.loadPage(pid)
        }

        triggerMainTransition()

        pageFocusTimer.stayInRail = !!o.stay
        pageFocusTimer.targetPid = pid
        pageFocusTimer.tries = 0
        pageFocusTimer.restart()
    }

    Timer {
        id: pageFocusTimer
        interval: 60
        property bool stayInRail: false
        property string targetPid: ""
        property int tries: 0           // a page of Atom's has its rows once its values are read: the rail waits for them
        onTriggered: {
            if (tries > 0 && (win.currentPageId !== targetPid || modalSheet.open || win.targetKeyOf(win.focusedTarget) !== "r:p:" + targetPid))
                return                  // (the person moved on)
            if (win.pendingSettingTarget) {
                const st = win.pendingSettingTarget
                win.pendingSettingTarget = null
                const targetMark = st.settingKey ? win.markByKey(st.settingKey) : null
                if (targetMark) {
                    win.setFocusMark(targetMark)
                    win.showToast(st.label || "", "tune")
                    return
                }
            }
            if (stayInRail) {
                const rm = win.markByKey("r:p:" + targetPid)
                if (rm) { win.setFocusMark(rm, { quiet: true }); return }
            }
            const m = win.entryTarget("main")
            if (m) win.setFocusMark(m)
            else {
                const rm = win.markByKey("r:p:" + targetPid)
                if (rm && tries === 0) win.setFocusMark(rm, { quiet: true })
                if (++tries < 25) restart()
            }
        }
    }

    function requestOpenSetting(settingObj) {
        if (!settingObj || !settingObj.pageId) return
        guardDirty(() => {
            pendingSettingTarget = settingObj
            if (settingObj.pageId === "kcm_kscreen" && typeof settingObj.sectionIndex === "number" && settingObj.sectionIndex >= 0)
                DisplayBackend.setSelectedIndex(settingObj.sectionIndex)
            doOpenPage(settingObj.pageId, { stay: false })
        })
    }

    function requestGoHome() {
        guardDirty(() => {
            saveCurrentScroll()
            if (inPage) Host.unloadPage()
            const back = fromStart ? viewMemKey["home:start"] || "" : "", g = fromStart ? "start" : currentGroupId
            fromStart = false
            currentGroupId = g
            currentPageId = ""
            searchQuery = ""
            topBar.clearSearchInput()
            triggerMainTransition()
            Qt.callLater(() => {
                // (both sides are still fading in)
                const gm = (back && inputMode !== "pointer" ? markByKey(back, true) : null) || markByKey("r:g:" + g, true)
                if (gm) setFocusMark(gm, { quiet: true })
            })
        })
    }

    // ======================== SEARCH ========================
    function startSearch(initialChar) {
        if (modalSheet.open) return
        if (!inSearch)
            beforeSearchKey = targetKeyOf(focusedTarget)
        setFocusMark(topBar.searchMark, { scroll: false, quiet: true })
        topBar.focusSearchInput(initialChar || "")
        if (initialChar && initialChar.length > 0)
            searchQuery = topBar.searchField.text
        if (inputMode === "pad")
            showToast("The on-screen keyboard comes up", "keyboard")
    }

    function clearSearch(refocus) {
        topBar.clearSearchInput()
        searchQuery = ""
        keyScope.forceActiveFocus()
        if (refocus) {
            Qt.callLater(() => {
                const b = beforeSearchKey ? markByKey(beforeSearchKey) : null
                setFocusMark(b || entryTarget("rail"), { quiet: true })
            })
        }
    }

    // ======================== MODAL & PICKER BRIDGE ========================
    property var pickerBridgeTarget: null
    property var pickerCustomCallback: null

    Timer {
        id: modalFocusTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (!modalSheet.open) return
            win.takeKeys()
            const pk = modalSheet.preferredFocusKey()
            const t = (pk ? win.markByKey(pk, true) : null) || win.entryTarget("modal")
            if (t) win.setFocusMark(t, { quiet: true, scroll: true })
            focusLens.sync(true)
        }
    }

    function openModalMode(modeName) {
        if (!modalSheet.open) {
            beforeModalKey = targetKeyOf(focusedTarget)
            beforeModalItem = focusedTarget && !focusedTarget.isFocusMark ? focusedTarget : null
        }
        modalSheet.mode = modeName
        modalSheet.open = true
        takeKeys()
        Qt.callLater(() => {
            const pk = modalSheet.preferredFocusKey()
            const t = (pk ? markByKey(pk, true) : null) || entryTarget("modal")
            if (t) setFocusMark(t, { quiet: true })
        })
        modalFocusTimer.restart()
    }

    function closeModalAndRestore() {
        modalSheet.open = false
        modalSheet.mode = ""
        pickerBridgeTarget = null
        pickerCustomCallback = null
        Qt.callLater(() => {
            const was = beforeModalItem && Nav.isItemShowing(beforeModalItem, winBox) ? beforeModalItem : null
            const back = beforeModalKey ? markByKey(beforeModalKey) : was
            setFocusMark(back || entryTarget(inPage ? "main" : "rail"), { quiet: true, scroll: false })
        })
    }

    function openCustomPicker(title, options, currentIdx, callback) {
        pickerBridgeTarget = null
        pickerCustomCallback = callback
        modalSheet.pickerTitle = title || "Choose"
        modalSheet.pickerOptions = options || []
        modalSheet.pickerCurrentIndex = currentIdx          // (-1: a list of things to do, none of them chosen)
        openModalMode("picker")
    }

    Connections {
        target: PickerBridge
        function onPickerRequested(title, options, currentIndex, targetObject) {
            win.pickerBridgeTarget = targetObject
            win.pickerCustomCallback = null
            modalSheet.pickerTitle = title || "Choose"
            modalSheet.pickerOptions = options || []
            modalSheet.pickerCurrentIndex = currentIndex >= 0 ? currentIndex : 0
            win.openModalMode("picker")
        }
    }

    property var identifyLabelsByConnector: ({})
    property bool identifyOverlayActive: false

    Timer {
        id: identifyOverlayTimer
        interval: 2500
        repeat: false
        onTriggered: win.identifyOverlayActive = false
    }

    Instantiator {
        active: win.identifyOverlayActive && !win.instantMode
        model: Qt.application.screens
        delegate: Window {
            id: idWin
            required property var modelData
            readonly property string connName: modelData ? modelData.name : ""
            readonly property var info: win.identifyLabelsByConnector[connName] || null

            screen: modelData
            x: modelData ? modelData.virtualX : 0
            y: modelData ? modelData.virtualY : 0
            onScreenChanged: if (modelData && screen?.name !== modelData.name) screen = modelData
            width: Math.max(240, idCard.implicitWidth + 32)
            height: Math.max(96, idCard.implicitHeight + 24)
            transientParent: null
            color: "transparent"
            flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
            visible: !!modelData

            LayerShell.Window.scope: "utility"
            LayerShell.Window.layer: LayerShell.Window.LayerOverlay
            LayerShell.Window.anchors: LayerShell.Window.AnchorBottom
            LayerShell.Window.margins: ({ left: 0, top: 0, right: 0, bottom: 72 })
            LayerShell.Window.exclusionZone: -1
            LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
            LayerShell.Window.activateOnShow: false
            LayerShell.Window.wantsToBeOnActiveScreen: false
            InputMask { window: idWin; shapes: [] }

            Rectangle {
                id: idCard
                anchors.centerIn: parent
                implicitWidth: Math.max(220, idCol.implicitWidth + 48)
                implicitHeight: idCol.implicitHeight + 30
                width: implicitWidth
                height: implicitHeight
                radius: 18
                color: C.alpha(Skin.surfaceLowest ?? "#12131a", 0.90)
                border.width: 1.5
                border.color: (idWin.info && idWin.info.primary)
                    ? (Skin.primary ?? "#7aa2f7")
                    : (Skin.ink ?? "#e6e8f0")

                Column {
                    id: idCol
                    anchors.centerIn: parent
                    spacing: 4

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 10

                        Text {
                            text: (idWin.info && idWin.info.label) ? idWin.info.label : idWin.connName
                            color: Skin.ink ?? "#e6e8f0"
                            font.family: Skin.wideFont || "Hubot Sans"
                            font.pixelSize: 28
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wdth": 108, "wght": 600 })
                        }

                        Rectangle {
                            visible: !!(idWin.info && idWin.info.primary)
                            anchors.verticalCenter: parent.verticalCenter
                            height: 24
                            width: mainBadgeTxt.implicitWidth + 16
                            radius: 12
                            color: Skin.primary ?? "#7aa2f7"
                            Text {
                                id: mainBadgeTxt
                                anchors.centerIn: parent
                                text: "main"
                                color: Skin.primaryInk ?? "#111218"
                                font.family: Skin.uiFont || "Inter"
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: {
                            const m = (idWin.info && idWin.info.model) ? idWin.info.model : ""
                            const c = idWin.connName
                            if (m && c && m !== c) return m + " · " + c
                            return m || c
                        }
                        color: Skin.ink2 ?? "#a9b1d6"
                        font.family: Skin.uiFont || "Inter"
                        font.pixelSize: 14
                    }
                }
            }
        }
    }

    Connections {
        target: DisplayBackend
        function onIdentifyRequested(labels) {
            const byConn = ({})
            const list = labels || []
            for (let i = 0; i < list.length; i++) {
                const l = list[i]
                if (l && l.connector) byConn[l.connector] = l
            }
            win.identifyLabelsByConnector = byConn
            win.identifyOverlayActive = true
            identifyOverlayTimer.restart()
        }
        function onPendingRevertChanged() {
            if (DisplayBackend.pendingRevert) {
                win.openModalMode("keepDisplay")
            } else if (modalSheet.open && modalSheet.mode === "keepDisplay") {
                const pending = win.waitingKeepAfterUnsaved ? win.pendingNavAction : null
                win.waitingKeepAfterUnsaved = false
                win.pendingNavAction = null
                win.closeModalAndRestore()
                if (typeof pending === "function")
                    Qt.callLater(pending)
            }
        }
    }

    Connections {
        target: AtomBackend
        function onApplied() {
            if (AtomBackend.dirty) {        // (changed again while it was saving)
                if (win.afterApply) AtomBackend.applyChanges()
                return
            }
            const then = win.afterApply
            win.afterApply = null
            win.showToast("Changes applied", "check")
            Host.refreshValues("atom_features")         // (what the rail says of them)
            if (then) Qt.callLater(then)
        }
        function onApplyFailed(message) {
            win.afterApply = null
            modalSheet.failedReason = message
            win.openModalMode("failed")
        }
    }

    // Another change of Atom's (a wallpaper being put on) has the settings: say so instead of seeming dead
    Timer {
        interval: 1500
        running: AtomBackend.busy
        onTriggered: win.showToast("Waiting for another change to finish", "hourglass_empty")
    }

    Connections {
        target: Host
        function onToastRequested(text, glyph) {
            win.showToast(text, glyph)
        }
        // A later launch (bin/settings-route: "Configure…" buttons, the Control Center, kcmshell6 calls) hands
        // its page here; the Apply guard still asks about unsaved changes, and --args reload an open page
        function onOpenRequested(pid, query) {
            if (pid) {
                win.requestOpenPage(pid, { stay: false, force: Host.hasArgsFor(pid) })
            } else if (query) {
                win.guardDirty(() => {
                    win.startSearch("")
                    topBar.searchField.text = query
                    win.searchQuery = query
                })
            }
        }
    }

    // ======================== MAIN SCROLLING & CALM VIEW MOTION ========================
    property bool scrollLocked: false
    property real mainScrollTarget: 0
    Spring {
        id: mainScrollSpring
        to: win.mainScrollTarget
        stiffness: 15
        enabled: !win.instantMode
        onValueChanged: {
            if (moving) mainFlick.contentY = value
        }
    }

    function stopMainScrollSpring() {
        mainScrollSpring.jump(mainFlick.contentY)
    }

    function saveCurrentScroll() {
        viewScrollPos[activeViewKey] = mainFlick.contentY
    }

    // A list or gallery inside a page of KDE's scrolls for itself: with the highlight, as the page does
    NumberAnimation { id: innerScroll; property: "contentY"; duration: Tokens.ms(220); easing.type: Easing.OutCubic }
    function revealInside(item) {
        for (let p = item.parent; p && p !== mainFlick; p = p.parent) {
            if (p.contentY === undefined || !p.contentItem || p.contentHeight <= p.height) continue
            const y = item.mapToItem(p.contentItem, 0, 0).y
            const first = p.originY || 0
            const seen = Math.max(y + item.height + 16 - p.height, Math.min(y - 16, p.contentY))
            innerScroll.stop()
            innerScroll.target = p
            innerScroll.to = Math.max(first, Math.min(first + p.contentHeight - p.height, seen))
            innerScroll.start()
            return
        }
    }

    function revealMainItem(item, snapHeader) {
        if (!item || !mainFlick) return
        revealInside(item)
        const pt = item.mapToItem(mainFlick.contentItem, 0, 0)
        const top = pt.y
        const h = item.height
        const viewH = mainFlick.height
        const margin = 120
        let target = null
        if (snapHeader)
            target = top - 14
        else if (top - margin < mainFlick.contentY)
            target = top - margin
        else if (top + h + margin > mainFlick.contentY + viewH)
            target = top + h + margin - viewH
        if (target === null) return
        if (target < 240 && (snapHeader || top + h <= viewH)) target = 0      // (near the top: the top, if it's seen from there)
        const maxY = Math.max(0, mainFlick.contentHeight - viewH)
        target = Math.max(0, Math.min(maxY, target))
        if (instantMode) {
            mainFlick.contentY = target
            mainScrollSpring.jump(target)
        } else {
            if (!mainScrollSpring.moving)
                mainScrollSpring.jump(mainFlick.contentY)
            mainScrollTarget = target
        }
    }

    property real mainViewOpacity: 1.0
    property real mainViewRise: 0.0

    function triggerMainTransition() {
        scrollLocked = false
        stopMainScrollSpring()
        const restored = inSearch ? 0 : Number(viewScrollPos[activeViewKey] || 0)
        mainFlick.contentY = restored
        mainScrollSpring.jump(restored)
        if (!instantMode) {
            mainViewOpacity = 0.0
            mainViewRise = 10.0
            mainInAnim.restart()
        } else {
            mainViewOpacity = 1.0
            mainViewRise = 0.0
        }
    }

    ParallelAnimation {
        id: mainInAnim
        NumberAnimation { target: win; property: "mainViewOpacity"; from: 0.0; to: 1.0; duration: Tokens.ms(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
        NumberAnimation { target: win; property: "mainViewRise"; from: 10.0; to: 0.0; duration: Tokens.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
    }

    // ======================== GAMEPAD (Atom.Native) ========================
    // what's behind the Customize page's door, for the search
    readonly property var customizeDoors: Doors.customize(AtomBackend.features)
    onCustomizeDoorsChanged: Host.setDoors("atom_customize", customizeDoors)

    Component.onCompleted: {
        Host.setDoors("atom_customize", customizeDoors)
        Reader.watch(winBox)
        PickerBridge.hostActive = true
        syncScreenName()

        // Initialize group / page / search from Host startup args
        const startGroup = Host.initialGroup || "start"
        currentGroupId = startGroup

        if (Host.initialPage && Host.initialPage.length > 0) {
            doOpenPage(Host.initialPage, { stay: false })
        } else if (Host.initialSearch && Host.initialSearch.length > 0) {
            searchQuery = Host.initialSearch
            topBar.searchField.text = Host.initialSearch
        }

        if (!instantMode) {
            winBox.scale = 0.97
            winBox.opacity = 0.0
            winInAnim.restart()
            focusReadyTimer.start()
        } else {
            winBox.scale = 1.0
            winBox.opacity = 1.0
            focusReady = true
        }

        Qt.callLater(() => {
            if (!inPage) {
                const startMark = (atStart ? entryTarget("main") : null) || markByKey("r:g:" + currentGroupId) || entryTarget("rail")
                if (startMark) setFocusMark(startMark, { quiet: true, scroll: false })
            }
            keyScope.forceActiveFocus()
        })
    }

    Component.onDestruction: {
        PickerBridge.hostActive = false
        Gamepad.active = false
    }

    Binding {
        target: Gamepad
        property: "active"
        value: win.active
    }

    Connections {
        target: Gamepad
        function onInUseChanged() {
            if (Gamepad.inUse)
                win.setInput("pad")
        }
        function onButton(name) {
            win.setInput("pad")
            win.flushRailSettle()
            if (name === "north") {
                win.startSearch("")
            } else if (name === "west") {
                if (win.editablePage && win.isDirty && !modalSheet.open)
                    win.applyCurrent()
            } else if (name === "l1") {
                win.jumpSection(-1)
            } else if (name === "r1") {
                win.jumpSection(1)
            } else if (name === "l2" || name === "lt") {
                win.stepPage(-1)
            } else if (name === "r2" || name === "rt") {
                win.stepPage(1)
            }
        }
    }

    // Window entrance animation (520ms calm scale 0.97 -> 1 + opacity)
    ParallelAnimation {
        id: winInAnim
        NumberAnimation { target: winBox; property: "opacity"; from: 0.0; to: 1.0; duration: Tokens.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
        NumberAnimation { target: winBox; property: "scale"; from: 0.97; to: 1.0; duration: Tokens.ms(520); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
    }

    Timer {
        id: focusReadyTimer
        interval: 560
        onTriggered: win.focusReady = true
    }

    // Global Ctrl+S shortcut for Apply when dirty
    Shortcut {
        sequences: [StandardKey.Save]
        onActivated: {
            if (win.editablePage && win.isDirty && !modalSheet.open)
                win.applyCurrent()
        }
    }

    // ======================== WINDOW VISUAL ROOT ========================
    FocusScope {
        id: keyScope
        anchors.fill: parent
        focus: true

        Keys.onPressed: event => {
            if (topBar.searchField.activeFocus) return

            // Respect KCM focus handover when an interactive KDE control owns this key
            const activeItem = win.activeFocusItem
            if (activeItem && activeItem !== keyScope && activeItem !== topBar.searchField
                && Nav.controlOwnsKey(activeItem, event.key, event.modifiers, event.text)) {
                return
            }

            if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                return

            const k = event.key
            const isNavKey = (k === Qt.Key_Up || k === Qt.Key_Down || k === Qt.Key_Left || k === Qt.Key_Right
                           || k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space
                           || k === Qt.Key_Escape || k === Qt.Key_Tab || k === Qt.Key_Backtab
                           || k === Qt.Key_PageUp || k === Qt.Key_PageDown || k === Qt.Key_Slash)

            if (isNavKey) {
                event.accepted = true
                if (!Gamepad.inUse) win.setInput("keys")
                if (k !== Qt.Key_Up && k !== Qt.Key_Down)
                    win.flushRailSettle()

                if (k === Qt.Key_Up) win.moveFocus("up")
                else if (k === Qt.Key_Down) win.moveFocus("down")
                else if (k === Qt.Key_Left) win.moveFocus("left")
                else if (k === Qt.Key_Right) win.moveFocus("right")
                else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) win.activateFocused(win.inputMode)
                else if (k === Qt.Key_Escape) win.goBack()
                else if (k === Qt.Key_Tab) win.jumpSection((event.modifiers & Qt.ShiftModifier) ? -1 : 1)
                else if (k === Qt.Key_Backtab) win.jumpSection(-1)
                else if (k === Qt.Key_PageDown) win.stepPage(1)
                else if (k === Qt.Key_PageUp) win.stepPage(-1)
                else if (k === Qt.Key_Slash) win.startSearch("")
                return
            }

            // Typing any printable character anywhere starts Search immediately
            // (Backspace and Delete have a "text" of their own too, a control character)
            if (!modalSheet.open && event.text && event.text.length === 1 && /[^\s\x00-\x1f\x7f]/.test(event.text)) {
                event.accepted = true
                win.setInput("keys")
                win.flushRailSettle()
                win.startSearch(event.text)
            }
        }

        Item {
            id: winBox
            anchors.fill: parent

            // 1. Rounded backdrop (MultiEffect mask ONLY on static backdrop, zero full-window FBO)
            Rectangle {
                id: backdropMask
                anchors.fill: parent
                radius: win.winRadius
                visible: false
                layer.enabled: true
            }

            Item {
                id: backdropWrap
                anchors.fill: parent
                layer.enabled: win.winRadius > 0
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: backdropMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                Backdrop {
                    anchors.fill: parent
                    window: win
                    pal: rootPal
                    veil: 0
                    part: "windows"         // (Atom Settings is one of the windows: their material on its screen)
                }
            }

            // 2. TopBar (x=34, right=22, y=22, h=44)
            TopBar {
                id: topBar
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    leftMargin: 34
                    rightMargin: 22
                    topMargin: 22
                }
                z: 10
                hostWindow: win
                nav: win
                searchText: win.searchQuery
                searchTyping: searchField.activeFocus
                startMode: win.atStart
                instantMotion: win.instantMode
                onSearchStarted: {
                    if (!win.inSearch)
                        win.beforeSearchKey = win.targetKeyOf(win.focusedTarget)
                    win.setFocusMark(topBar.searchMark, { scroll: false, quiet: true })
                }
                onSearchEdited: txt => {
                    win.searchQuery = txt
                    win.triggerMainTransition()
                }
                onSearchSubmitted: how => {
                    topBar.blurSearchInput()
                    keyScope.forceActiveFocus()
                    if (win.inSearch) {
                        const first = win.entryTarget("main")
                        if (first) {
                            win.setFocusMark(first)
                            if (how === "enter")
                                win.activateFocused("keys")
                        }
                    } else {
                        const back = win.beforeSearchKey ? win.markByKey(win.beforeSearchKey) : null
                        win.setFocusMark(back || win.entryTarget("rail"), { quiet: true })
                    }
                }
                onSearchCleared: win.clearSearch(true)
                onCloseRequested: win.requestQuit()
            }

            // 3. Left Rail (x=26, y=94, w=420, bottom=74)
            Rail {
                id: railPanel
                anchors {
                    left: parent.left
                    top: parent.top
                    bottom: parent.bottom
                    leftMargin: 26
                    topMargin: 94
                    bottomMargin: 74
                }
                width: 420
                z: 4
                nav: win
                groups: win.allGroups
                currentGroupId: win.currentGroupId
                currentPageId: win.currentPageId
                inPageMode: win.inPage
                instantMotion: win.instantMode
            }

            // 4. Main Content Area (x=482, right=46, y=94, bottom=74)
            Flickable {
                id: mainFlick
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    bottom: parent.bottom
                    leftMargin: 482
                    rightMargin: 46
                    topMargin: 94
                    bottomMargin: 74
                }
                z: 3
                clip: true
                interactive: !win.scrollLocked
                contentWidth: width
                contentHeight: mainContentWrap.implicitHeight + 24
                boundsBehavior: Flickable.StopAtBounds
                onDraggingChanged: if (dragging) win.stopMainScrollSpring()

                WheelHandler {
                    onWheel: win.stopMainScrollSpring()
                }

                Item {
                    id: mainContentWrap
                    width: mainFlick.width - 8
                    implicitHeight: win.inSearch
                        ? searchViewLoader.implicitHeight
                        : (win.inPage ? pageViewLoader.implicitHeight : homeViewLoader.implicitHeight)
                    opacity: win.mainViewOpacity
                    transform: Translate { y: win.mainViewRise }

                    Loader {
                        id: homeViewLoader
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                        }
                        active: !win.inSearch && !win.inPage
                        visible: active
                        sourceComponent: win.currentGroupId === "start" ? startC : homeC
                        Component { id: startC; StartView { nav: win } }
                        Component { id: homeC; HomeView { nav: win; groupData: win.currentGroupObj } }
                    }

                    Loader {
                        id: searchViewLoader
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                        }
                        active: win.inSearch
                        visible: active
                        sourceComponent: SearchView {
                            nav: win
                            query: win.searchQuery
                        }
                    }

                    Loader {
                        id: pageViewLoader
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                        }
                        active: !win.inSearch && win.inPage
                        visible: active
                        sourceComponent: PageView {
                            nav: win
                            pageData: win.currentPageObj
                            viewportHeight: mainFlick.height
                        }
                    }
                }
            }

            // 5. FooterBar (bottom, height=66)
            FooterBar {
                id: footerBar
                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                }
                z: 10
                nav: win
                captionTip: win.focusedCaption.tip
                captionHelp: win.focusedCaption.help
                editablePage: win.editablePage
                isDirty: win.isDirty
                inputMode: win.inputMode
                modalOpen: modalSheet.open
                modalIsKeep: modalSheet.mode === "keepDisplay"
                typingActive: topBar.searchField.activeFocus || win.typingField !== null || win.typingInPage
                keysListening: win.currentPageId === "atom_keys" && AtomKeys.catching.length > 0
                searchTyping: topBar.searchField.activeFocus
                focusZone: win.targetZoneOf(win.focusedTarget)
                focusAction: win.targetActionOf(win.focusedTarget)
                inPage: win.inPage
                inSearch: win.inSearch
                hasMultipleSections: win.inPage && (win.currentPageId === "kcm_kscreen" || win.atomPage)
                onApplyClicked: win.applyCurrent()
                onDiscardClicked: win.discardCurrent()
            }

            // 6. ModalSheet (z=50)
            ModalSheet {
                id: modalSheet
                anchors.fill: parent
                nav: win
                instantMotion: win.instantMode
                unsavedPageName: win.currentPageObj ? (win.currentPageObj.name || "this page") : "this page"
                keepSummary: DisplayBackend.revertSummary || ""
                keepSeconds: Number(DisplayBackend.revertSeconds ?? 15)

                onUnsavedCancel: {
                    win.pendingNavAction = null
                    win.waitingKeepAfterUnsaved = false
                    win.closeModalAndRestore()
                }
                onUnsavedDiscard: {
                    const fn = win.pendingNavAction
                    win.pendingNavAction = null
                    win.waitingKeepAfterUnsaved = false
                    win.discardCurrent()
                    win.closeModalAndRestore()
                    if (typeof fn === "function") Qt.callLater(fn)
                }
                onUnsavedApply: {
                    const fn = win.pendingNavAction
                    if (win.currentPageId === "kcm_kscreen") {
                        win.waitingKeepAfterUnsaved = true
                        win.applyCurrent()
                        if (!DisplayBackend.pendingRevert) {
                            win.waitingKeepAfterUnsaved = false
                            win.pendingNavAction = null
                            win.closeModalAndRestore()
                            if (typeof fn === "function") Qt.callLater(fn)
                        }
                    } else if (win.atomPage) {
                        win.pendingNavAction = null
                        win.closeModalAndRestore()
                        win.applyCurrent(fn)
                    } else {
                        win.pendingNavAction = null
                        win.applyCurrent()
                        win.closeModalAndRestore()
                        if (typeof fn === "function") Qt.callLater(fn)
                    }
                }

                onFailedDismissed: win.closeModalAndRestore()

                onAskKept: {
                    win.askedThen = null
                    win.closeModalAndRestore()
                }
                onAskAgreed: {
                    const fn = win.askedThen
                    win.askedThen = null
                    win.beforeModalItem = null          // (it goes with what it removes)
                    win.closeModalAndRestore()
                    if (typeof fn === "function") fn()
                }

                onKeepConfirmed: {
                    DisplayBackend.keepChanges()
                    win.showToast("Display settings kept", "check")
                }
                onKeepReverted: {
                    win.waitingKeepAfterUnsaved = false
                    win.pendingNavAction = null
                    DisplayBackend.revertChanges()
                    win.showToast("Back as it was", "undo")
                }

                onPickerChosen: idx => {
                    const bridgeTarget = win.pickerBridgeTarget
                    const cb = win.pickerCustomCallback
                    win.closeModalAndRestore()
                    if (bridgeTarget)
                        PickerBridge.completePicker(bridgeTarget, idx)
                    else if (typeof cb === "function")
                        cb(idx)
                }
                onPickerDismissed: {
                    const bridgeTarget = win.pickerBridgeTarget
                    win.closeModalAndRestore()
                    if (bridgeTarget)
                        PickerBridge.completePicker(bridgeTarget, -1)
                }
            }

            // 7. ToastPill (z=55)
            ToastPill {
                id: toastPill
                anchors {
                    horizontalCenter: parent.horizontalCenter
                    bottom: parent.bottom
                    bottomMargin: 82
                }
            }

            // 8. Unified Focus Lens (z=60, click-through)
            FocusLens {
                id: focusLens
                anchors.fill: parent
                hostRoot: winBox
                focusTarget: win.focusedTarget
                active: win.focusReady && win.active
                instant: win.instantMode
                topClip: 84
                bottomClip: 64
            }

            // 9. Subtle window resize edge strips (active only when not maximized/fullscreen)
            Item {
                id: resizeEdges
                anchors.fill: parent
                visible: !win.isMaximizedOrFull
                z: 65

                readonly property int edgeSize: 6
                readonly property int cornerSize: 14

                MouseArea { anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: resizeEdges.cornerSize; rightMargin: resizeEdges.cornerSize } height: resizeEdges.edgeSize; cursorShape: Qt.SizeVerCursor; onPressed: win.startSystemResize(Qt.TopEdge) }
                MouseArea { anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: resizeEdges.cornerSize; rightMargin: resizeEdges.cornerSize } height: resizeEdges.edgeSize; cursorShape: Qt.SizeVerCursor; onPressed: win.startSystemResize(Qt.BottomEdge) }
                MouseArea { anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: resizeEdges.cornerSize; bottomMargin: resizeEdges.cornerSize } width: resizeEdges.edgeSize; cursorShape: Qt.SizeHorCursor; onPressed: win.startSystemResize(Qt.LeftEdge) }
                MouseArea { anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: resizeEdges.cornerSize; bottomMargin: resizeEdges.cornerSize } width: resizeEdges.edgeSize; cursorShape: Qt.SizeHorCursor; onPressed: win.startSystemResize(Qt.RightEdge) }

                MouseArea { anchors { left: parent.left; top: parent.top } width: resizeEdges.cornerSize; height: resizeEdges.cornerSize; cursorShape: Qt.SizeFDiagCursor; onPressed: win.startSystemResize(Qt.TopEdge | Qt.LeftEdge) }
                MouseArea { anchors { right: parent.right; top: parent.top } width: resizeEdges.cornerSize; height: resizeEdges.cornerSize; cursorShape: Qt.SizeBDiagCursor; onPressed: win.startSystemResize(Qt.TopEdge | Qt.RightEdge) }
                MouseArea { anchors { left: parent.left; bottom: parent.bottom } width: resizeEdges.cornerSize; height: resizeEdges.cornerSize; cursorShape: Qt.SizeBDiagCursor; onPressed: win.startSystemResize(Qt.BottomEdge | Qt.LeftEdge) }
                MouseArea { anchors { right: parent.right; bottom: parent.bottom } width: resizeEdges.cornerSize; height: resizeEdges.cornerSize; cursorShape: Qt.SizeFDiagCursor; onPressed: win.startSystemResize(Qt.BottomEdge | Qt.RightEdge) }
            }

            // 10. Obsidian 1.5px rim gradient (primary 55% -> tertiary 30% @60% -> rim, CurveRenderer)
            Shape {
                anchors.fill: parent
                z: 70
                enabled: false
                visible: win.winRadius > 0 && width > 4 && height > 4
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: "transparent"
                    strokeWidth: 1.5
                    strokeColor: Skin.rim ?? Qt.rgba(1, 1, 1, 0.14)
                    strokeGradient: LinearGradient {
                        x1: 0
                        y1: 0
                        x2: winBox.width * 0.34
                        y2: winBox.height
                        GradientStop { position: 0.0; color: C.alpha(Skin.primary ?? "#7aa2f7", 0.55) }
                        GradientStop { position: 0.6; color: C.alpha(Skin.tertiary ?? "#bb9af7", 0.30) }
                        GradientStop { position: 1.0; color: Skin.rim ?? Qt.rgba(1, 1, 1, 0.11) }
                    }
                    PathRectangle {
                        x: 0.75
                        y: 0.75
                        width: Math.max(0, winBox.width - 1.5)
                        height: Math.max(0, winBox.height - 1.5)
                        radius: Math.max(0, win.winRadius - 0.75)
                    }
                }
            }
        }
    }
}
