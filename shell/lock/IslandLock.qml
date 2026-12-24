import QtQuick
import qs.core
import qs.components
import qs.services

// Lock style B "Island" (SomeShell.md section 5): the desktop stays, under a
// veil of paper, and the island grows into a big tab with the time and the
// password. A small tab keeps the layout and the battery, the player waits
// at the other edge. Unlocking lifts the veil and shrinks the tab back to
// the resting island, so the lock reads as one more island state. The Dock
// style's island is at the bottom: there it all hangs upside down.
Item {
    id: root

    required property var page
    readonly property var c: Theme.ink
    readonly property real u: page.u
    readonly property real capSize: Math.max(10, 0.78 * u)

    readonly property bool docked: Desktop.style === "dock"
    readonly property bool ears: Desktop.style === "notch"
    readonly property real gap: ears ? 0 : Theme.shape.floatGap

    // Grown: from the first frame until the unlock
    property bool grown: false
    Component.onCompleted: grown = Qt.binding(() => !Locker.opening)

    // ── The desktop, veiled ──
    Rectangle {
        anchors.fill: parent
        color: Theme.paper.bg
    }
    Image {
        id: wall
        readonly property string path: Wallpaper.stillFor(root.page.monitor)
        anchors.fill: parent
        source: Paths.url(path)
        sourceSize: Qt.size(root.width, root.height)
        fillMode: WallSettings.fillFor(Wallpaper.pathFor(root.page.monitor))
        asynchronous: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
    }
    Rectangle {
        anchors.fill: parent
        color: Theme.paper.bg
        opacity: 0.55 * Math.min(1, root.page.enter * 1.5) * (1 - root.page.leaveAnim)
    }

    // ── The island ──
    Item {
        id: tab
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.grown ? 36 * root.u : rest.implicitWidth + 36
        height: root.grown ? inside.implicitHeight + 4.8 * root.u : Theme.shape.band
        // On-screen keys take the bottom: a docked tab stays above them
        y: root.docked ? root.page.keysTop - height - root.gap : root.gap

        Behavior on width {
            SpringAnimation { spring: Motion.springStrength; damping: Motion.springDamping; mass: Motion.springMass; epsilon: 0.25 }
        }
        Behavior on height {
            SpringAnimation { spring: Motion.springStrength; damping: Motion.springDamping; mass: Motion.springMass; epsilon: 0.25 }
        }

        Rectangle {
            anchors.fill: parent
            color: root.c.bg
            clip: true
            // Follows the size, so the corners do not jump ahead of the shape
            readonly property real small: root.ears ? Theme.shape.restRadius : Theme.shape.band / 2
            readonly property real r: Math.min(height / 2, small + (2.6 * root.u - small)
                * Math.max(0, Math.min(1, (height - Theme.shape.band) / (12 * root.u))))
            topLeftRadius: root.ears ? 0 : r
            topRightRadius: root.ears ? 0 : r
            bottomLeftRadius: r
            bottomRightRadius: r

            Column {
                id: inside
                anchors.horizontalCenter: parent.horizontalCenter
                y: 2.4 * root.u
                width: 30.8 * root.u
                spacing: 1.6 * root.u
                // Gone before the shape cuts into it
                opacity: root.page.step(1) * shown
                property real shown: root.grown ? 1 : 0
                Behavior on shown { NumberAnimation { duration: Motion.quick } }

                Item {
                    width: parent.width
                    height: 1.6 * root.capSize
                    Txt { caps: true; size: root.capSize; color: root.c.mute; text: "Locked " + Qt.formatTime(Locker.lockedAt, "HH:mm") }
                    Txt {
                        anchors.right: parent.right
                        caps: true
                        size: root.capSize
                        color: root.c.mute
                        text: Qt.locale("en_US").toString(Clock.now, "ddd dd MMM")
                    }
                }
                Digits {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Clock.time
                    size: 8.4 * root.u
                    color: root.c.fg
                }
                PasswordField {
                    width: parent.width
                    u: root.u
                    c: root.c
                    centered: true
                    label: ""
                    idle: "Password · Enter"
                    corner: root.page.user
                    drawn: (root.page.enter - 0.3) / 0.6
                }
                // What you missed, by app
                Txt {
                    visible: root.page.waiting > 0
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    caps: true
                    size: root.capSize
                    color: root.c.fg
                    text: root.page.missedLine
                }
            }

            // The resting island, as the tab shrinks into it
            Row {
                id: rest
                anchors.centerIn: parent
                spacing: 12
                opacity: root.page.leaveAnim
                Digits {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Clock.time
                    size: Theme.font.title
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Clock.day
                    caps: true
                    color: root.c.mute
                }
            }
        }
        Ear { visible: root.ears; x: -size }
        Ear { visible: root.ears; flip: true; x: tab.width }
    }

    // ── The tray's corner: layout, network, battery ──
    Item {
        anchors.right: parent.right
        anchors.rightMargin: root.ears ? 0 : 16
        y: root.ears ? 0 : 8
        width: facts.implicitWidth + 34
        height: Theme.shape.band
        opacity: root.page.step(2)
        Rectangle {
            anchors.fill: parent
            color: root.c.bg
            radius: root.ears ? 0 : height / 2
            bottomLeftRadius: root.ears ? Theme.shape.restRadius : height / 2
        }
        Ear { visible: root.ears; x: -size }
        Row {
            id: facts
            anchors.centerIn: parent
            spacing: 14
            Txt {
                visible: Keyboard.code !== ""
                anchors.verticalCenter: parent.verticalCenter
                caps: true
                text: Keyboard.code
                // A click switches the layout
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -12
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Keyboard.next();
                        root.page.forceActiveFocus();
                    }
                }
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                caps: true
                color: Network.online ? root.c.fg : root.c.mute
                text: Network.online ? "Online" : "Offline"
            }
            Txt {
                visible: Battery.available
                anchors.verticalCenter: parent.verticalCenter
                caps: true
                color: Battery.low ? root.c.error : root.c.fg
                text: Battery.percent + "%" + (Battery.charging ? " +" : "")
            }
        }
    }

    // ── The player, a pill at the other edge, the line being sung by it ──
    readonly property real farY: docked ? 7 * u : height - 4 * u - pill.height
    LyricLine {
        visible: root.page.lyric !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.docked ? pill.y + pill.height + 1.6 * root.u : pill.y - height - 1.6 * root.u
        width: 60 * root.u
        height: implicitHeight
        fromBottom: !root.docked
        align: Text.AlignHCenter
        line: root.page.lyric
        size: 1.9 * root.u
        color: Theme.paper.fg
        opacity: root.page.step(4) * (root.docked ? 1 : root.page.low)
    }
    Rectangle {
        id: pill
        visible: Media.active && opacity > 0
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.farY
        width: player.implicitWidth + 2.4 * root.u
        height: player.implicitHeight + 1.6 * root.u
        radius: height / 2
        color: Theme.paper.bg
        border.width: 1
        border.color: Theme.paper.line
        opacity: root.page.step(3) * (root.docked ? 1 : root.page.low)
        LockPlayer {
            id: player
            anchors.centerIn: parent
            u: root.u
            size: 3.2 * root.u
            textSize: Math.max(12, 0.95 * root.u)
        }
    }

    LockControls {
        page: root.page
        anchors.right: parent.right
        anchors.rightMargin: 2.4 * root.u
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2.4 * root.u
        opacity: root.page.step(4) * root.page.low
        visible: opacity > 0
    }
}
