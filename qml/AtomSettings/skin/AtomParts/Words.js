.pragma library

// How a text of KDE's reads: no tags (its device names come wrapped in <html>), and no & marking an underlined key.

const TAG = /<\/?[a-z][^<>]*>/gi
const ENTITIES = { amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'", nbsp: " " }

function plain(s) {
    const text = String(s ?? "")
    if (text.search(TAG) >= 0 || /&(amp|lt|gt|quot|apos|nbsp|#\d+);/.test(text))
        return text.replace(TAG, " ").replace(/&(\w+|#\d+);/g, (all, name) =>
            name[0] === "#" ? String.fromCodePoint(Number(name.slice(1))) : (ENTITIES[name] ?? all)).replace(/\s+/g, " ").trim()
    return text.replace(/\(&\w\)/g, "").replace(/&(&|(?=\S))/g, (all, second) => second).trim()
}

// The same for a label above or beside what it names: without its colon
function label(s) {
    return plain(s).replace(/\s*[:\uff1a]$/, "")
}
