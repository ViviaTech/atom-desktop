import QtQuick
import Rice

// This screen's palette (RicePalette) with the module's own colour, which its manifest puts in every palette
// (module.json "colours"): pal.claude.
RicePalette {
    readonly property color claude: values.claude ?? "#d97757"
}
