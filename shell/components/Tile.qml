import QtQuick
import qs.core

// A control panel tile: icon, name and state. Outlined when off, filled with
// the accent (and rounder) when on. `more` shows an arrow that opens the
// tile's own page; a right click does the same.
// Off (`enabled: false`) nothing in it can be pressed, the arrow neither.
//   Tile { icon: "wifi"; label: "Internet"; sub: "Ethernet"; active: true; more: true }
Item {
    id: root

    property string icon
    property string label
    property string sub
    property bool active: false
    property bool more: false
    // Extra content (a slider, a number), placed freely inside the tile's
    // padding; `reserveBottom` / `reserveRight` keep the text clear of it
    default property alias extra: slot.data
    property real reserveBottom: 0
    property real reserveRight: 0

    readonly property color fg: mouse.pressed ? Theme.ink.bg : root.active ? Theme.ink.onAccent : Theme.ink.fg
    readonly property color subColor: mouse.pressed ? Theme.ink.bg : root.active ? Theme.ink.onAccent : Theme.ink.mute

    signal clicked
    signal opened
    signal held      // a long press (the control page starts quick edit)

    // Keyboard (Open.qml): Enter clicks, Shift+Enter opens the tile's page
    // (or starts quick edit, like a long press). A slider inside is marked
    // on its own (Down from the tile).
    readonly property bool kbNav: enabled && !Ui.controlEdit
    function kbClick() { clicked(); }
    function kbAlt() { more ? opened() : held(); }

    opacity: enabled ? 1 : 0.45

    Rectangle {
        anchors.fill: parent
        radius: root.active ? 26 : 16
        color: mouse.pressed ? Theme.ink.fg : root.active ? Theme.ink.accent : mouse.containsMouse && !Ui.controlEdit ? Theme.ink.raised : "transparent"
        border.width: root.active || mouse.pressed ? 0 : 1
        border.color: Theme.ink.line
        Behavior on radius {
            NumberAnimation { duration: Motion.normal; easing.type: Motion.easing }
        }
        Behavior on color {
            ColorAnimation { duration: Motion.fast }
        }
    }

    KeyRing {
        target: root
        radiusOf: root.active ? 26 : 16
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        // A right click opens the tile's page; without one it starts quick
        // edit, like a long press
        onClicked: event => {
            if (event.button !== Qt.RightButton)
                root.clicked();
            else
                root.kbAlt();
        }
        pressAndHoldInterval: 600
        onPressAndHold: root.held()
    }

    Icon {
        x: 14
        y: 13
        name: root.icon
        filled: root.active
        size: 22
        color: root.fg
    }

    // Arrow to the tile's page
    Rectangle {
        visible: root.more
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 8
        width: 30
        height: 30
        radius: 15
        color: arrow.containsMouse ? Qt.alpha(root.fg, 0.14) : "transparent"
        Icon {
            anchors.centerIn: parent
            name: "chevron_right"
            size: 20
            color: root.fg
        }
        MouseArea {
            id: arrow
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.opened()
        }
    }

    Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 14
        anchors.bottomMargin: 14 + root.reserveBottom
        anchors.rightMargin: 14 + root.reserveRight
        spacing: 1

        Txt {
            width: parent.width
            text: root.label
            face: Theme.font.medium
            color: root.fg
        }
        Txt {
            width: parent.width
            visible: text !== ""
            text: root.sub
            caps: true
            color: root.subColor
        }
    }

    Item {
        id: slot
        anchors.fill: parent
        anchors.margins: 14
    }
}
