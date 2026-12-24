#!/usr/bin/env python3
"""What a screen reader gets from the desktop shell, in a nested session (tools/nested/test-reader.sh): the same tree and the
same announcements Orca reads, through AT-SPI.

  reader.py tree              everything that shows, one line each: role, name, value, state
  reader.py nameless          the buttons, switches, sliders and fields that show with no name (nothing printed = none)
  reader.py listen FILE       what it's told as it happens ("say TEXT"), a line each, until it's killed
"""
import os
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib  # noqa: E402

PRESSED = {"push button", "button", "toggle button", "switch", "check box", "radio button", "slider", "text", "entry", "page tab", "link",
           "menu item", "list item", "combo box", "spin button"}
WHO = os.environ.get("ATOM_READER_APP", "plasma")      # another app: its name's start
SHOWN = {Atspi.StateType.FOCUSED: "focused", Atspi.StateType.CHECKED: "on", Atspi.StateType.PRESSED: "on",
         Atspi.StateType.EXPANDED: "open", Atspi.StateType.SELECTED: "selected"}


def shell():
    desk = Atspi.get_desktop(0)
    for _ in range(40):
        for i in range(desk.get_child_count()):
            app = desk.get_child_at_index(i)
            if app and (app.get_name() or "").lower().startswith(WHO):
                return app
        time.sleep(0.25)
    sys.exit("reader: the shell isn't on the accessibility bus")


def showing(node, states):
    if not (states.contains(Atspi.StateType.SHOWING) and states.contains(Atspi.StateType.VISIBLE)):
        return False
    try:
        box = node.get_extents(Atspi.CoordType.WINDOW)
    except GLib.Error:
        return True
    return box.width > 0 and box.height > 0


def walk(node, depth=0):
    try:
        states, role = node.get_state_set(), node.get_role_name()
        if depth > 1 and not showing(node, states):
            return
        yield depth, node, role, states
        for i in range(node.get_child_count()):
            child = node.get_child_at_index(i)
            if child:
                yield from walk(child, depth + 1)
    except GLib.Error:
        return          # it went meanwhile


def line(node, role, states):
    out = f'{role} "{node.get_name() or ""}"'
    if about := node.get_description():
        out += f" ({about})"
    if value := node.get_value_iface():
        out += f" = {value.get_current_value():g}"
    if said := [w for s, w in SHOWN.items() if states.contains(s)]:
        out += " [" + ", ".join(dict.fromkeys(said)) + "]"
    return out


def nameless(node, role, states):
    return role in PRESSED and not (node.get_name() or "").strip() and states.contains(Atspi.StateType.ENABLED)


def path(node):
    """Where it is: the named things around it."""
    out, up = [], node.get_parent()
    while up and len(out) < 4:
        if up.get_name():
            out.append(up.get_name())
        up = up.get_parent()
    return " < ".join(out) or "nowhere"


def main():
    what = sys.argv[1] if len(sys.argv) > 1 else "tree"
    if what == "listen":
        with open(sys.argv[2], "a", buffering=1) as f:
            def heard(event):
                f.write(f"say {event.any_data}\n")
            listener = Atspi.EventListener.new(heard)
            listener.register("object:announcement")
            Atspi.event_main()
        return
    for depth, node, role, states in walk(shell()):
        if what == "tree":
            print("  " * depth + line(node, role, states))
        elif nameless(node, role, states):
            box = node.get_extents(Atspi.CoordType.WINDOW)
            print(f"{role} {box.width}x{box.height} at {box.x},{box.y} in: {path(node)}")


main()
