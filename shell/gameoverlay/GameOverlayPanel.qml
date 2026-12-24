import QtQuick
import qs.core
import qs.components
import qs.services

// One panel of the game overlay: its place on the screen, its card (or bare,
// with outlined letters) and, in the edit view, its frame and the drag.
Item {
    id: root

    property string kind
    property bool editing: false
    readonly property var o: GameOverlay.panels[kind]
    readonly property bool card: o.card !== false && kind !== "crosshair"
    // Placed by itself: beside its box, or in the middle
    readonly property bool fixed: kind === "translate" || kind === "crosshair"
    readonly property real k: [0.8, 1, 1.35][o.size] ?? 1
    readonly property real sw: parent?.width ?? 0
    readonly property real sh: parent?.height ?? 0
    readonly property real pad: card ? 14 * k : 0

    width: inner.width + 2 * pad
    height: inner.height + 2 * pad * 0.8

    // Translate: under its box, above it when there is no room
    readonly property rect area: GameOverlay.areaRect
    property real dragX: -1
    property real dragY: -1
    function drop() {
        dragX = -1;
        dragY = -1;
    }
    onEditingChanged: if (!editing) drop()
    x: kind === "translate" ? Math.max(8, Math.min(sw - width - 8, area.x + area.width / 2 - width / 2))
        : dragX >= 0 ? dragX : Math.round((sw - width) * o.x)
    y: kind === "translate" ? (area.y + area.height + 10 + height < sh ? area.y + area.height + 10 : Math.max(8, area.y - height - 10))
        : dragY >= 0 ? dragY : Math.round((sh - height) * o.y)

    Rectangle {
        anchors.fill: parent
        visible: root.card
        radius: Math.min(height / 2, 16)
        color: Theme.ink.bg
        opacity: 0.82
    }
    Loader {
        id: inner
        anchors.centerIn: parent
        sourceComponent: ({ lyrics: lyrics, translate: translate, stats: stats, clock: clock, timer: timer, crosshair: crosshair })[root.kind]
    }

    // ── The edit view: a frame, and a drag places it ──
    Rectangle {
        visible: root.editing && !GameOverlay.choosing
        anchors.fill: parent
        anchors.margins: -5
        radius: Math.min(height / 2, 20)
        color: "transparent"
        border.width: GameOverlay.chosen === root.kind ? 2 : 1
        border.color: "white"
        opacity: GameOverlay.chosen === root.kind || hold.containsMouse ? 1 : 0.4
    }
    MouseArea {
        id: hold
        property point grip
        anchors.fill: parent
        anchors.margins: -5
        enabled: root.editing && !GameOverlay.choosing
        visible: enabled
        hoverEnabled: true
        cursorShape: root.fixed ? Qt.PointingHandCursor : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        onPressed: e => {
            GameOverlay.chosen = root.kind;
            grip = mapToItem(root.parent, e.x, e.y);
            grip = Qt.point(grip.x - root.x, grip.y - root.y);
        }
        onPositionChanged: e => {
            if (!pressed || root.fixed)
                return;
            const p = mapToItem(root.parent, e.x, e.y);
            const mx = root.sw - root.width, my = root.sh - root.height;
            let x = Math.max(0, Math.min(mx, p.x - grip.x));
            // The middle holds on a little
            if (Math.abs(x - mx / 2) < 12)
                x = mx / 2;
            root.dragX = x;
            root.dragY = Math.max(0, Math.min(my, p.y - grip.y));
        }
        onCanceled: root.drop()
        onReleased: {
            if (root.dragX < 0)
                return;
            GameOverlay.set(root.kind, {
                x: Math.round(root.dragX / Math.max(1, root.sw - root.width) * 1e4) / 1e4,
                y: Math.round(root.dragY / Math.max(1, root.sh - root.height) * 1e4) / 1e4
            });
            root.drop();
        }
    }

    // Letters straight on the game get an outline
    component Line: Txt {
        style: root.card ? Text.Normal : Text.Outline
        styleColor: "black"
        color: root.card ? Theme.ink.fg : "white"
        renderType: Text.QtRendering
    }
    component Cap: Line {
        caps: true
        size: Math.round(11 * root.k)
        color: root.card ? Theme.ink.mute : "white"
    }

    // ── What is in them ──
    Component {
        id: lyrics
        Column {
            readonly property bool live: GameOverlay.has("lyrics")
            readonly property real most: Math.min(root.sw * 0.7, 900)
            spacing: 4 * root.k
            Line {
                id: now
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, parent.most)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                size: Math.round(26 * root.k)
                face: Theme.font.medium
                text: parent.live ? Lyrics.line || "♪" : "The line being sung"
            }
            Line {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, parent.most)
                horizontalAlignment: Text.AlignHCenter
                visible: root.o.next && text !== ""
                size: Math.round(17 * root.k)
                opacity: 0.7
                text: parent.live ? Lyrics.nextLine : "and the one after it"
            }
        }
    }
    Component {
        id: translate
        Column {
            readonly property real most: Math.min(root.sw - 60, Math.max(420, root.area.width))
            spacing: 4 * root.k
            Line {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, parent.most)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 6
                size: Math.round(20 * root.k)
                face: Theme.font.regular
                text: GameOverlay.translation
            }
            Line {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, parent.most)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 4
                visible: root.o.original && text !== ""
                size: Math.round(14 * root.k)
                opacity: 0.7
                text: GameOverlay.text
            }
        }
    }
    Component {
        id: stats
        StatsRow { k: root.k; card: root.card }
    }
    Component {
        id: clock
        Column {
            spacing: 0
            Digits {
                anchors.right: parent.right
                text: Clock.time
                size: Math.round(24 * root.k)
                color: root.card ? Theme.ink.fg : "white"
            }
            Cap {
                anchors.right: parent.right
                visible: root.o.played && (GameOverlay.played >= 0 || root.editing)
                text: {
                    const m = GameOverlay.played;
                    return m < 0 ? "Played time" : m < 60 ? "Played " + m + " min" : "Played " + Math.floor(m / 60) + " h " + (m % 60) + " min";
                }
            }
        }
    }
    Component {
        id: timer
        Digits {
            readonly property int s: GameOverlay.timerShown
            text: (s >= 3600 ? Math.floor(s / 3600) + ":" : "") + String(Math.floor(s / 60) % 60).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0")
            roll: Motion.fast
            size: Math.round(24 * root.k)
            color: root.card ? (GameOverlay.timerRuns ? Theme.ink.fg : Theme.ink.mute) : "white"
        }
    }
    Component {
        id: crosshair
        Crosshair { shape: root.o.shape; ink: root.o.color; k: root.k }
    }
}
