// The desktop a new Plasma profile starts with, or System Settings' "Desktop and window layout" for this global
// theme: Atom's taskbar (the template `rice.py install` writes, atom/bar.py layout_template(): a bar on the main
// screen; the other screens get theirs from atom-plasma-displayd). Without the template, Plasma's own panel.
if (!loadTemplate("com.viviatech.bar.taskbar"))
    loadTemplate("org.kde.plasma.desktop.defaultPanel")

var desktops = desktopsForActivity(currentActivity())
for (var i = 0; i < desktops.length; i++)
    desktops[i].wallpaperPlugin = "org.kde.image"
