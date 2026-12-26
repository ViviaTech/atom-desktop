import QtQuick
import Atom

// The notifications where no status island is on the bar (that one draws them itself, with the quiet apps under them:
// com.viviatech.status).
SheetContent {
    id: news
    implicitWidth: list.implicitWidth
    implicitHeight: list.implicitHeight
    NewsPanel { id: list; anchors.fill: parent; focus: true; pal: news.pal; ui: news.ui; maxHeight: news.maxHeight; active: true }
}
