"""The Customize page's words for what every choice has in common come from one place (qml/Rice/Words.js)."""
import re
import unittest
from pathlib import Path

THEME = Path(__file__).resolve().parent.parent / "plasmoids/com.viviatech.launcher/contents/ui/theme"


class Words(unittest.TestCase):
    def test_a_choice_is_used_and_a_usual_value_is_normal(self):
        """No page has a word of its own for "choose this one" (an `act`) or for the value something has by itself."""
        own = re.compile(r'\bact: [^\n]*"(Use( this[^"]*| it)?|In use|Choose|Load|Wear it|Switch to it|Set on[^"]*|Follow it)"'
                         r'|\bdefLabel\b|"(Standard|Default|Usual|Its own)"|"[^"\n]*\b[Pp]reset\b[^"\n]*"')
        for f in sorted(THEME.glob("*.qml")):
            for n, line in enumerate(f.read_text().splitlines(), 1):
                if m := own.search(line.partition("// ")[0]):
                    self.fail(f"{f.name}:{n}: {m.group(0)} (Words.use(chosen), Words.normal, \"look\")")
