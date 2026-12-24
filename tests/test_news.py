"""What the notifications say (qml/Atom/news.js), offscreen with qmltestrunner: whose icon, how long ago, what a running copy
is doing, how the messages group by app, and a cleared app coming back exactly as it was (tests/qml/tst_news.qml). The cards
and the list themselves run nested in tools/nested/test-news.sh."""
import unittest

from tests.test_control_levels import RUNNER, run


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class News(unittest.TestCase):
    def test_news(self):
        out = run("tst_news.qml")
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])


if __name__ == "__main__":
    unittest.main()
