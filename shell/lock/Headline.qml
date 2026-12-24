import QtQuick
import QtQuick.Shapes
import qs.core
import qs.components
import qs.services

// Lock style A "Headline" (SomeShell.md section 5): a poster of its own in
// the desktop's paper and ink. The time runs up the left edge, the date and a
// barcode top left, when it locked and what you missed top right, the
// password in the middle, the seconds as a big circle, status lines bottom
// left, the line being sung and the player bottom right.
Item {
    id: root

    required property var page
    readonly property var c: Theme.paper
    readonly property real u: page.u
    // The left edge of the text columns (right of the clock)
    readonly property real col: 20.5 * u

    Rectangle {
        anchors.fill: parent
        z: -1
        color: root.c.bg
    }

    // ── The time, up the left edge ──
    Item {
        id: clockBox
        readonly property real size: 15.5 * root.u
        width: clock.implicitWidth
        height: clock.implicitHeight
        rotation: -90
        // After the turn the box is `height` wide; its glyphs start ~0.2 size in
        x: 1.6 * root.u - (width - height) / 2 - 0.2 * size
        y: (root.height - height) / 2
        opacity: root.page.step(0)

        Digits {
            id: clock
            text: Clock.time
            size: clockBox.size
            face: Theme.font.bold
            color: root.c.fg
        }
    }

    // ── Top left: the date and a barcode ──
    Column {
        x: root.col
        y: 6.6 * root.u
        spacing: 0.8 * root.u
        opacity: root.page.step(1)

        Txt {
            caps: true
            size: Math.max(10, 0.78 * root.u)
            color: root.c.mute
            text: {
                const d = Clock.now;
                const roman = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"];
                const year = d.getFullYear();
                return Qt.locale("en_US").toString(d, "ddd") + " · " + Qt.locale("en_US").toString(d, "dd")
                    + " · " + roman[d.getMonth()] + " · " + root.page.romanYear(year);
            }
        }
        Barcode {
            height: 1.9 * root.u
            unit: root.u
            color: root.c.fg
        }
    }

    // ── Top right: when it locked, and what waits ──
    Column {
        anchors.right: parent.right
        anchors.rightMargin: 7.5 * root.u
        y: 6.6 * root.u
        width: 16 * root.u
        opacity: root.page.step(1)

        Repeater {
            model: [
                "Locked at " + Qt.formatTime(Locker.lockedAt, "HH:mm") + ",",
                root.page.away < 1 ? "just now." : "away " + root.page.away + (root.page.away === 1 ? " minute." : " minutes."),
                root.page.waiting === 0 ? "Nothing missed." : root.page.waiting + (root.page.waiting === 1 ? " new notification." : " new notifications.")
            ]
            Txt {
                required property string modelData
                caps: true
                size: Math.max(10, 0.78 * root.u)
                color: root.c.fg
                text: modelData
                lineHeight: 1.6
            }
        }
        // From which apps
        Txt {
            visible: root.page.waiting > 0
            width: parent.width
            caps: true
            size: Math.max(10, 0.78 * root.u)
            color: root.c.mute
            text: root.page.missedLine
            lineHeight: 1.6
        }
    }

    // ── The middle: who, and the password ──
    Item {
        id: form
        x: root.col
        width: 30 * root.u
        height: formCol.implicitHeight
        // Lifts above the on-screen keys while they show
        y: Math.min((root.height - height) / 2, root.page.keysTop - height - 3 * root.u)

        Column {
            id: formCol
            width: parent.width
            spacing: 2.4 * root.u

            Column {
                spacing: 0.9 * root.u
                opacity: root.page.step(2)
                Txt {
                    text: root.page.user.toUpperCase()
                    size: 2.6 * root.u
                    face: Theme.font.medium
                    color: root.c.fg
                    font.letterSpacing: size * 0.06
                }
                Txt {
                    caps: true
                    size: Math.max(10, 0.78 * root.u)
                    color: root.c.mute
                    text: root.page.host + " · Hyprland"
                }
            }
            PasswordField {
                width: parent.width
                u: root.u
                opacity: root.page.step(3)
                drawn: (root.page.enter - 0.3) / 0.6
                idle: "Enter to unlock" + (Keyboard.code ? " · " + Keyboard.code : "")
            }
        }
    }

    // ── Right: the seconds as a big thin circle ──
    Item {
        id: secs
        readonly property int s: root.page.seconds.getSeconds()
        width: 25 * root.u
        height: width
        anchors.right: parent.right
        anchors.rightMargin: 7.5 * root.u
        anchors.verticalCenter: parent.verticalCenter
        opacity: root.page.step(4) * root.page.low

        property real sweep: s * 6
        Behavior on sweep {
            enabled: secs.s !== 0
            NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic }
        }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.c.line
                strokeWidth: 1
                PathAngleArc {
                    centerX: secs.width / 2
                    centerY: secs.height / 2
                    radiusX: secs.width / 2 - 1
                    radiusY: radiusX
                    startAngle: 0
                    sweepAngle: 360
                }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.c.fg
                strokeWidth: 2
                PathAngleArc {
                    centerX: secs.width / 2
                    centerY: secs.height / 2
                    radiusX: secs.width / 2 - 1
                    radiusY: radiusX
                    startAngle: -90
                    sweepAngle: secs.sweep
                }
            }
        }
        Column {
            anchors.centerIn: parent
            spacing: 0
            Digits {
                anchors.horizontalCenter: parent.horizontalCenter
                text: String(secs.s).padStart(2, "0")
                roll: Motion.fast
                size: 3.8 * root.u
                face: Theme.font.bold
                color: root.c.fg
            }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                caps: true
                size: Math.max(9, 0.7 * root.u)
                color: root.c.mute
                text: "Seconds"
            }
        }
    }

    // ── Bottom left: status, like the poster's verses (network, battery, keyboard) ──
    Column {
        x: root.col
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6.4 * root.u
        opacity: root.page.step(5) * root.page.low

        Txt {
            caps: true
            size: Math.max(10, 0.78 * root.u)
            color: root.c.fg
            lineHeight: 1.6
            text: Network.online ? "Online · " + Network.label + "." : Network.label + "."
        }
        Txt {
            visible: Battery.available
            caps: true
            size: Math.max(10, 0.78 * root.u)
            color: Battery.low ? root.c.error : root.c.fg
            lineHeight: 1.6
            text: "Battery " + Battery.percent + "%" + (Battery.charging ? ", charging." : Battery.full ? ", full." : ".")
        }
        // A click switches the layout
        Txt {
            visible: Keyboard.code !== ""
            caps: true
            size: Math.max(10, 0.78 * root.u)
            color: layoutMouse.containsMouse ? root.c.fg : root.c.mute
            lineHeight: 1.6
            text: "Keyboard " + Keyboard.code + "."
            MouseArea {
                id: layoutMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Keyboard.next();
                    root.forceActiveFocus();
                }
            }
        }
    }

    // ── Bottom right: the line being sung, the player (or the power row while
    // open), then the buttons ──
    LyricLine {
        visible: root.page.lyric !== ""
        anchors.right: parent.right
        anchors.rightMargin: 7.5 * root.u
        anchors.bottom: low.top
        // Two lines fit between the circle and the player
        anchors.bottomMargin: 0.7 * root.u
        width: 25 * root.u
        height: implicitHeight
        fromBottom: true
        align: Text.AlignRight
        line: root.page.lyric
        size: 1.05 * root.u
        tight: true
        color: root.c.fg
        opacity: root.page.step(5) * root.page.low
    }
    Row {
        id: low
        anchors.right: parent.right
        anchors.rightMargin: 7.5 * root.u
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6.4 * root.u
        spacing: 1.4 * root.u
        opacity: root.page.step(5) * root.page.low
        visible: opacity > 0

        LockPlayer {
            visible: Media.active && !root.page.powerOpen
            anchors.verticalCenter: parent.verticalCenter
            u: root.u
        }
        LockControls {
            anchors.verticalCenter: parent.verticalCenter
            page: root.page
        }
    }

    // ── Print marks ──
    Plus { x: root.width - 3 * root.u - width; y: 3 * root.u; size: 1.4 * root.u; color: root.c.mute; opacity: root.page.step(1) }
    Plus { x: root.width - 3 * root.u - width; y: root.height - 3 * root.u - height; size: 1.4 * root.u; color: root.c.mute; opacity: root.page.step(5) * root.page.low }
    Plus { x: root.col - width / 2; y: 12.6 * root.u; size: 1.4 * root.u; color: root.c.mute; opacity: root.page.step(2) }
}
