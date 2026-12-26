import QtQuick
import Rice

// One layer of a LensPage's lens, cut to the grid or the body the focus is in: its glow (goes under the page's
// content) or its ring (over it). What's put inside rides on the focused part.
Item {
    id: ll
    required property LensPage page
    property string part: "ring"            // glow | ring
    default property alias extras: marks.extras
    y: page.lensClipActive ? page.lensClipY : 0
    width: page.width
    height: page.lensClipActive ? page.lensClipH : page.height
    clip: page.lensClipActive
    SelectorLayer {
        id: marks
        selector: ll.page.selector
        visible: ll.page.active && !!ll.page.focused && ll.page.lensValid
        y: -ll.y
        width: ll.page.width; height: ll.page.height
        part: ll.part
        ink: ll.page.look.fg; line: ll.page.d(2.5)
        glow: C.alpha(ll.page.look.primary, 0.55); blur: ll.page.d(30); spread: ll.page.d(2)
    }
}
