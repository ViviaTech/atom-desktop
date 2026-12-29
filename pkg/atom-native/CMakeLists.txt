# Atom.Native: the few things the rice shell needs that QML can't do on its own.
#   BlurBehind   KWin's blur under a set of rounded rects of a window, kept in step with a shape that moves
#   InputMask    the part of a window that takes the pointer (the rest lets clicks through to what's below)
#   Bus          one message bus for every widget in the process, whatever QML engine loaded it
#   KRunner      KRunner's place on the bus: its shortcut and the desktop's type-to-search open the launcher's search
#   LogoutPrompt KDE's log-out screen's place on the bus: Ctrl+Alt+Del and the PC's power button open Atom's power page
#   Osd          KDE's pop-up for the volume and the brightness: its calls come to Atom's own
#   DesktopMenu  Atom's entries in the desktop's right-click menu, KDE's own ones behind one of them
#   ScreenReader is a screen reader listening, and which texts on a surface doesn't it hear
#   Gamepad      a game controller as the arrows, Enter, Escape, Tab: the launcher and the power overlay by pad
#   Tray         the apps' tray icons (a StatusNotifierHost) and their menus (DBusMenu), for the status island
#   LiveGlass    KWin draws Atom's liquid glass over what lies behind a window, other windows included
#                (GlassShape; pkg/atom-glass has the KWin effect and the atom_glass_v1 protocol)
#   WindowPicture  a window's live picture with its transparency, from KWin's stream of it (PipeWire)
#   KWinScript   a script KWin runs while we want it: its windows and their places, said on the Bus as they change
#   LockScreenOverlay  lets a dedicated shell surface (KeyboardWindow) stay visible above KWin's lock screen
#   Memory       releases unused JS heap, QML component caches, and glibc arenas back to the OS (`Memory.trim()`)
# Atom.KdeWidgets (a module of its own, where libplasma's headers are): the settings of KDE's widgets, for Atom to draw
#   WidgetSettings  a widget's settings pages, with a page of ours in place of KDE's dialog
#   Controls        what the controls on them are
# And lean.cpp, no QML type: memory settings plasmashell takes on when it loads the module.
# Built and installed per user (no root): ./build.sh puts the module in ~/.local/lib/qt6/qml/Atom/Native,
# which plasmashell finds through QML_IMPORT_PATH (systemd/plasma-plasmashell.service.d/rice.conf).
cmake_minimum_required(VERSION 3.22)
project(atom-native VERSION 0.1 LANGUAGES C CXX)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui GuiPrivate Quick DBus Widgets WaylandClient)
find_package(Python3 REQUIRED COMPONENTS Interpreter)
find_package(dbusmenu-lxqt REQUIRED)
find_package(KF6WindowSystem REQUIRED)
find_package(PkgConfig REQUIRED)
pkg_check_modules(PIPEWIRE REQUIRED IMPORTED_TARGET libpipewire-0.3)
pkg_check_modules(EGL REQUIRED IMPORTED_TARGET egl gl libdrm)
qt_standard_project_setup(REQUIRES 6.8)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

qt_add_qml_module(atomnative
    URI Atom.Native
    VERSION 1.0
    PLUGIN_TARGET atomnative
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Atom/Native
    SOURCES
        src/blurbehind.h src/blurbehind.cpp
        src/inputmask.h src/inputmask.cpp
        src/bus.h src/bus.cpp
        src/mimedata.h
        src/busplace.h
        src/krunner.h src/krunner.cpp
        src/logoutprompt.h src/logoutprompt.cpp
        src/desktopmenu.h src/desktopmenu.cpp
        src/osd.h src/osd.cpp
        src/regions.h src/regions.cpp
        src/tray.h src/tray.cpp
        src/gamepad.h src/gamepad.cpp
        src/windowrest.h
        src/memory.h
        src/screenreader.h
        src/filewatch.h src/filewatch.cpp
        src/liveglass.h src/liveglass.cpp
        src/windowpicture.h src/windowpicture.cpp
        src/kwinscript.h src/kwinscript.cpp
        src/iconwatch.h src/iconwatch.cpp
        src/lockscreenoverlay.h src/lockscreenoverlay.cpp
        src/lean.cpp
)
target_include_directories(atomnative PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src ${CMAKE_CURRENT_BINARY_DIR})

# Live glass: the atom_glass_v1 protocol's client code, and the shader's inputs (their names and sizes) made from
# qml/Atom/liquid_glass.frag, as pkg/atom-glass's KWin effect makes them
set(ATOM_GLASS_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../atom-glass)
set(ATOM_GLASS_FRAG ${CMAKE_CURRENT_SOURCE_DIR}/../../qml/Atom/liquid_glass.frag)
add_custom_command(
    OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/atom-glass-shader.h
    COMMAND Python3::Interpreter ${ATOM_GLASS_DIR}/glass_shader.py ${ATOM_GLASS_FRAG} ${CMAKE_CURRENT_BINARY_DIR}/atom-glass-shader.h
    DEPENDS ${ATOM_GLASS_FRAG} ${ATOM_GLASS_DIR}/glass_shader.py
    VERBATIM)
target_sources(atomnative PRIVATE ${CMAKE_CURRENT_BINARY_DIR}/atom-glass-shader.h)
qt6_generate_wayland_protocol_client_sources(atomnative PRIVATE_CODE FILES
    ${ATOM_GLASS_DIR}/atom-glass-v1.xml
    ${CMAKE_CURRENT_SOURCE_DIR}/kde-lockscreen-overlay-v1.xml
)
target_link_libraries(atomnative PRIVATE Qt6::Core Qt6::Gui Qt6::GuiPrivate Qt6::WaylandClient Qt6::Quick Qt6::DBus Qt6::Widgets KF6::WindowSystem dbusmenu-lxqt
                      PkgConfig::PIPEWIRE PkgConfig::EGL)

find_package(Plasma QUIET)
find_package(PlasmaQuick QUIET)
if(Plasma_FOUND AND PlasmaQuick_FOUND)
    qt_add_qml_module(atomkdewidgets
        URI Atom.KdeWidgets
        VERSION 1.0
        PLUGIN_TARGET atomkdewidgets
        OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Atom/KdeWidgets
        SOURCES src/widgetsettings.h src/widgetsettings.cpp
    )
    target_include_directories(atomkdewidgets PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
    target_link_libraries(atomkdewidgets PRIVATE Qt6::Core Qt6::Gui Qt6::Widgets Qt6::Quick Plasma::Plasma Plasma::PlasmaQuick)
else()
    message(WARNING "no libplasma: the settings of KDE's widgets can't be shown")
endif()
