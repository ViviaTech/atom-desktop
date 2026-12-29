"""What the shell redraws and asks for while nobody looks, or while a copy runs (the taskbar's and the shell's QML): offscreen with qmltestrunner,
and what the code must keep saying."""
import re
import unittest

from tests.qmljs import ROOT, RUNNER, passes


def code(path):
    return re.sub(r"(^|[^:\"'])//[^\n]*", r"\1", (ROOT / path).read_text())


class Rest(unittest.TestCase):
    @unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
    def test_a_copy_redraws_four_times_a_second(self):
        passes(self, "tst_joblines.qml")

    def test_kde_sensors_once_and_stop(self):
        """Every sensor is there once for the whole shell (ksystemstats goes on telling a program that asked twice and let go twice) and says
        when it's enabled (a slow updateRateLimit doesn't stop it); none is while the screens are off. tools/nested/test-rest.sh listens."""
        with_sensors = [f for top in ("qml", "plasmoids", "modules") for f in (ROOT / top).rglob("*.qml") if "Sensors.Sensor" in code(f)]
        self.assertEqual(with_sensors, [ROOT / "qml/Atom/Sensed.qml"])
        sensors = re.findall(r"Sensors\.Sensor \{[^\n]*", code("qml/Atom/Sensed.qml"))
        ids = [re.search(r'sensorId: "([^"]+)"', s)[1] for s in sensors]
        self.assertEqual(len(ids), 9)
        self.assertEqual(len(set(ids)), 9)
        for s in sensors:
            self.assertRegex(s, r"enabled: sensed\.(machine|network|traffic);")
        for group in ("machine", "network", "traffic"):
            self.assertRegex(code("qml/Atom/Sensed.qml"), rf"bool {group}: how\.{group} > 0 && !Shell\.screensOff")

    def test_screens_off_is_apart_from_the_bars(self):
        """FloorWindow stands in for a bar that isn't shown: dark screens must not look like that to it."""
        shown = re.search(r"function barShown\(.*?\n    \}", code("qml/Atom/Shell.qml"), re.S)[0]
        self.assertNotIn("screensOff", shown)

    def test_what_hides_gives_its_graphics_back(self):
        for f, windows in {"qml/Atom/FloorWindow.qml": 1, "modules/claude/plasmoid/contents/ui/ClawdRoof.qml": 1,
                           "plasmoids/com.viviatech.desk/contents/ui/WidgetWindow.qml": 1}.items():
            self.assertEqual(len(re.findall(r"WindowRest \{ window: \w+; resting: !\w+\.visible \}", code(f))), windows, f)
        self.assertIn("WindowRest { window: bandWin", code("plasmoids/com.viviatech.glimpse/contents/ui/main.qml"))


if __name__ == "__main__":
    unittest.main()
