"""The Control Center's sliders and apps, offscreen with qmltestrunner.

Sliders (qml/Atom/panels/parts/Level.qml and LevelState.qml), offscreen with qmltestrunner against a stand-in
model that answers late (tests/qml/tst_level.qml): real pointer drags, the wheel and the keys' steps.

What it guards (each was a bug of the old slider): the knob jumping back mid-drag as late answers came in; a model
backlog walking the knob after release; the wheel or a step up bringing a stream raised above 100 % down to 100 %;
the slider's range changing under the pointer while dragging; a touchpad scroll stepping on every tiny delta;
DDC-slow screens flooded with one write per pointer move (throttled, the last value always sent).

Apps (qml/Atom/panels/control/audio.js, tests/qml/tst_audio.qml): one row per app with its streams, each named by
what it plays (its own title unless generic like Zen's "AudioCallbackDriver", else the app's MPRIS track when it
can only be that stream), sound effects left out, a stream on another output says so.

The key walk (qml/Atom/panels/parts/walk.js, tests/qml/tst_walk.qml): Up/Down stay in their column, Left/Right cross
the columns, Tab goes through the groups in reading order; what's under the walker still gets the pointer (tst_walker.qml). The whole panel's keys run nested in
tools/nested/test-control.sh."""
import unittest

from tests.qmljs import RUNNER, passes


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class Levels(unittest.TestCase):
    def test_level(self):
        passes(self, "tst_level.qml")

    def test_audio(self):
        passes(self, "tst_audio.qml")

    def test_walk(self):
        passes(self, "tst_walk.qml")

    def test_walker(self):
        passes(self, "tst_walker.qml")

    def test_shell(self):
        passes(self, "tst_shell.qml")

    def test_hdr(self):
        passes(self, "tst_hdr.qml")

    def test_logic(self):
        """Which Bluetooth devices it names, until when Do Not Disturb lasts, the switches' order (tst_control_logic.qml)."""
        passes(self, "tst_control_logic.qml")


if __name__ == "__main__":
    unittest.main()
