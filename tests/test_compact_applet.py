"""The wrapper of the widgets on an Atom Bar (plasmoids/com.viviatech.bar/contents/applet/CompactApplet.qml), KDE's but for
the popup's window, which is only made when there's something to open. What it does on a running bar: tools/nested/test-bar-popups.sh."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OURS = ROOT / "plasmoids/com.viviatech.bar/contents/applet/CompactApplet.qml"      # (where Plasma's applet package has "compactapplet")
KDES = Path("/usr/share/plasma/shells/org.kde.plasma.desktop/contents/applet/CompactApplet.qml")


def code(f):
    return re.sub(r"/\*.*?\*/|(?<!:)//[^\n]*", "", f.read_text(), flags=re.S)


def of_root(text):
    """The names of the properties of the file's root."""
    return set(re.findall(r"^ {4}(?:readonly )?property \w+ (\w+)", text, re.M))


class Wrapper(unittest.TestCase):
    def test_no_popup_window_until_one_opens(self):
        text = code(OURS)
        self.assertEqual(len(re.findall(r"\bAppletPopup\s*\{", text)), 1)
        self.assertRegex(text, r"Loader \{\s*id: popup\s*active: false\s*sourceComponent: PlasmaCore\.AppletPopup \{")
        # (one thing turns it on, and that isn't `expanded` alone: Meta expands the launcher, which has no popup)
        self.assertEqual(re.findall(r"^.*popup\.active = .*$", text, re.M), ["    onWantedChanged: if (root.wanted) popup.active = true"])
        self.assertRegex(text, r"property bool wanted: root\.plasmoidItem\.expanded && !!root\.fullRepresentation && !root\.hollow")

    def test_what_others_know_it_by(self):
        """AppletSlot finds the tooltip's area by the wrapper's name."""
        name = re.search(r'objectName: "([^"]+)"', code(OURS))[1]
        self.assertIn(f'"{name}"', (ROOT / "qml/AtomBar/AppletSlot.qml").read_text())

    @unittest.skipUnless(KDES.exists(), "needs plasma-desktop")
    def test_still_what_plasma_expects(self):
        """A Plasma that renames or adds something here (its C++ sets these by name) wants its change brought over to ours."""
        kde, ours = code(KDES), code(OURS)
        self.assertLessEqual(of_root(kde), of_root(ours))
        self.assertLessEqual({"compactRepresentation", "fullRepresentation", "plasmoidItem"}, of_root(kde))
        names = lambda t: set(re.findall(r'objectName: "([^"]+)"', t))
        self.assertEqual(names(kde), names(ours))


if __name__ == "__main__":
    unittest.main()
