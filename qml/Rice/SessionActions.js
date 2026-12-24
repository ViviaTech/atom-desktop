.pragma library
// The session's actions, for the power page. Those that end the session (`confirms`) it confirms itself (a countdown ring,
// Esc cancels) and then runs `now`: bin/power.py, which has KDE's org.kde.Shutdown do it (apps are asked to close as usual)
// and sees to it that the PC really goes off; where that can't run, KDE is asked directly. The others run `cmd` at once.
// `doing` is what the countdown says. `needs`: only where the PC can (Session.CAN says what: {"hibernate", "switch",
// "others": who else is logged in}). tone: the colour a control lights up in (the calm ones the screen's accents, the ones
// that end the session warm).
//
//   import Rice   (the module names it Session)          Session.pick(can), a.id, a.cmd

var POWER = "python3 ~/.config/plasma-rice/bin/power.py ";
var KDE = " || qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.";
var CAN = POWER + "can";

var ALL = [
    { id: "lock",      icon: "lock",               label: "Lock",        tone: "primary",   cmd: "loginctl lock-session" },
    { id: "switch",    icon: "switch_account",     label: "Switch user", tone: "primary",   cmd: POWER + "switch", needs: "switch" },
    { id: "sleep",     icon: "bedtime",            label: "Sleep",       tone: "tertiary",  cmd: POWER + "sleep || systemctl suspend" },
    { id: "hibernate", icon: "ac_unit",            label: "Hibernate",   tone: "tertiary",  cmd: POWER + "hibernate || systemctl hibernate", needs: "hibernate" },
    { id: "logout",    icon: "logout",             label: "Log out",     tone: "secondary", confirms: true, now: POWER + "logout" + KDE + "logout", doing: "Logging out" },
    { id: "reboot",    icon: "restart_alt",        label: "Restart",     tone: "warn",      confirms: true, now: POWER + "reboot" + KDE + "logoutAndReboot", doing: "Restarting", pcOff: true },
    { id: "shutdown",  icon: "power_settings_new", label: "Shut down",   tone: "bad",       confirms: true, now: POWER + "shutdown" + KDE + "logoutAndShutdown", doing: "Shutting down", pcOff: true },
];

// the ones this PC can do, in the list's order
function pick(can) {
    return ALL.filter(function (a) { return !a.needs || !!(can && can[a.needs]); });
}
