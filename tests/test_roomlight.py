"""RoomLight connector wake & Customize-preview guards, offscreen with qmltestrunner.

Opening the Control Center must refresh room state without calling POST /api/wake (which triggers BLE
discovery in hub drivers); only the Room panel wakes offline hub hardware. Background Customize previews
(Shell.looking) must not watch or wake the hub from either panel."""
import json
import os
import subprocess
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from tests.qmljs import ROOT, RUNNER


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class RoomLightWake(unittest.TestCase):
    def test_only_room_panel_wakes_and_customize_preview_is_ignored(self):
        hits = []
        lock = threading.Lock()

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def _reply(self, body):
                raw = json.dumps(body).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

            def do_GET(self):
                with lock:
                    hits.append(("GET", self.path))
                if self.path == "/api/state":
                    self._reply({"home": True, "strip": {"enabled": False}, "screen": {"on": False, "status": "idle"}, "lights": {}, "sync": {"on": False}})
                elif self.path == "/api/screen/items":
                    self._reply({"items": []})
                else:
                    self._reply({})

            def do_POST(self):
                n = int(self.headers.get("Content-Length") or 0)
                if n:
                    self.rfile.read(n)
                with lock:
                    hits.append(("POST", self.path))
                self._reply({"home": True, "strip": {"enabled": False}, "screen": {"on": False, "status": "idle"}, "lights": {}, "sync": {"on": False}})

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            with tempfile.TemporaryDirectory(prefix="atom-roomlight-test-") as home:
                cfg = Path(home, ".config/atom-plasma")
                cfg.mkdir(parents=True)
                (cfg / "room.json").write_text(json.dumps({
                    "drivers": [{"kind": "hub", "protocol": "room_hub_v1", "baseUrl": f"http://127.0.0.1:{port}", "header": "X-Test-Room"}]
                }))
                qml = Path(home, "tst_roomlight_wake.qml")
                qml.write_text('''import QtQuick
import QtTest
import Atom

TestCase {
    name: "RoomLightWake"
    function test_watch_wake_policy() {
        tryCompare(RoomLight, "roomReachable", true, 4000)
        // Control Center watches for faster polling, but never posts /api/wake
        RoomLight.watch("control/DP-1", true)
        verify(RoomLight.watched)
        wait(200)
        RoomLight.watch("control/DP-1", false)
        verify(!RoomLight.watched)
        // Room panel wakes the hub
        RoomLight.watch("room/DP-1", true)
        verify(RoomLight.watched)
        wait(200)
        RoomLight.watch("room/DP-1", false)
        verify(!RoomLight.watched)
    }
}
''')
                env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=f"{home}/.config", XDG_STATE_HOME=f"{home}/.local/state",
                           QML_XHR_ALLOW_FILE_READ="1", QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1")
                where = [ROOT / "qml", ROOT / "pkg/atom-native/build/qml", Path.home() / ".local/lib/qt6/qml"]
                out = subprocess.run([RUNNER, "-input", str(qml), *(a for d in where if d.is_dir() for a in ("-import", str(d)))],
                                     cwd=ROOT, env=env, capture_output=True, text=True, timeout=60)
                text = out.stdout + out.stderr
                self.assertIn("Totals:", text, text[-2000:])
                self.assertEqual(out.returncode, 0, text[-2000:])
        finally:
            server.shutdown()
            server.server_close()

        with lock:
            wakes = [h for h in hits if h == ("POST", "/api/wake")]
            states = [h for h in hits if h == ("GET", "/api/state")]
        self.assertGreaterEqual(len(states), 2)
        self.assertEqual(len(wakes), 1, f"expected /api/wake only for room/ viewer, got hits={hits}")

    def test_panels_guard_room_watch_with_shell_looking(self):
        for rel, prefix in (("qml/Atom/panels/control/Panel.qml", '"control/"'), ("modules/room/Panel.qml", '"room/"')):
            src = (ROOT / rel).read_text()
            self.assertIn("!Shell.looking", src, rel)
            self.assertIn(f"RoomLight.watch({prefix}", src, rel)


if __name__ == "__main__":
    unittest.main()
