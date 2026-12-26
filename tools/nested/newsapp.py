#!/usr/bin/env python3
"""A pretend app for the nested session's bus: it sends notifications (with a reply, with buttons) and runs file jobs, and
prints what comes back ("news reply 3 on my way", "news action 3 read", "news closed 3 2", "job pause copy", ...), so a test
can see that a button really reaches the app. It must keep running: Plasma takes a notification's buttons away once its app
has gone.

It reads one JSON object a line from a FIFO:
  {"say": "ana1", "app": "ZapZap", "icon": "...", "title": "Ana", "text": "...", "reply": true, "buttons": {"read": "Mark as read"}}
      (also "entry", "sound", "default": true, "critical": true, "timeout": ms)
  {"take": "ana1"}      the app takes it back
  {"hush": true}        it asks for no notifications
  {"job": "copy", "title": "Copying", "app": "Dolphin", "icon": "system-file-manager", ...}    a new job; the rest goes to update
  {"update": "copy", "processedBytes": 1, "totalBytes": 2, "speed": 3, "percent": 50, "descriptionValue1": "/a", "destUrl": "file:///b"}
  {"end": "copy", "error": 0, "text": ""}

  newsapp.py FIFO        (only on the nested bus: it refuses the user's own session)
"""
import json
import os
import sys
import threading

import dbus
import dbus.mainloop.glib
from gi.repository import GLib

NOTE = "org.freedesktop.Notifications"
VIEW = "org.kde.JobViewV3"


def say(*a):
    print(*a, flush=True)


def main():
    if f"/run/user/{os.getuid()}/bus" in os.environ.get("DBUS_SESSION_BUS_ADDRESS", ""):
        sys.exit("newsapp.py: only for a nested session's bus")
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    notes = dbus.Interface(bus.get_object(NOTE, "/org/freedesktop/Notifications"), NOTE)
    ids, jobs = {}, {}
    name = lambda i: next((k for k, v in ids.items() if v == i), i)
    bus.add_signal_receiver(lambda i, text: say("news reply", name(i), text), "NotificationReplied", NOTE)
    bus.add_signal_receiver(lambda i, key: say("news action", name(i), key), "ActionInvoked", NOTE)
    bus.add_signal_receiver(lambda i, why: say("news closed", name(i), int(why)), "NotificationClosed", NOTE)

    def do(m):
        if "say" in m:
            actions = []
            if m.get("default"):
                actions += ["default", "Open"]
            if m.get("reply"):
                actions += ["inline-reply", "Reply"]
            for k, v in m.get("buttons", {}).items():
                actions += [k, v]
            hints = {"urgency": dbus.Byte(2 if m.get("critical") else 1)}
            if m.get("sound"):
                hints["sound-name"] = m["sound"]
            if m.get("entry"):
                hints["desktop-entry"] = m["entry"]
            ids[m["say"]] = notes.Notify(m.get("app", ""), 0, m.get("icon", ""), m.get("title", ""), m.get("text", ""),
                                         dbus.Array(actions, signature="s"), dbus.Dictionary(hints, signature="sv"), m.get("timeout", -1))
            say("news sent", m["say"], ids[m["say"]])
        elif "hush" in m:       # (as a presentation does; it holds while this app runs)
            notes.Inhibit("org.kde.dolphin", "Presenting", dbus.Dictionary({}, signature="sv"))
        elif "take" in m:
            notes.CloseNotification(ids[m["take"]])
        elif "job" in m:
            hints = {"application-display-name": m.pop("app", "Dolphin"), "application-icon-name": m.pop("icon", "system-file-manager"),
                     "title": m.pop("title", "Copying"), "immediate": True}
            server = dbus.Interface(bus.get_object("org.kde.JobViewServer", "/JobViewServer"), "org.kde.JobViewServerV2")
            key = m.pop("job")
            path = server.requestView(m.pop("entry", ""), m.pop("can", 3), dbus.Dictionary(hints, signature="sv"))
            jobs[key] = dbus.Interface(bus.get_object("org.kde.JobViewServer", path), VIEW)
            for sig, word in (("suspendRequested", "pause"), ("resumeRequested", "resume"), ("cancelRequested", "stop")):
                bus.add_signal_receiver(lambda k=key, w=word: asked(k, w), sig, VIEW, path=path)
            update(key, m)
            say("job started", key)
        elif "update" in m:
            update(m.pop("update"), m)
        elif "end" in m:
            end(m["end"], m.get("error", 0), m.get("text", ""))

    def update(key, m):
        big = {"processedBytes", "totalBytes", "speed", "processedFiles", "totalFiles", "elapsedTime"}
        jobs[key].update(dbus.Dictionary({k: dbus.UInt64(v) if k in big else dbus.UInt32(v) if k == "percent" else v for k, v in m.items()}, signature="sv"))

    def end(key, error, text):
        if key in jobs:
            jobs.pop(key).terminate(dbus.UInt32(error), text, dbus.Dictionary({}, signature="sv"))
            say("job ended", key)

    def asked(key, word):       # (as Dolphin does: a paused job says so, a stopped one ends, by the user)
        say("job", word, key)
        if word == "stop":
            end(key, 1, "")
        else:
            update(key, {"suspended": word == "pause"})

    def read():
        while True:
            with open(sys.argv[1]) as f:
                for line in f:
                    if line.strip():
                        GLib.idle_add(lambda m=json.loads(line): do(m) and False)

    threading.Thread(target=read, daemon=True).start()
    say("news ready")
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
