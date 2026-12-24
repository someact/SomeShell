import QtQuick
import qs.core
import qs.components
import qs.services

// The password on the lock page: a label, the dots on a hairline and one
// line that says what happens. Typing goes to Locker (LockPage); this only
// draws it, and shakes after a wrong try.
Item {
    id: root

    property real u: 10
    property var c: Theme.paper
    property bool centered: false
    property string label: "Password"
    property string idle: "Enter to unlock"
    // Beside the caption, on the right
    property string corner: ""
    // How far the hairline has drawn itself, 0..1
    property real drawn: 1

    readonly property bool wrongNow: Locker.fails > 0 && Locker.password === "" && !Locker.checking
    readonly property real capSize: Math.max(10, 0.78 * u)

    implicitHeight: col.implicitHeight

    property real shake: 0
    transform: Translate { x: root.shake }
    Connections {
        target: Locker
        function onWrongTickChanged() { shaking.restart(); }
    }
    SequentialAnimation {
        id: shaking
        readonly property real d: 1.1 * root.u
        NumberAnimation { target: root; property: "shake"; to: -shaking.d; duration: 60 }
        NumberAnimation { target: root; property: "shake"; to: shaking.d; duration: 80 }
        NumberAnimation { target: root; property: "shake"; to: -shaking.d; duration: 80 }
        NumberAnimation { target: root; property: "shake"; to: shaking.d * 0.6; duration: 80 }
        NumberAnimation { target: root; property: "shake"; to: 0; duration: 100; easing.type: Easing.OutCubic }
    }

    Column {
        id: col
        width: parent.width
        spacing: 0.9 * root.u

        Txt {
            visible: root.label !== ""
            caps: true
            size: root.capSize
            color: root.c.mute
            text: root.label
        }

        // The dots: one per letter, each pops in alone. A password longer
        // than the line keeps its end in view
        Item {
            id: well
            width: parent.width
            height: 2.2 * root.u
            clip: true
            Row {
                id: dots
                readonly property real room: well.width - width
                x: root.centered ? Math.min(room / 2, room) : Math.min(0, room)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0.9 * root.u
                Repeater {
                    // Fixed: a model that counts makes every dot anew on each key
                    model: 64
                    Rectangle {
                        required property int index
                        readonly property bool on: index < Locker.password.length
                        visible: on
                        width: 0.85 * root.u
                        height: width
                        radius: width / 2
                        color: root.c.fg
                        scale: on ? 1 : 0
                        Behavior on scale {
                            enabled: Locker.password.length > 0
                            NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 2.5 }
                        }
                    }
                }
            }
            // While PAM checks: the dots breathe
            SequentialAnimation on opacity {
                running: Locker.checking
                loops: Animation.Infinite
                alwaysRunToEnd: true
                NumberAnimation { to: 0.35; duration: 380 }
                NumberAnimation { to: 1; duration: 380 }
            }
        }

        // The hairline: red after a wrong try
        Item {
            width: parent.width
            height: 1
            Rectangle {
                anchors.fill: parent
                color: root.c.line
            }
            Rectangle {
                height: parent.height
                width: parent.width * Math.max(0, Math.min(1, root.drawn))
                color: root.wrongNow ? root.c.error : root.c.fg
                Behavior on color { ColorAnimation { duration: 150 } }
            }
        }

        Item {
            width: parent.width
            height: note.implicitHeight
            Txt {
                id: note
                caps: true
                size: root.capSize
                color: root.wrongNow || Keyboard.caps ? root.c.error : root.c.mute
                text: Locker.checking ? "Checking"
                    : Keyboard.caps ? "Caps Lock is on"
                    : root.wrongNow ? "Wrong · try again · " + String(Locker.fails).padStart(2, "0")
                    : root.idle
            }
            Txt {
                anchors.right: parent.right
                caps: true
                size: root.capSize
                color: root.c.mute
                text: root.corner
            }
        }
    }
}
