"""What the notifications say (qml/Atom/news.js), offscreen with qmltestrunner: whose icon, how long ago, what a running copy
is doing, how the messages group by app, and a cleared app coming back exactly as it was (tests/qml/tst_news.qml). The cards
and the list themselves run nested in tools/nested/test-news.sh."""
import unittest

from tests.qmljs import RUNNER, passes


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class News(unittest.TestCase):
    def test_news(self):
        passes(self, "tst_news.qml")


if __name__ == "__main__":
    unittest.main()
