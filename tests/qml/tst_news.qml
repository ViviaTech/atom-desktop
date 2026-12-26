import QtQuick
import QtTest
import "../../qml/Atom/news.js" as News

// What the notifications say, wherever they show (qml/Atom/news.js; tests/test_news.py runs it with qmltestrunner).
TestCase {
    name: "News"

    function test_icon() {
        compare(News.icon("", "discord", "com.discord"), "discord")
        compare(News.icon("mail", "discord"), "mail")
        compare(News.icon("", undefined, null), News.NOBODY)
    }
    function test_when() {
        const now = new Date(2026, 11, 24, 10, 30)
        const at = (d, h, m) => News.when(new Date(2026, 11, d, h, m), now)
        compare(News.when(new Date(now - 20000), now), "now")
        compare(at(24, 9, 5), "09:05")
        compare(at(23, 16, 24), "Yesterday 16:24")
        compare(at(23, 23, 59), "Yesterday 23:59")
        compare(at(21, 8, 0), "Monday 08:00")
        compare(at(17, 8, 0), "17 Dec 08:00")
        compare(News.when(new Date(2025, 11, 24, 8, 0), now), "24 Dec 2025")
        compare(News.when(undefined, now), "")
        // just past midnight, and over the night the clocks change
        compare(News.when(new Date(2026, 11, 23, 23, 50), new Date(2026, 11, 24, 0, 5)), "Yesterday 23:50")
        compare(News.when(new Date(2026, 9, 24, 12, 0), new Date(2026, 9, 25, 11, 0)), "Yesterday 12:00")
    }
    function test_what_is_heard() {
        const far = 60000
        compare(News.sound({ hints: {} }, far), "ours")
        compare(News.sound({ hints: { "sound-name": "message-new-instant" } }, far), "own")
        compare(News.sound({ hints: { "sound-file": "/x.oga" } }, far), "own")
        compare(News.sound({ hints: { "suppress-sound": true, "sound-name": "x" } }, far), "", "its app makes its own")
        compare(News.sound({ low: true }, far), "")
        compare(News.sound({ silenced: true }, far), "")
        compare(News.sound({}, 300), "", "a burst makes one sound")
    }
    function test_a_long_job_is_heard_once_when_done() {
        const known = {}, at = 100000, job = (over, failed) => [{ id: 7, over: over, failed: failed === true, created: at }]
        compare(News.finished(job(false), known, at), [])
        compare(News.finished(job(true), known, at + 9000), [7])
        compare(News.finished(job(true), known, at + 9100), [], "once")
        compare(News.finished([], known, at + 9200), [])
        compare(Object.keys(known).length, 0)
        compare(News.finished(job(true), known, at + 20000), [], "it was over already")
        for (const [failed, took] of [[true, 9000], [false, 2000]]) {
            const k = {}
            News.finished(job(false), k, at)
            compare(News.finished(job(true, failed), k, at + took), [], failed ? "one that failed" : "a short one")
        }
    }
    readonly property var video: ({ title: "Copying", name: "Holiday video.mkv", dest: "USB stick", bytes: 1.2e9, bytesAll: 4e9, files: 0, filesAll: 1, speed: 23.3e6 })
    function test_job() {
        let j = News.job(video)
        compare(j.name, "Holiday video.mkv")
        compare(j.to, "to USB stick")
        compare(j.sub, "Copying · 1.2 of 4 GB · 2 min left")
        j = News.job(Object.assign({}, video, { paused: true }))
        compare(j.sub, "Paused · 1.2 of 4 GB")
        // no speed yet: no guess
        compare(News.job(Object.assign({}, video, { speed: 0 })).sub, "Copying · 1.2 of 4 GB")
        // many files
        j = News.job({ title: "Moving", name: "a.jpg", dest: "Pictures", files: 12, filesAll: 40, bytes: 3e6, bytesAll: 9e6, speed: 1e6 })
        compare(j.name, "40 files")
        compare(j.sub, "Moving · 3 of 9 MB · less than a minute left")
        compare(News.job({ title: "Deleting", files: 12, filesAll: 40 }).sub, "Deleting · 12 of 40")
        // one that says next to nothing: its title, once
        j = News.job({ title: "Checking the disk" })
        compare(j.name, "Checking the disk")
        compare(j.sub, "")
        // over: done, or why not
        compare(News.job(Object.assign({}, video, { over: true })).sub, "Done")
        compare(News.job(Object.assign({}, video, { over: true, error: "The disk is full." })).sub, "The disk is full.")
    }
    function test_left() {
        compare(News.left(20), "less than a minute left")
        compare(News.left(61), "1 min left")
        compare(News.left(3600), "1 h left")
        compare(News.left(4200), "1 h 10 min left")
        compare(News.left(NaN), "")
        compare(News.left(9e9), "")
    }
    function test_place() {
        compare(News.place("file:///run/media/me/USB%20stick", "a.mkv to <a href=\"file:///run/media/me/USB stick\">/run/media/me/USB stick</a>"), "USB stick")
        compare(News.place("file:///home/me/Documents/a", "3 files to <a href=\"x\">Documents/a &amp; b</a>"), "a & b")
        compare(News.place("file:///home/me/Videos/", ""), "Videos")
        compare(News.place("", "a <a href=\"x\">link</a>"), "")
    }
    readonly property var rows: [
        { id: 9, entry: "", app: "Discord", icon: "", appIcon: "discord", created: 900 },
        { id: 8, entry: "org.zap", app: "ZapZap", created: 800 },
        { id: 7, entry: "org.zap", app: "ZapZap", created: 700 },
        { id: 6, entry: "", app: "", created: 650 },
        { id: 5, entry: "", app: "Updates", created: 500 },
    ]
    function test_groups() {
        const g = News.groups(rows, { "org.zap": 750 }, [])
        compare(g.map(x => x.key), ["discord", "org.zap", "updates"])
        compare(g.map(x => x.unread), [1, 1, 1])
        compare(g[1].items.map(i => i.id), [8, 7])
        compare(g[0].icon, "discord")
        compare(g[2].icon, News.NOBODY)         // (it names none: the stand-in, never a hole)
    }
    function test_cleared_and_back() {
        const before = News.groups(rows, { "org.zap": 750 }, [])
        // an app: its place holds the way back, the others stay as they were
        let g = News.groups(rows, { "org.zap": 750 }, [{ key: "org.zap", ids: { 8: true, 7: true } }])
        compare(g.map(x => x.gid), ["app:discord", "cleared:org.zap", "app:updates"])
        compare(g[1].cleared, 2)
        // something new from it meanwhile stands beside it
        g = News.groups([{ id: 10, entry: "org.zap", app: "ZapZap", created: 1000 }].concat(rows), {}, [{ key: "org.zap", ids: { 8: true, 7: true } }])
        compare(g.map(x => x.gid), ["app:org.zap", "app:discord", "cleared:org.zap", "app:updates"])
        compare(g[0].items.length, 1)
        // everything: one line
        g = News.groups(rows, {}, [{ key: "", ids: { 9: true, 8: true, 7: true, 5: true } }])
        compare(g.map(x => x.gid), ["cleared:"])
        compare(g[0].cleared, 4)
        // undone: exactly as before, order and what's new included
        compare(JSON.stringify(News.groups(rows, { "org.zap": 750 }, [])), JSON.stringify(before))
    }
    function test_plain() {
        compare(News.plain("Hi <b>there</b><br/>you &amp; me\n ok"), "Hi there you & me ok")
    }
    ListModel { id: list }
    function test_sync() {
        const at = () => { const o = []; for (let i = 0; i < list.count; i++) o.push(list.get(i).nid); return o }
        News.sync(list, ["a", "b", "c"], "nid")
        compare(at(), ["a", "b", "c"])
        News.sync(list, ["d", "c", "a"], "nid")
        compare(at(), ["d", "c", "a"])
        News.sync(list, [], "nid")
        compare(list.count, 0)
    }
}
