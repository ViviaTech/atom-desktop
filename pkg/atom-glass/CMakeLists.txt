# atom_glass: the KWin effect that draws Atom's liquid glass over what lies behind its panels (other
# windows included), for clients that ask through the atom_glass_v1 protocol (atom-glass-v1.xml).
# The glass shader is made from qml/Atom/liquid_glass.frag at build time (glass_shader.py), so the
# look lives in one place. Built and installed per user (no root): ./build.sh.
cmake_minimum_required(VERSION 3.22)
project(atom-glass VERSION 0.1 LANGUAGES C CXX)

find_package(ECM 6.0 REQUIRED NO_MODULE)
list(APPEND CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Quick DBus Widgets)
find_package(KWin REQUIRED)
find_package(Python3 REQUIRED COMPONENTS Interpreter)
find_package(WaylandScanner REQUIRED)
find_package(QtWaylandScanner REQUIRED)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)

set(ATOM_GLASS_FRAG ${CMAKE_CURRENT_SOURCE_DIR}/../../qml/Atom/liquid_glass.frag)
add_custom_command(
    OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/atom-glass-shader.h
    COMMAND Python3::Interpreter ${CMAKE_CURRENT_SOURCE_DIR}/glass_shader.py ${ATOM_GLASS_FRAG}
            ${CMAKE_CURRENT_BINARY_DIR}/atom-glass-shader.h
    DEPENDS ${ATOM_GLASS_FRAG} ${CMAKE_CURRENT_SOURCE_DIR}/glass_shader.py ${CMAKE_CURRENT_SOURCE_DIR}/screen.glsl
            ${CMAKE_CURRENT_SOURCE_DIR}/frost.glsl
    VERBATIM)

# the built-in materials (qml/Atom/materials/<id>/, composed into Atom's frame by atom/material_kit.py): their
# window underlays are compiled into the effect; the ones people add come as GLSL files at runtime
set(ATOM_MATERIALS_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../../qml/Atom/materials)
file(GLOB ATOM_MATERIAL_SOURCES CONFIGURE_DEPENDS ${ATOM_MATERIALS_DIR}/*/material.json ${ATOM_MATERIALS_DIR}/*/material.glsl)
add_custom_command(
    OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/atom-material-shader.h
    COMMAND Python3::Interpreter ${CMAKE_CURRENT_SOURCE_DIR}/material_shader.py
            ${CMAKE_CURRENT_BINARY_DIR}/atom-material-shader.h
    DEPENDS ${ATOM_MATERIAL_SOURCES} ${ATOM_MATERIALS_DIR}/frame.frag ${CMAKE_CURRENT_SOURCE_DIR}/material_shader.py
            ${CMAKE_CURRENT_SOURCE_DIR}/screen.glsl ${CMAKE_CURRENT_SOURCE_DIR}/../../atom/material_kit.py
    VERBATIM)

set(atom_glass_SOURCES
    src/main.cpp
    src/compat.h
    src/glasseffect.h src/glasseffect.cpp
    src/guard.h src/guard.cpp
    src/frost.h
    src/material.h src/material.cpp
    src/painter.h src/painter.cpp
    src/protocol.h src/protocol.cpp
    src/screen.h src/screen.cpp
    ${CMAKE_CURRENT_BINARY_DIR}/atom-glass-shader.h
    ${CMAKE_CURRENT_BINARY_DIR}/atom-material-shader.h
)
ecm_add_qtwayland_server_protocol(atom_glass_SOURCES PROTOCOL atom-glass-v1.xml BASENAME atom-glass-v1)

add_library(atom_glass MODULE ${atom_glass_SOURCES})
set_target_properties(atom_glass PROPERTIES PREFIX "")
target_include_directories(atom_glass PRIVATE ${CMAKE_CURRENT_BINARY_DIR} ${CMAKE_CURRENT_SOURCE_DIR}/src)
# (src/compat.h: what differs between KWin's versions)
math(EXPR ATOM_KWIN "${KWin_VERSION_MAJOR} * 10000 + ${KWin_VERSION_MINOR} * 100 + ${KWin_VERSION_PATCH}")
target_compile_definitions(atom_glass PRIVATE ATOM_KWIN=${ATOM_KWIN})
target_link_libraries(atom_glass PRIVATE KWin::kwin Qt6::Core Qt6::Gui ${CMAKE_DL_LIBS})
