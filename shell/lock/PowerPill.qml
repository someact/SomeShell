import QtQuick
import qs.core
import qs.components

// A rounded outlined button with a caption on the lock page (the power
// row), as on the SDDM page; pressing inverts it.
Item {
    id: root
    property real u: 10
    property string label
    signal clicked

    readonly property var c: Theme.paper
    readonly property bool down: mouse.pressed
    width: text.implicitWidth + 2.4 * u
    // At least 40 px: a finger target
    height: Math.max(40, 2.6 * u)

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.down ? root.c.fg : mouse.containsMouse ? root.c.raised : "transparent"
        border.width: 1
        border.color: root.down ? root.c.fg : root.c.line
    }
    Txt {
        id: text
        anchors.centerIn: parent
        text: root.label
        caps: true
        size: Math.max(10, 0.78 * root.u)
        color: root.down ? root.c.bg : root.c.fg
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
