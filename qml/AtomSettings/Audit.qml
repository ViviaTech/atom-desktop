// What the conformance run (tools/nested/test-settings-conformance.sh, `atom-settings --conformance`) looks for on every
// settings page once it's loaded with Atom's skin, whatever the page is:
//   split    an answer that doesn't stand under its own question (in another column, or under another question)
//   raw      a text that shows its marks: tags, or the & of an underlined key
//   small    a text under 12 px
//   start    the highlight would start on something that removes, resets or undoes
//   unreached  something a pointer can press and the keys never get to
// `run` gives a line for each, and with `list` what the keys can reach on the page; `nextTab` opens the page's next tab.
import QtQuick
import QtQuick.Templates as T
import "Nav.js" as Nav

QtObject {
    id: audit

    readonly property var tag: /<\/?[a-z][^<>]*>/i
    readonly property var mark: /(^|[^&])&[^\s&]/
    readonly property var entity: /&(amp|lt|gt|quot|apos|nbsp|#\d+|#x[0-9a-f]+);/gi

    function shows(text, format) {      // the marks a reader would see in it, or ""
        const rich = format !== undefined && format !== Text.PlainText && (format !== Text.AutoText || tag.test(text))
        const s = rich ? text.replace(new RegExp(tag.source, "gi"), "").replace(entity, "") : text
        return !rich && tag.test(s) ? "tags" : mark.test(s) ? "&" : ""
    }

    property var opened: []
    function nextTab(ui) {
        let next = null
        const walk = (node, depth) => {
            if (!node || next || depth > 40 || !node.visible) return
            if (node instanceof T.AbstractButton && Nav.typeNameOf(node).indexOf("TabButton") >= 0) {
                if (node.checked) opened.push(node)
                else if (opened.indexOf(node) < 0) next = node
            }
            const kids = node.children
            for (let i = 0; kids && i < kids.length; i++) walk(kids[i], depth + 1)
        }
        walk(ui, 0)
        if (!next) return false
        opened.push(next)
        next.click()
        return true
    }

    function run(ui, root, list) {
        const out = [], order = []
        const place = item => Nav.boxIn(item, root)

        // the page in reading order: its questions (labels, headings), and the answers that have no label of their own
        const walk = (node, depth) => {
            if (!node || depth > 40 || !node.visible || node.opacity <= 0.01) return
            const name = Nav.typeNameOf(node)
            if (typeof node.cleanedLabel === "string" && node.cleanedLabel.length > 0) {
                order.push({ kind: "question", text: node.cleanedLabel, box: place(node) })
            } else if (node.atomBreak === true || name.indexOf("AtomHeading") >= 0) {
                order.push({ kind: "end" })
            } else if ((node instanceof T.RadioButton || node instanceof T.CheckBox) && String(node.text || "").length > 0) {
                order.push({ kind: node instanceof T.RadioButton ? "radio" : "check", text: node.text, box: place(node) })
            }
            if (typeof node.text === "string" && node.textFormat !== undefined && node.width > 1 && node.height > 1) {
                const seen = shows(node.text, node.textFormat)
                if (seen) out.push("raw " + seen + ": " + node.text)
                if (node.fontInfo && node.text.trim().length > 0 && node.fontInfo.pixelSize < 12)
                    out.push("small " + node.fontInfo.pixelSize + " px: " + node.text.split("\n")[0].slice(0, 60))
            }
            const kids = node.children
            for (let i = 0; kids && i < kids.length; i++) walk(kids[i], depth + 1)
        }
        walk(ui, 0)

        const questions = order.filter(o => o.kind === "question")
        let mine = null, before = null
        for (const o of order) {
            if (o.kind === "question") mine = o
            else if (o.kind === "end") mine = null
            else if (mine && (o.kind === "radio" || before === mine || (before && before.kind === o.kind))) {
                // the question a reader would take it for: the lowest one above it that starts no further right
                let near = null
                for (const q of questions) {
                    if (q.box.edgeBottom > o.box.edgeTop + 2 || q.box.edgeLeft > o.box.edgeLeft + 2) continue
                    if (!near || q.box.edgeTop > near.box.edgeTop + 2
                        || (Math.abs(q.box.edgeTop - near.box.edgeTop) <= 2 && q.box.edgeLeft > near.box.edgeLeft)) near = q
                }
                if (near !== mine) out.push("split: \"" + o.text + "\" isn't under \"" + mine.text + "\"")
            }
            before = o
        }

        const targets = Nav.collectKcmFocusables(ui, root)
        for (const t of targets) {
            const cap = Nav.harvestCaption(t.item)
            for (const s of [cap.tip, cap.help]) {
                const seen = shows(String(s || ""))
                if (seen) out.push("raw " + seen + " in the bottom line: " + s)
            }
        }
        const words = t => Nav.typeNameOf(t.item).split("_")[0] + " \"" + Nav.harvestCaption(t.item).tip + "\" ["
            + Nav.iconOf(t.item) + "] " + Nav.takesAway(t.item)
        const first = Nav.entry(targets, root)
        if (first && Nav.takesAway(first.item)) out.push("start: " + words(first))
        // what a pointer can press and the keys never get to
        const met = item => { for (let p = item; p; p = p.parent) if (targets.some(t => t.item === p)) return true; return false }
        const deaf = (node, depth) => {
            if (!node || depth > 40 || !node.visible || node.opacity <= 0.01) return
            if (node instanceof T.AbstractButton && node.enabled && node.hoverEnabled && node.width > 4 && node.height > 4 && !met(node)
                && !Nav.isContextualHelp(node, Nav.typeNameOf(node)))
                out.push("unreached: " + Nav.typeNameOf(node).split("_")[0] + " \"" + Nav.harvestCaption(node).tip + "\"")
            const kids = node.children
            for (let i = 0; kids && i < kids.length; i++) deaf(kids[i], depth + 1)
        }
        deaf(ui, 0)
        if (list) {
            out.push("first " + (first ? words(first) : "nothing"))
            for (const t of targets) out.push("target " + words(t))
        }
        return out.filter((s, i) => out.indexOf(s) === i).join("\n")
    }
}
