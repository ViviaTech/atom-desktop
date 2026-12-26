"""The taskbar's buttons: one widget (`plasmoids/com.viviatech.button`), many buttons, and none needs a widget of its own.

A button is an add-on's thing of the kind "button" (docs/ADDONS.md): what it's called, its icon and what a click does. Atom's own
are in modules/atom/addon.json. On a bar it's the widget with `button` = the thing's name ("tv_focus/focus") in its config, and it
finds the thing by itself (Rice Things); a bar's template and the catalog (atom/widgets.py) call it `com.viviatech.button#tv_focus/focus`."""
WIDGET = "com.viviatech.button"


def key(widget_id):
    """The button's name in a widget's id on the shelf or in a template ("" when it isn't a button's)."""
    name, _, k = str(widget_id).partition("#")
    return k if name == WIDGET else ""


def named(plugin, button=""):
    """A widget's name in a template: its plugin, and for a button which one it is."""
    return f"{plugin}#{button}" if plugin == WIDGET and button else plugin
