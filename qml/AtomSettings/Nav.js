.pragma library
.import "skin/AtomParts/Words.js" as Words

// Spatial focus navigation, scoring (exact formula from studies/settings-final.html),
// KDE KCM focusable collection, key handover detection, and caption harvesting.

function boxIn(item, rootItem) {
    if (!item || !rootItem) return null
    const p = item.mapToItem(rootItem, 0, 0)
    const w = Math.max(0, item.width)
    const h = Math.max(0, item.height)
    return {
        x: p.x,
        y: p.y,
        edgeLeft: p.x,
        edgeTop: p.y,
        edgeRight: p.x + w,
        edgeBottom: p.y + h,
        w: w,
        h: h,
        cx: p.x + w / 2,
        cy: p.y + h / 2
    }
}

function overlapX(a, b) {
    return Math.min(a.edgeRight, b.edgeRight) - Math.max(a.edgeLeft, b.edgeLeft)
}

function overlapY(a, b) {
    return Math.min(a.edgeBottom, b.edgeBottom) - Math.max(a.edgeTop, b.edgeTop)
}

function isAncestor(anc, node) {
    let p = node ? node.parent : null
    while (p) {
        if (p === anc) return true
        p = p.parent
    }
    return false
}

function isItemShowing(item, stopAt) {
    if (!item || item.width <= 1 || item.height <= 1) return false
    let cur = item
    while (cur && cur !== stopAt) {
        if (!cur.visible || cur.opacity <= 0.01) return false
        cur = cur.parent
    }
    return true
}

// Spatial candidate selection matching settings-final.html §5:
//   Vertical:   gap + max(0, -overlapX) * 0.5 + |dcx| * 0.08 - (chosen in another set ? 25 : 0)
//   Horizontal: gap + |dcy| * 0.6  (requires overlapY > 2)
function best(curCand, candidates, dir, rootItem) {
    if (!curCand || !curCand.item || !rootItem) return null
    const r = boxIn(curCand.item, rootItem)
    if (!r || r.w <= 0 || r.h <= 0) return null

    const vertical = (dir === "up" || dir === "down")
    const curItem = curCand.item
    const curGroup = curCand.groupTag || ""
    const curParent = curItem.parent

    let winner = null
    let bestScore = Infinity
    // left from a button inside a card: the card's other buttons, then the card itself
    let holder = null
    if (dir === "left") {
        for (let i = 0; i < candidates.length; i++) {
            const it = candidates[i] ? candidates[i].item : null
            if (it && isAncestor(it, curItem) && (!holder || isAncestor(holder.item, it))) holder = candidates[i]
        }
    }

    for (let i = 0; i < candidates.length; i++) {
        const cand = candidates[i]
        if (!cand || !cand.item) continue
        const el = cand.item
        if (el === curItem || isAncestor(el, curItem)) continue
        if (holder && !isAncestor(holder.item, el)) continue
        const own = isAncestor(curItem, el)             // (right from a card of a gallery: its own buttons first)
        if (own && dir !== "right") continue
        const c = boxIn(el, rootItem)
        if (!c || c.w <= 1 || c.h <= 1) continue

        if (dir === "down" && !(c.edgeTop >= r.cy - 1)) continue
        if (dir === "up" && !(c.edgeBottom <= r.cy + 1)) continue
        if (dir === "right" && !(c.cx > r.cx + 4 && c.edgeLeft > r.edgeLeft + 2)) continue
        if (dir === "left" && !(c.cx < r.cx - 4 && c.edgeRight < r.edgeRight - 2)) continue

        if (vertical) {
            if (cand.heroAct && overlapX(r, c) <= 2) continue
            const gap = Math.max(0, dir === "down" ? (c.edgeTop - r.edgeBottom) : (r.edgeTop - c.edgeBottom))
            const ox = overlapX(r, c)
            const diffSet = curGroup ? (cand.groupTag !== curGroup) : (el.parent !== curParent)
            const chosenBonus = (cand.chosen && diffSet) ? 25 : 0
            const score = gap + Math.max(0, -ox) * 0.5 + Math.abs(c.cx - r.cx) * 0.08 - chosenBonus
            if (score < bestScore) {
                bestScore = score
                winner = cand
            }
        } else {
            if (overlapY(r, c) <= 2) continue
            const gap = Math.max(0, dir === "right" ? (c.edgeLeft - r.edgeRight) : (r.edgeLeft - c.edgeRight))
            const score = gap + Math.abs(c.cy - r.cy) * 0.6 - (own ? 1000 - (c.edgeLeft - r.edgeLeft) * 0.01 : 0)      // (its first one)
            if (score < bestScore) {
                bestScore = score
                winner = cand
            }
        }
    }
    return winner || holder
}

function typeNameOf(item) {
    try {
        return String(item || "")
    } catch (e) {
        return ""
    }
}

function isContainerNotLeaf(item, name) {
    if (!item) return true
    if (item.atomKcmTarget === true) return false
    // Interactive leaves that may also contain sub-items
    if (name.indexOf("ComboBox") >= 0) return item.atomIsChipMode === true
    if (name.indexOf("SpinBox") >= 0 || name.indexOf("Slider") >= 0 || name.indexOf("Dial") >= 0) return false
    if (name.indexOf("TextField") >= 0 || name.indexOf("TextArea") >= 0 || name.indexOf("TextInput") >= 0 || name.indexOf("TextEdit") >= 0) return false
    if (name.indexOf("CheckBox") >= 0 || name.indexOf("Switch") >= 0 || name.indexOf("RadioButton") >= 0) return false
    if (name.indexOf("Button") >= 0 || name.indexOf("Delegate") >= 0 || name.indexOf("KeySequence") >= 0) return false
    // Pure layout/scroll containers
    if (name.indexOf("ScrollView") >= 0 || name.indexOf("Flickable") >= 0 || name.indexOf("ListView") >= 0 || name.indexOf("GridView") >= 0) return true
    if (name.indexOf("Page") >= 0 || name.indexOf("KCM") >= 0 || name.indexOf("Form") >= 0 || name.indexOf("Pane") >= 0 || name.indexOf("Frame") >= 0) return true
    if (name.indexOf("FocusScope") >= 0 || name.indexOf("StackView") >= 0 || name.indexOf("SwipeView") >= 0) return true
    return false
}

function isContextualHelp(item, name) {
    if (name.indexOf("ContextualHelpButton") >= 0) return true
    if (item && typeof item.toolTipText === "string" && typeof item.toolTipVisible === "boolean") return true
    return false
}

// The row of a question's answers a control is in (the skin's FormGroup), or null
function rowOf(item) {
    for (let p = item.parent, up = 0; p && up < 6; p = p.parent, up++)
        if (p.entryRow === true) return p
    return null
}


// The gallery of KDE's (pointers, icons, sounds...) an item is a card of, or null: Enter picks a card, its own buttons are
// inside it
function galleryOf(item) {
    const view = item.clicked !== undefined && item.parent ? item.parent.parent : null
    return view && view.cellWidth !== undefined && view.currentItem !== undefined ? view : null
}

// A row of one of KDE's lists that a click does something with. KDE gives the keyboard to the list, not to its rows, so
// they say nothing of it themselves; one that isn't for clicking has its hover off. Its own buttons are inside it
function isListRow(item) {
    if (item.clicked === undefined || item.down === undefined || item.hoverEnabled !== true) return false
    for (let p = item.parent, up = 0; p && up < 4; p = p.parent, up++)
        if (p.currentIndex !== undefined && p.contentY !== undefined && p.highlightFollowsCurrentItem !== undefined)
            return p.cellWidth === undefined
    return false
}

// Collect live interactive focus targets inside a hosted KDE KCM
function collectKcmFocusables(kcmRoot, winRoot) {
    const out = []
    if (!kcmRoot || !winRoot) return out

    const winW = winRoot.width
    const winH = winRoot.height

    function walk(node, depth) {
        if (!node || depth > 28) return
        if (!node.visible || node.opacity <= 0.01) return

        const name = typeNameOf(node)
        if (isContextualHelp(node, name)) return

        const isAtomChip = (node.atomKcmTarget === true)
        const gallery = node.enabled ? galleryOf(node) : null
        const listRow = gallery === null && node.enabled && isListRow(node)
        const canFocus = isAtomChip || gallery !== null || listRow || (node.activeFocusOnTab === true && node.enabled === true && !isContainerNotLeaf(node, name))

        if (canFocus && node.width > 4 && node.height > 4) {
            const b = boxIn(node, winRoot)
            if (b && b.w > 4 && b.h > 4 && b.edgeRight > 0 && b.edgeLeft < winW && b.edgeBottom > -2000 && b.edgeTop < winH + 4000) {
                const chosen = (node.atomChosen === true) || (node.checked === true && name.indexOf("Radio") >= 0)
                    || (gallery !== null && gallery.currentItem === node) || (listRow && node.highlighted === true)
                const groupTag = node.atomGroupTag || ("p:" + String(rowOf(node) || node.parent))
                out.push({
                    target: node,
                    item: node,
                    zone: "main",
                    chosen: chosen,
                    groupTag: groupTag,
                    heroAct: false,
                    isKcm: true
                })
                // Do not descend into leaf controls (except chip-mode ComboBox which failed canFocus above)
                if (gallery === null && !listRow) return
            }
        }

        const kids = node.children
        if (kids && kids.length) {
            for (let i = 0; i < kids.length; i++)
                walk(kids[i], depth + 1)
        }
    }

    walk(kcmRoot, 0)
    return out
}

function wordsOf(item) {
    return Words.label((item && (item.text || (item.action && item.action.text))) || "")
}

function iconOf(item) {
    try {
        const ic = item.icon
        return String((typeof ic === "string" ? ic : ic && (ic.name || ic.source)) || "")
    } catch (e) {
        return ""
    }
}

// What pressing a button (or a page's action: { text, icon }) takes from the person: "removes", "resets", "undoes" (clears,
// disconnects...) or "" for nothing. Read from its icon's name, else its words, whatever the page: no list of pages.
function takesAway(item) {
    if (!item || item.checkable === true) return ""
    if (item.takes !== undefined) return item.takes             // Atom's own buttons say it themselves
    if (item.clicked === undefined && item.index === undefined) return ""       // (neither a button nor a page's action)
    const icon = iconOf(item).replace(/^.*\//, "").replace(/\.\w+$/, "")
    const words = wordsOf(item)
    if (/(^|-)undo(-|$)/.test(icon)) return /\breset\b/i.test(words) ? "resets" : "undoes"
    if (/(^|-)(delete|remove|trash|shred|uninstall)(-|$)/.test(icon)) return "removes"
    if (/(^|-)(reset|revert|restore-defaults)(-|$)/.test(icon)) return "resets"
    if (/(^|-)(clear|disconnect)(-|$)/.test(icon)) return "undoes"
    if (icon) return ""
    if (/^(delete|remove|uninstall|forget|erase|wipe)\b/i.test(words)) return "removes"
    if (/^(reset|revert|restore)\b/i.test(words)) return "resets"
    if (/^(clear|discard|disconnect|undo)\b/i.test(words)) return "undoes"
    return ""
}

// These ask first (Main.qml askFirst). What only undoes or clears doesn't, but the highlight never starts on it either
function asksFirst(item) {
    const t = takesAway(item)
    return t === "removes" || t === "resets"
}

// The name of the list row a button is in ("" outside one)
function rowNameOf(item) {
    for (let p = item ? item.parent : null, up = 0; p && up < 12; p = p.parent, up++)
        if (p.clicked !== undefined && typeof p.text === "string" && p.text.trim().length > 0) return Words.label(p.text)
    return ""
}

// The button of the page under a point that asks first, or null (KcmHostView: the pointer asks like the keys)
function askerAt(item, x, y, depth) {
    if (!item || !item.visible || !item.enabled || (depth || 0) > 40) return null
    if (asksFirst(item)) return item.contains(Qt.point(x, y)) ? item : null
    if (item.clip && (x < 0 || y < 0 || x > item.width || y > item.height)) return null
    const kids = item.children
    for (let i = kids ? kids.length - 1 : -1; i >= 0; i--) {
        const pt = item.mapToItem(kids[i], x, y)
        const found = askerAt(kids[i], pt.x, pt.y, (depth || 0) + 1)
        if (found) return found
    }
    return null
}

// Where the highlight starts on a page: its topmost control (the first of its row), else its actions at the top, and
// never on something that takes away (null: there's nothing else). Of several options to choose from, on the one in use.
function entry(cands, rootItem) {
    let bestCand = null
    let best = null
    let hero = null
    for (let i = 0; i < cands.length; i++) {
        const c = cands[i]
        if (takesAway(c.isKcm ? c.item : c.target)) continue
        if (c.heroAct) {
            hero = hero || c
            continue
        }
        const b = boxIn(c.item, rootItem)
        if (!b) continue
        const sameRow = best && b.cy > best.edgeTop && b.cy < best.edgeBottom && best.cy > b.edgeTop && best.cy < b.edgeBottom
        if (!best || (sameRow ? b.edgeLeft < best.edgeLeft : b.edgeTop < best.edgeTop)) {
            best = b
            bestCand = c
        }
    }
    const group = bestCand ? bestCand.groupTag : ""
    return (group && cands.find(c => c.chosen && c.groupTag === group)) || bestCand || hero
}

function findSiblingHelpText(item) {
    let container = item ? item.parent : null
    for (let up = 0; up < 3 && container; up++) {
        if (typeof container.subtitle === "string" && container.subtitle.trim().length > 0)
            return container.subtitle.trim()
        const kids = container.children
        if (kids && kids.length) {
            for (let i = 0; i < kids.length; i++) {
                const sib = kids[i]
                if (!sib || sib === item) continue
                if (typeof sib.toolTipText === "string" && sib.toolTipText.trim().length > 0)
                    return sib.toolTipText.trim()
            }
        }
        container = container.parent
    }
    return ""
}

// Harvest tip + help caption from a KDE KCM control for the bottom footer bar
// The first words written in `item`, `but` aside: what a bare switch is about, in a row that has no name of its own
function firstTextIn(item, but, depth) {
    if (!item || item === but || !item.visible || depth > 4) return ""
    if (item.contentWidth !== undefined && typeof item.text === "string" && item.text.trim()) return Words.label(item.text)
    for (let i = 0; i < item.children.length; i++) {
        const t = firstTextIn(item.children[i], but, depth + 1)
        if (t) return t
    }
    return ""
}

function harvestCaption(item) {
    if (!item) return { tip: "", help: "" }
    if (typeof item.atomTip === "string" && item.atomTip.length > 0) {
        return { tip: item.atomTip, help: item.atomHelp || "" }
    }
    let tip = ""
    let help = ""

    try {
        if (typeof item.text === "string" && item.text.trim().length > 0)
            tip = Words.label(item.text)
        else if (typeof item.displayText === "string" && item.displayText.trim().length > 0)
            tip = Words.label(item.displayText)
        else if (item.Accessible && typeof item.Accessible.name === "string" && item.Accessible.name.trim().length > 0)
            tip = Words.label(item.Accessible.name)
        else if (typeof item.placeholderText === "string" && item.placeholderText.trim().length > 0)
            tip = Words.label(item.placeholderText)
    } catch (e) {}

    // Walk up briefly for a FormEntry title if tip is still empty
    if (!tip) {
        let p = item.parent
        for (let i = 0; i < 4 && p && !tip; i++) {
            if (typeof p.title === "string" && p.title.trim().length > 0)
                tip = Words.label(p.title)
            else if (typeof p.rawLabel === "string" && p.rawLabel.trim().length > 0)
                tip = Words.label(p.rawLabel)
            p = p.parent
        }
    }

    if (!tip) tip = rowNameOf(item) || firstTextIn(item.parent, item, 0)

    try {
        if (item.ToolTip && typeof item.ToolTip.text === "string" && item.ToolTip.text.trim().length > 0)
            help = Words.plain(item.ToolTip.text)
        else if (typeof item.toolTipText === "string" && item.toolTipText.trim().length > 0)
            help = Words.plain(item.toolTipText)
        else if (item.Accessible && typeof item.Accessible.description === "string" && item.Accessible.description.trim().length > 0)
            help = Words.plain(item.Accessible.description)
    } catch (e) {}

    if (!help)
        help = Words.plain(findSiblingHelpText(item))

    if (takesAway(item) === "removes") {        // which one, before it's gone
        const row = rowNameOf(item)
        if (row && tip.indexOf(row) < 0) tip = tip ? tip + ": " + row : row
    }
    if (help === tip || (help && tip.indexOf(help + ":") === 0)) help = ""
    return { tip: tip, help: help }
}

function actionKindOfKcm(item) {
    if (!item) return "opt"
    const name = typeNameOf(item)
    if (name.indexOf("Slider") >= 0 || name.indexOf("Dial") >= 0) return "ruler"
    if (name.indexOf("TextField") >= 0 || name.indexOf("SearchField") >= 0 || name.indexOf("TextArea") >= 0
        || name.indexOf("TextInput") >= 0 || name.indexOf("TextEdit") >= 0) return "field"
    if (name.indexOf("CheckBox") >= 0 || name.indexOf("Switch") >= 0) return "tog"
    if (name.indexOf("ComboBox") >= 0 && item.editable === true) return "field"
    if (name.indexOf("SpinBox") >= 0) return "number"
    return "opt"
}

// What has the keys on a page of KDE's only while it's typed in or set (Main.qml typingInPage)
function takesTyping(item) {
    const kind = actionKindOfKcm(item)
    return kind === "field" || kind === "number"
}

// A shortcut's button while it waits for the new one
function isRecording(item) {
    if (!item || item.checked !== true) return false
    for (let p = item, up = 0; p && up < 4; p = p.parent, up++)
        if (typeNameOf(p).indexOf("KeySequence") >= 0) return true
    return false
}

// KCM Focus Handover: returns true when the focused KDE control must receive the key directly
function controlOwnsKey(item, key, modifiers, text) {
    if (!item) return false
    const name = typeNameOf(item)

    // Shortcut recorder captures every key while recording
    if (item.isRecording === true || name.indexOf("KeySequence") >= 0 && item.checked === true)
        return true

    // Text fields own typing, Backspace, Delete, cursor left/right, clipboard shortcuts (not Escape)
    const isText = name.indexOf("TextInput") >= 0 || name.indexOf("TextEdit") >= 0
                || name.indexOf("TextField") >= 0 || name.indexOf("TextArea") >= 0
                || (name.indexOf("ComboBox") >= 0 && item.editable === true)
                || (name.indexOf("SpinBox") >= 0 && item.editable === true)
    if (isText) {
        if (key === 0x01000000 /* Qt.Key_Escape */) return false
        if (key === 0x01000001 /* Qt.Key_Tab */ || key === 0x01000002 /* Qt.Key_Backtab */) return false
        const isMultiline = name.indexOf("TextArea") >= 0 || name.indexOf("TextEdit") >= 0
        if (!isMultiline && (key === 0x01000013 /* Up */ || key === 0x01000015 /* Down */)) return false
        if (text && text.length > 0) return true
        if (key === 0x01000003 /* Backspace */ || key === 0x01000007 /* Delete */
            || key === 0x01000012 /* Left */ || key === 0x01000014 /* Right */
            || key === 0x01000010 /* Home */ || key === 0x01000011 /* End */)
            return true
        if (isMultiline && (key === 0x01000013 || key === 0x01000015 || key === 0x01000004 || key === 0x01000005))
            return true
        return false
    }

    // Sliders own Left/Right (horizontal) or Up/Down (vertical)
    if (name.indexOf("Slider") >= 0 || name.indexOf("Dial") >= 0) {
        const horiz = (item.horizontal !== false)
        if (horiz && (key === 0x01000012 || key === 0x01000014)) return true
        if (!horiz && (key === 0x01000013 || key === 0x01000015)) return true
    }

    return false
}

function lensRadiusOf(target, item) {
    if (target && target.isFocusMark && target.lensRadius > 0)
        return target.lensRadius
    if (item && typeof item.atomLensRadius === "number" && item.atomLensRadius > 0)
        return item.atomLensRadius
    if (item && typeof item.radius === "number" && item.radius > 0)
        return item.radius
    return 14
}
