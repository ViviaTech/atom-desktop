import QtQuick
import Rice

// How many unseen things an app has, on the corner of its icon: a dot for one, then the number (the status island's apps with news, the pinned apps).
// Its own middle goes where whoever has it says.
Item {
    id: news
    required property RicePalette pal
    property int count: 0
    property real ui: 1
    readonly property bool one: news.count < 2
    function u(n) { return Math.round(n * news.ui) }
    visible: news.count > 0
    height: news.u(news.one ? 8 : 13)
    width: news.one ? height : Math.max(height, said.implicitWidth + news.u(6))
    Rectangle {     // (a dark edge, so it stands apart from what's under it)
        anchors.centerIn: parent
        width: news.width + news.u(3); height: news.height + news.u(3); radius: height / 2
        color: news.pal.surfaceLowest
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: news.pal.primary
        Text {
            id: said
            anchors.centerIn: parent
            visible: !news.one
            text: news.count > 9 ? "9+" : news.count
            color: news.pal.primaryInk
            font { family: Tokens.font.ui; weight: Font.Bold; pixelSize: news.u(9.5) }
        }
    }
}
