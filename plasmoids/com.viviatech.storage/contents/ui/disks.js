.pragma library
// `df -lB1 --output=source,fstype,size,used,avail,target` as the disks a person knows: one entry per disk however many
// times it's mounted (btrfs subvolumes, a zfs pool's datasets), its shortest mount point first; no boot partitions, no
// images. [{ name, path, size, used, avail, percent }], the system's first, then home, then by name.
const SKIP = /^(squashfs|iso9660|erofs|tmpfs|devtmpfs|efivarfs|overlay|ramfs)$/

function nameOf(path) {
    if (path === "/") return "System"
    if (path === "/home") return "Home"
    const last = path.split("/").filter(p => p).pop()
    return last.charAt(0).toUpperCase() + last.slice(1)
}

function parse(text) {
    const byId = {}
    for (const line of String(text || "").split("\n").slice(1)) {
        const m = line.match(/^(\S+)\s+(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(.+)$/)
        if (!m) continue
        const source = m[1], type = m[2], path = m[6].trim()
        const size = Number(m[3]), used = Number(m[4]), avail = Number(m[5])
        if (SKIP.test(type) || !(size > 0) || !(type === "zfs" || source.startsWith("/dev/")) || source.startsWith("/dev/loop")) continue
        if (/^\/(boot|efi)(\/|$)/.test(path)) continue
        const id = type === "zfs" ? source.split("/")[0] : source
        const d = { path: path, size: size, used: used, avail: avail }
        const was = byId[id]
        if (!was || path.length < was.path.length) byId[id] = d
        if (type === "zfs" && was) byId[id].used = Math.max(was.used, used)
    }
    const rank = d => d.path === "/" ? 0 : d.path === "/home" ? 1 : 2
    return Object.values(byId).map(d => ({
        name: nameOf(d.path), path: d.path, size: d.size, used: d.used, avail: d.avail,
        percent: 100 * d.used / Math.max(1, d.used + d.avail),       // (what root keeps for itself isn't yours: as df's own)
    })).sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name))
}

function fullest(disks) { return disks.reduce((a, d) => !a || d.percent > a.percent ? d : a, null) }

function size(v) {
    const units = ["B", "kB", "MB", "GB", "TB", "PB"]
    let i = 0
    while (v >= 1000 && i < units.length - 1) { v /= 1000; i++ }
    return (v >= 100 || i < 3 ? Math.round(v) : v.toFixed(1)) + " " + units[i]
}
