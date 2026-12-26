"""What the keyboards Atom lights can do (bin/rgb.py lights them; atom/options declares their settings from this).

Automatic follows a screen's palette (`follow`: "lead" is the screen that drives the theme) with a style; by hand it's an
effect with its own colours."""

DEVICES = {"laptop": "the laptop's keyboard", "razer": "the Razer keyboard"}
MODES = {"auto": "Automatic", "manual": "By hand"}
# effects each keyboard does by hand: (id, name, colours it takes)
EFFECTS = {
    "laptop": [("static", "Static", 1), ("breathe", "Breathe", 2), ("pulse", "Pulse", 1),
               ("spectrum", "Spectrum", 0), ("wave", "Rainbow wave", 0)],
    "razer": [("static", "Static", 1), ("gradient", "Gradient", 2), ("breathe", "Breathe", 2),
              ("starlight", "Starlight", 2), ("reactive", "Reactive", 1), ("spectrum", "Spectrum", 0),
              ("wave", "Rainbow wave", 0)],
}
# Automatic: the style -> the effect it runs and the accents it takes
STYLES = {"solid": ("static", ("primary",)), "gradient": ("gradient", ("primary", "tertiary")),
          "breathe": ("breathe", ("primary", "tertiary")), "starlight": ("starlight", ("primary", "tertiary"))}
STYLE_NAMES = {"solid": "Solid", "gradient": "Gradient", "breathe": "Breathe", "starlight": "Starlight"}
DEVICE_STYLES = {"laptop": ["solid", "breathe"], "razer": ["gradient", "solid", "breathe", "starlight"]}
# as Atom has them; "" follows the laptop's own screen where there is one
START = {
    "laptop": {"mode": "auto", "style": "solid", "follow": "", "effect": "static",
               "colour": "#7aa2f7", "colour2": "#bb9af7", "brightness": 33, "on": True},
    "razer": {"mode": "auto", "style": "gradient", "follow": "lead", "effect": "static",
              "colour": "#7aa2f7", "colour2": "#bb9af7", "brightness": 80, "on": True},
}
