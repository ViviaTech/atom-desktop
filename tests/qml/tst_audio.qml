import QtQuick
import QtTest
import "../../qml/Atom/panels/control/audio.js" as Audio

// The Control Center's apps (qml/Atom/panels/control/audio.js): streams grouped by app, each named by what it plays
// (tests/test_control_levels.py runs it with qmltestrunner).
TestCase {
    name: "Audio"

    function zen(index, corked, name) {
        return { key: String(index), index: index, name: name || "AudioCallbackDriver", app: "Zen", icon: "zen-browser", corked: corked,
                 device: 1, props: { "application.name": "Zen", "application.process.id": "43436", "media.name": name || "AudioCallbackDriver" } }
    }

    function test_one_app_one_row_with_its_streams() {
        // the user's case: Zen twice. One app row, its two streams named apart: the playing one by Zen's player
        const g = Audio.group([zen(90, false), zen(91, true)],
                              [{ identity: "Zen", desktopEntry: "zen", pid: 43436, track: "Lo-fi beats to relax to - YouTube", playing: true }],
                              { sink: 1, devices: { 1: "Headphones" } })
        compare(g.length, 1, JSON.stringify(g))
        compare(g[0].app, "Zen")
        compare(g[0].streams.length, 2)
        compare(g[0].streams[0].title, "Lo-fi beats to relax to - YouTube")
        compare(g[0].streams[0].sub, "")
        compare(g[0].streams[1].title, "Stream 2")
        compare(g[0].streams[1].sub, "paused")
        compare(g[0].sub, "Lo-fi beats to relax to - YouTube  +1")
        verify(g[0].playing)
    }

    function test_ambiguous_player_names_nothing() {
        // two streams playing, one player: it can't say which is which
        const g = Audio.group([zen(5, false), zen(6, false)],
                              [{ identity: "Zen", pid: 43436, track: "Some video", playing: true }], {})
        compare(g[0].streams.map(s => s.title), ["Stream 1", "Stream 2"])
        compare(g[0].sub, "2 streams")
    }

    function test_own_titles_win() {
        // mpv names its stream after the file (and itself)
        const s = { key: "7", index: 7, name: "Big Buck Bunny.mkv - mpv", app: "mpv", corked: false, props: { "media.name": "Big Buck Bunny.mkv - mpv" } }
        const g = Audio.group([s], [{ identity: "mpv", track: "something else", playing: true }], {})
        compare(g[0].streams[0].title, "Big Buck Bunny.mkv")
        compare(g[0].sub, "Big Buck Bunny.mkv")
    }

    function test_single_stream_takes_the_player_track() {
        const s = { key: "3", index: 3, name: "Spotify", app: "Spotify", corked: false, props: { "media.name": "Spotify", "application.process.id": "900" } }
        const g = Audio.group([s], [{ identity: "Spotify", pid: 901, desktopEntry: "spotify", track: "Teardrop", playing: true }], {})
        compare(g[0].streams[0].title, "Teardrop", "by name: the player's process differs (a helper plays the sound)")
        compare(g[0].sub, "Teardrop")
    }

    function test_no_player_no_title() {
        const s = { key: "4", index: 4, name: "Playback", app: "Discord", corked: false, device: 3, props: {} }
        const g = Audio.group([s], [], { sink: 1, devices: { 1: "Headphones", 3: "HDMI" } })
        compare(g[0].streams[0].named, false)
        compare(g[0].sub, "on HDMI", "it plays on another output: it says so")
    }

    function test_sound_effects_and_virtual_streams_left_out() {
        const ev = { key: "8", index: 8, name: "bell", app: "plasmashell", props: { "media.role": "event" } }
        const cb = { key: "9", index: 9, name: "audio-volume-change", app: "libcanberra", props: { "event.id": "audio-volume-change" } }
        const vs = { key: "10", index: 10, name: "x", app: "y", virtual: true, props: {} }
        compare(Audio.group([ev, cb, vs], [], {}).length, 0)
    }

    function test_generic_names() {
        for (const n of ["AudioCallbackDriver", "AudioStream", "audio stream", "Playback", "playStream", "ALSA Playback", "FMOD Ext Audio", "SDL Audio", "Output 2", "WEBRTC VoiceEngine"])
            verify(Audio.isGeneric(n, "Zen"), n)
        for (const n of ["Teardrop", "Lo-fi beats", "Voice call with Ana"])
            verify(!Audio.isGeneric(n, "Zen"), n)
        verify(Audio.isGeneric("Zen", "Zen"), "the app's own name")
        compare(Audio.trimApp("Video title — Mozilla Firefox", "Firefox"), "Video title")
        compare(Audio.trimApp("Zen - Video title", "Zen"), "Video title")
    }

    function test_order_is_stable() {
        const a = { key: "20", index: 20, name: "A", app: "Alpha", props: {} }
        const b = { key: "12", index: 12, name: "B", app: "Beta", props: {} }
        const c = { key: "25", index: 25, name: "C", app: "Beta", props: {} }
        compare(Audio.group([a, c, b], [], {}).map(g => g.key), ["beta", "alpha"], "oldest stream first, whatever the model's order")
    }

    function test_rows() {
        const g = Audio.group([zen(1, false), zen(2, false), { key: "3", index: 3, name: "x", app: "Spotify", props: {} }], [], {})
        compare(Audio.rows(g, {}).map(r => r.id), ["app:zen", "app:spotify"])
        compare(Audio.rows(g, { zen: true }).map(r => r.id), ["app:zen", "stream:1", "stream:2", "app:spotify"])
        compare(Audio.rows(g, { spotify: true }).map(r => r.id), ["app:zen", "app:spotify"], "a single stream has no rows of its own")
    }
}
