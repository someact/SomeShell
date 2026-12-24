import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.core
import qs.components
import qs.services

// The game overlay on one monitor (SomeShell.md section 5), only while a
// panel shows there or the edit view is open (shell.qml). Clicks and keys go
// through it; in the edit view (Super+G) it takes them: a veil, the panels to
// drag, and the bar (EditBar) with their switches and options.
PanelWindow {
    id: win

    required property ShellScreen modelData
    readonly property string output: modelData?.name ?? ""
    readonly property bool editing: GameOverlay.editing && output === GameOverlay.monitor
    readonly property var kinds: GameOverlay.shownOn(output)

    screen: modelData
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: editing ? null : nothing
    Region { id: nothing }
    WlrLayershell.namespace: "someshell:gameoverlay"
    WlrLayershell.layer: WlrLayer.Overlay
    // Exclusive only until the grab holds (it never clears under Exclusive)
    WlrLayershell.keyboardFocus: !editing ? WlrKeyboardFocus.None : grab.active ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive

    HyprlandFocusGrab {
        id: grab
        windows: [win]
        onCleared: GameOverlay.close()
    }
    onEditingChanged: arm()
    Component.onCompleted: arm()
    function arm() {
        if (editing) {
            armLater.restart();
            keys.forceActiveFocus();
        } else {
            armLater.stop();
            grab.active = false;
        }
    }
    Timer {
        id: armLater
        interval: 60
        onTriggered: grab.active = win.editing
    }

    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: GameOverlay.choosing ? GameOverlay.choosing = false : GameOverlay.close()

        // ── The veil ──
        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: !win.editing ? 0 : GameOverlay.choosing ? 0.25 : 0.45
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }
        MouseArea {
            enabled: win.editing && !GameOverlay.choosing
            anchors.fill: parent
            onClicked: GameOverlay.close()
        }

        // ── The panels ──
        Repeater {
            model: ScriptModel { values: win.kinds }
            GameOverlayPanel {
                required property string modelData
                kind: modelData
                // Not over what the open island says
                opacity: Ui.open && Ui.monitor === win.output && !win.editing ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                editing: win.editing
            }
        }

        // ── Translate's box ──
        Rectangle {
            readonly property rect r: GameOverlay.areaRect
            visible: win.editing && !GameOverlay.choosing && GameOverlay.panels.translate.on
                && r.width > 0 && GameOverlay.targetShown && GameOverlay.targetMonitor === win.output
            x: r.x
            y: r.y
            width: r.width
            height: r.height
            color: "transparent"
            border.width: 1
            border.color: "white"
            Txt {
                x: 8
                y: parent.height > 26 ? 6 : -18
                caps: true
                color: "white"
                text: "Translate reads here"
            }
        }
        // Drawing it: drag over the text in the game
        MouseArea {
            id: drawing
            property point from
            property rect box
            enabled: win.editing && GameOverlay.choosing
            visible: enabled
            anchors.fill: parent
            cursorShape: Qt.CrossCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: e => {
                if (e.button === Qt.RightButton) {
                    GameOverlay.choosing = false;
                    return;
                }
                from = Qt.point(e.x, e.y);
                box = Qt.rect(e.x, e.y, 0, 0);
            }
            onPositionChanged: e => {
                const x = Math.max(0, Math.min(width, e.x)), y = Math.max(0, Math.min(height, e.y));
                box = Qt.rect(Math.min(from.x, x), Math.min(from.y, y), Math.abs(x - from.x), Math.abs(y - from.y));
            }
            onReleased: {
                // A tap goes back: with a finger there is no other way
                if ((box.width < 8 && box.height < 8) || GameOverlay.setArea(win.output, box))
                    GameOverlay.choosing = false;
                box = Qt.rect(0, 0, 0, 0);
            }
            Rectangle {
                x: drawing.box.x
                y: drawing.box.y
                width: drawing.box.width
                height: drawing.box.height
                visible: width > 0
                color: Qt.rgba(1, 1, 1, 0.12)
                border.width: 1
                border.color: "white"
            }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 48
                caps: true
                size: 13
                color: "white"
                text: "Drag a box around where the text appears · a click goes back"
            }
        }

        Loader {
            active: win.editing
            visible: !GameOverlay.choosing
            anchors.horizontalCenter: parent.horizontalCenter
            // Under the middle: panels live along the edges, the crosshair in it
            y: Math.min(parent.height * 0.56, parent.height - height - 28)
            sourceComponent: EditBar {}
        }
    }
}
