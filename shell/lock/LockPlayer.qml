import QtQuick
import qs.core
import qs.components
import qs.services

// The player on the lock page: the cover with its progress ring, the title
// and artist, previous / play / next.
Row {
    id: root

    property real u: 10
    property real size: 4.4 * u
    property real textSize: Math.max(12, 1.05 * u)
    property bool buttons: true
    readonly property var c: Theme.paper

    spacing: 1.4 * u

    CoverRing {
        anchors.verticalCenter: parent.verticalCenter
        size: root.size
        ring: Math.max(2, 0.12 * root.u)
        gap: Math.max(2, 0.18 * root.u)
        disc: root.c.raised
        track: root.c.line
        fill: root.c.fg
    }
    Column {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(14 * root.u, Math.max(titleTxt.implicitWidth, artistTxt.implicitWidth))
        Txt {
            id: titleTxt
            width: parent.width
            text: Media.title
            size: root.textSize
            face: Theme.font.medium
            color: root.c.fg
        }
        Txt {
            id: artistTxt
            width: parent.width
            visible: text !== ""
            text: Media.artist
            size: root.textSize
            color: root.c.mute
        }
    }
    Row {
        visible: root.buttons
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0.5 * root.u
        LockButton {
            u: root.u
            icon: "skip_previous"
            onClicked: Media.previous()
        }
        LockButton {
            u: root.u
            icon: Media.playing ? "pause" : "play_arrow"
            on: true
            onClicked: Media.toggle()
        }
        LockButton {
            u: root.u
            icon: "skip_next"
            onClicked: Media.next()
        }
    }
}
