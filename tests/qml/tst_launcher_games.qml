import QtQuick
import QtTest
import Atom
import Rice
import "../../plasmoids/com.viviatech.launcher/contents/ui/styles/atom" as S
import "../../plasmoids/com.viviatech.launcher/contents/ui/styles/atom/Layout.js" as L

// The launcher's Games page (Atom's style): how a library stands on its shelf, and that going between the keys and the pointer moves nothing.
Item {
    id: root
    width: 1936; height: 1252
    // ---------------------------------------------------------------- what the page asks of the launcher
    signal pageKey(var event)
    property int library: 2
    property RicePalette rice: RicePalette {}
    property var look: rice
    property string page: "games"
    property string zone: "page"
    property string input: "keys"
    readonly property bool keysShown: input !== "pointer"
    property bool padTaken: false
    property real atomT: 1
    property var screenObj: null
    property var gap: ({ left: 0, top: 0, right: 0, bottom: 0 })
    property real topGap: 0
    property date now: new Date()
    property string news: ""
    property var pageApi: null
    property var hints: null
    property var caption: null
    property var focusItem: null
    property int sceneSide: 1
    property real gazeX: 0
    readonly property var layout: L.stageLayout(width, height, 1, 1.1)
    readonly property var gamesRoom: L.gamesRoom(width, height, layout)
    readonly property real unit: layout.unit
    readonly property real topBarBottom: layout.topBarBottom
    readonly property string wideFamily: "sans-serif"
    function wide(w, wt) { return ({}) }
    property var did: []
    function act(i) { pageApi.act(i) }
    function enterTop() { did.push("top") }
    function launch(g) { did.push("play " + g.name) }
    property var launcher: ({ menu: { openFor: (at, model, row) => root.did.push("options " + row + (at && at.roles ? " at its tile" : "")) } })
    property var home: ({ rev: 1, pages: [{ id: "games", rows: [{ items: Array.from({ length: root.library }, (_, i) =>
        ({ key: "g" + i, name: "Game " + i, icon: "applications-games", model: {}, row: i, roles: {}, steam: i % 2 === 0, played: 60 * i, lastPlayed: 1700000000 - i * 86400, art: null })) }] }] })

    Loader { id: page; anchors.fill: parent; active: false; sourceComponent: S.GamesPage { stage: root } }

    TestCase {
        name: "games"
        when: windowShown
        readonly property var screens: [[1936, 1252], [1551, 872], [1536, 864], [2400, 1350], [800, 600], [1080, 1920], [3440, 1440], [1024, 768]]
        function room(s) { return L.gamesRoom(s[0], s[1], L.stageLayout(s[0], s[1], 1, 1)) }

        // ------------------------------------------------------------ the shelf
        function test_a_few_stand_side_by_side_then_in_rows() {
            const r = room(screens[0]), at = n => { const p = L.shelf(n, r); return [p.cols, p.rows] }
            compare(at(1), [1, 1])
            compare(at(2), [2, 1])
            compare(at(3), [3, 1])
            compare(at(5), [3, 2])
            compare(at(6), [3, 2])
            compare(at(8), [4, 2])
            verify(L.shelf(40, r).scrolls)
        }
        function test_they_fit_whatever_the_screen() {
            for (const s of screens) {
                const r = room(s)
                let was = Infinity
                for (let n = 1; n <= 30; n++) {
                    const p = L.shelf(n, r), what = s.join("x") + ", " + n
                    verify(p.cols * p.rows >= n && p.cols * (p.rows - 1) < n, what + ": a place for each, no row empty")
                    verify(p.cols * (p.tileW + p.gap) - p.gap <= r.width + 1, what + ": across")
                    verify(p.tileW <= was + 0.01, what + ": one more game makes none bigger")
                    verify(p.tileW >= r.tileW * 0.99, what + ": never smaller than a big library's")
                    if (!p.scrolls) verify(p.top + p.rows * (p.tileH + p.gap) - p.gap <= r.height + 1, what + ": down")
                    was = p.tileW
                }
            }
        }

        // ------------------------------------------------------------ the page
        function find(item, test) {
            if (test(item)) return item
            for (const c of item.children) { const f = find(c, test); if (f) return f }
            return null
        }
        function open(n) {
            page.active = false
            root.library = n; root.input = "keys"; root.did = []
            page.active = true
            tryVerify(() => page.item && page.item.titled, 1000)
            wait(450)           // (a page that came up under a still pointer leaves it alone for a moment)
            return page.item
        }
        function grid(p) { return find(p, c => c.focusRegion !== undefined) }
        function title(p) { return find(p, c => c.stands !== undefined && c.acts !== undefined) }
        function box(item) { const r = item.mapToItem(root, 0, 0, item.width, item.height); return [r.x, r.y, r.width, r.height].map(Math.round) }
        function middle(p, i) { const b = box(grid(p).tileItem(i)); return Qt.point(b[0] + b[2] / 2, b[1] + b[3] / 2) }
        // a pointer's own pace: near it first, then slowly onto it
        function point(at) { for (let i = 8; i >= 0; i--) { mouseMove(root, at.x - i * 3, at.y); wait(20) } }

        function test_two_games_stand_dead_centre() {
            const p = open(2), a = middle(p, 0), b = middle(p, 1), r = root.gamesRoom
            fuzzyCompare(a.y, b.y, 2)
            fuzzyCompare((a.x + b.x) / 2, root.width / 2, 2)
            fuzzyCompare(a.y, r.top + r.height / 2, 2)
        }
        function test_what_is_left_over_stands_in_the_middle() {
            const p = open(5)
            fuzzyCompare((middle(p, 3).x + middle(p, 4).x) / 2, root.width / 2, 2)
            root.pageKey({ key: Qt.Key_Down })             // the one under the first, then along to the end of that row
            compare(p.at, 3)
            root.pageKey({ key: Qt.Key_Right }); root.pageKey({ key: Qt.Key_Right })
            compare(p.at, 4)
            root.pageKey({ key: Qt.Key_Up })
            verify(p.at === 1 || p.at === 2)
        }
        function test_nothing_moves_between_the_keys_and_the_pointer() {
            const p = open(5), t = title(p), parts = []
            const all = item => { parts.push(item); for (const c of item.children) all(c) }
            all(t)
            const buttons = parts.filter(c => c.Accessible && c.Accessible.role === Accessible.Button)
            compare(buttons.length, 2)
            const bar = buttons[0].parent
            const where = () => JSON.stringify(parts.filter(c => c.width > 0).map(box)) + JSON.stringify([0, 1, 2, 3, 4].map(i => box(grid(p).tileItem(i).parent)))
            const keys = where()
            tryCompare(bar, "opacity", 1)
            const wide = buttons.map(box)
            root.input = "pointer"
            tryCompare(bar, "opacity", 0)
            compare(where(), keys)
            root.input = "pad"
            tryCompare(bar, "opacity", 1)
            compare(buttons.map(box), wide)         // (other letters in them, as wide as before)
            root.input = "keys"
            tryCompare(bar, "opacity", 1)
            tryVerify(() => where() === keys)
        }
        function test_the_game_under_the_pointer_is_the_button() {
            const p = open(5)
            root.input = "pointer"
            point(middle(p, 4))
            compare(p.at, 4)
            tryVerify(() => p.titled.key === "g4", 1000)
            mouseClick(root, middle(p, 4).x, middle(p, 4).y)
            compare(root.did, ["play Game 4"])
            root.did = []
            mouseClick(root, middle(p, 4).x, middle(p, 4).y, Qt.RightButton)
            compare(root.did, ["options 4 at its tile"])
        }
        function test_off_the_shelf_it_goes_back_to_the_game_the_page_is_about() {
            const p = open(5)
            root.input = "pointer"
            point(middle(p, 1))
            tryVerify(() => p.titled.key === "g1", 1000)
            const a = middle(p, 2)
            for (let i = 0; i < 4; i++) mouseMove(root, a.x, a.y - i * root.gamesRoom.tileH)     // (across the next one, and off)
            tryCompare(p, "at", 1)
            compare(p.titled.key, "g1")
        }
        function test_the_stores() {
            const p = open(7)
            root.pageKey({ key: Qt.Key_PageDown })
            compare(p.games.map(g => g.key), ["g0", "g2", "g4", "g6"])
            root.pageKey({ key: Qt.Key_PageDown })
            compare(p.games.map(g => g.key), ["g1", "g3", "g5"])
            compare(p.plan.rows, 1)
            root.pageKey({ key: Qt.Key_Return })
            compare(root.did, ["play Game 1"])
        }
        function test_no_games() {
            page.active = false; root.library = 0; page.active = true
            tryVerify(() => page.item && root.caption && root.caption.name === "No games yet", 1000)
        }
    }
}
