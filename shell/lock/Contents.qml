import QtQuick
import qs.core
import qs.components
import qs.services

// Lock style C "Contents page" (SomeShell.md section 5): a magazine's
// contents page in the desktop's paper and ink. A masthead with the day of
// the year as the issue number, four numbered columns (you, the password,
// what plays, the machine) and the time huge across the bottom, cut off by
// the screen's edge.
Item {
    id: root

    required property var page
    readonly property var c: Theme.paper
    readonly property real u: page.u
    readonly property real side: 4 * u
    readonly property real capSize: Math.max(10, 0.78 * u)
    readonly property date now: Clock.now

    Rectangle {
        anchors.fill: parent
        z: -1
        color: root.c.bg
    }

    component Cap: Txt {
        caps: true
        size: root.capSize
        color: root.c.mute
        lineHeight: 1.6
    }

    // ── Masthead ──
    Item {
        id: mast
        x: root.side
        width: root.width - 2 * root.side
        y: 3.4 * root.u
        height: 3.2 * root.u
        opacity: root.page.step(0)

        Cap {
            anchors.verticalCenter: title.verticalCenter
            lineHeight: 1
            color: root.c.fg
            text: {
                const d = root.now;
                // (from noon to noon, so a change of summer time counts no day)
                const day = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate(), 12) - new Date(d.getFullYear(), 0, 0, 12)) / 864e5);
                return "No. " + day + " · " + root.page.romanYear(d.getFullYear());
            }
        }
        Txt {
            id: title
            anchors.horizontalCenter: parent.horizontalCenter
            text: "LOCKED"
            size: 1.5 * root.u
            face: Theme.font.bold
            color: root.c.fg
            font.letterSpacing: size * 0.3
        }
        Cap {
            anchors.right: parent.right
            anchors.verticalCenter: title.verticalCenter
            lineHeight: 1
            color: root.c.fg
            text: Qt.locale("en_US").toString(root.now, "dddd dd MMMM")
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width * Math.min(1, root.page.enter * 1.2)
            height: 1
            color: root.c.fg
        }
    }

    // ── The columns ──
    Row {
        id: cols
        x: root.side
        y: 9.4 * root.u
        spacing: 2.4 * root.u
        readonly property real part: (root.width - 2 * root.side - 3 * spacing) / 5.2

        component Entry: Column {
            id: entry
            property int number
            property real parts: 1
            width: cols.part * parts
            spacing: 1.2 * root.u
            opacity: root.page.step(number)
            Txt {
                text: String(entry.number).padStart(2, "0")
                size: Math.max(11, 0.95 * root.u)
                color: root.c.mute
                font.letterSpacing: size * 0.1
            }
        }
        component Head: Txt {
            width: parent.width
            size: 1.6 * root.u
            face: Theme.font.medium
            color: root.c.fg
            font.letterSpacing: size * 0.05
        }

        Entry {
            number: 1
            parts: 1.3
            Head { text: root.page.user.toUpperCase() }
            Column {
                width: parent.width
                Cap { width: parent.width; text: root.page.host }
                Cap { text: "Locked " + Qt.formatTime(Locker.lockedAt, "HH:mm"); color: root.c.fg }
                Cap { visible: root.page.away > 0; text: "Away " + root.page.away + (root.page.away === 1 ? " minute" : " minutes") }
            }
        }
        Entry {
            number: 2
            parts: 1.6
            PasswordField {
                width: parent.width
                u: root.u
                drawn: (root.page.enter - 0.3) / 0.6
            }
        }
        Entry {
            number: 3
            parts: 1.3
            Head {
                text: Media.active ? Media.title : "Quiet"
                color: Media.active ? root.c.fg : root.c.mute
            }
            Cap {
                width: parent.width
                text: !Media.active ? "Nothing plays"
                    : (Media.artist ? Media.artist : Media.source)
                        + (Media.length > 0 ? " · " + root.clockOf(Media.position) + " / " + root.clockOf(Media.length) : "")
            }
            // The track as a barcode that fills
            Item {
                visible: Media.active && Media.length > 0
                width: parent.width
                height: 0.5 * root.u
                PositionWatch { active: Media.active }
                Row {
                    spacing: 3
                    Repeater {
                        model: Math.max(0, Math.floor(parent.parent.width / 5))
                        Rectangle {
                            required property int index
                            width: 2
                            height: 0.5 * root.u
                            color: (index + 0.5) * 5 / parent.parent.width <= Media.progress ? root.c.fg : root.c.line
                        }
                    }
                }
            }
            Row {
                visible: Media.active
                spacing: 0.5 * root.u
                LockButton { u: root.u; icon: "skip_previous"; onClicked: Media.previous() }
                LockButton { u: root.u; icon: Media.playing ? "pause" : "play_arrow"; on: true; onClicked: Media.toggle() }
                LockButton { u: root.u; icon: "skip_next"; onClicked: Media.next() }
            }
        }
        Entry {
            number: 4
            parts: 1
            Column {
                width: parent.width
                component Fact: Item {
                    property string name
                    property string value
                    property color tone: root.c.fg
                    width: parent.width
                    height: nameTxt.implicitHeight
                    Cap { id: nameTxt; width: parent.width - valueTxt.implicitWidth - root.u; text: parent.name }
                    Cap { id: valueTxt; anchors.right: parent.right; text: parent.value; color: parent.tone }
                }
                Fact {
                    visible: Battery.available
                    name: Battery.charging ? "Charging" : "Battery"
                    value: Battery.percent + "%"
                    tone: Battery.low ? root.c.error : root.c.fg
                }
                Fact {
                    visible: Keyboard.code !== ""
                    name: "Keyboard"
                    value: Keyboard.code
                    // A click switches the layout
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Keyboard.next();
                            root.page.forceActiveFocus();
                        }
                    }
                }
                Fact { name: "Network"; value: Network.online ? "On" : "Off" }
                Fact { name: "Waiting"; value: String(root.page.waiting) }
                Repeater {
                    model: root.page.missed.slice(0, 3)
                    Fact {
                        required property var modelData
                        name: "· " + modelData.app
                        value: String(modelData.count)
                        tone: root.c.mute
                    }
                }
            }
        }
    }

    // ── Between: the line being sung, and the buttons ──
    LyricLine {
        visible: root.page.lyric !== ""
        x: root.side
        y: 25.6 * root.u
        width: 60 * root.u
        line: root.page.lyric
        size: 2.4 * root.u
        color: root.c.fg
        opacity: root.page.step(5) * root.page.low
    }
    LockControls {
        page: root.page
        anchors.right: parent.right
        anchors.rightMargin: root.side
        y: 26.4 * root.u
        opacity: root.page.step(5) * root.page.low
        visible: opacity > 0
    }

    // ── The time, cut off by the bottom edge ──
    Row {
        x: 2.6 * root.u
        // A digit is about 0.7 of its size tall, in the middle of its line
        y: root.height - time.lineHeight * 0.5 - time.size * 0.29
        spacing: 1.4 * root.u
        opacity: root.page.step(4) * root.page.low
        visible: opacity > 0
        Digits {
            id: time
            text: Clock.time
            size: 28 * root.u
            color: root.c.fg
        }
        Digits {
            y: time.lineHeight * 0.5 - time.size * 0.38
            text: String(root.page.seconds.getSeconds()).padStart(2, "0")
            roll: Motion.fast
            size: 4 * root.u
            face: Theme.font.light
            color: root.c.mute
        }
    }

    function clockOf(s) {
        return Math.floor(s / 60) + ":" + String(Math.floor(s % 60)).padStart(2, "0");
    }
}
