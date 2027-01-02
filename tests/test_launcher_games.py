"""The launcher's Games page: how a library stands on its shelf (a few games in the middle, more in rows, many scroll), what the keys and
the pointer do there, and that the title never moves between the two."""
import unittest

from tests.qmljs import RUNNER, passes


@unittest.skipUnless(RUNNER, "needs Qt's qmltestrunner")
class GamesPage(unittest.TestCase):
    def test_the_page(self):
        text = passes(self, "tst_launcher_games.qml")
        for bad in ("TypeError", "ReferenceError", "Binding loop"):
            self.assertNotIn(bad, text)


if __name__ == "__main__":
    unittest.main()
