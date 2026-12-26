"""What Game Keeper does by itself: the settings gamekeeper.* (atom/options/table.py says what each is). A game handed over to it
may say otherwise for GAME_OPTIONS, in its profile's section."""
from .. import options

GAME_OPTIONS = ("performance", "session_log", "fps_log")


def load():
    """{option: value}, as they are."""
    return options.section("gamekeeper")
