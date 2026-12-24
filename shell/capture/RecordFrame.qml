import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.core
import qs.services

// A line around the box being recorded (shell.qml, only while a region is
// recorded). It stands just outside the box, so it is not in the video, and
// clicks go through it.
PanelWindow {
    id: win

    readonly property var box: Recorder.box ?? { x: 0, y: 0, w: 0, h: 0 }

    screen: Quickshell.screens.find(s => s.name === Recorder.output) ?? null
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region {}
    WlrLayershell.namespace: "someshell:record"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Rectangle {
        // 2 px wide, 2 px away (a scaled screen may round by one)
        x: win.box.x - 4
        y: win.box.y - 4
        width: win.box.w + 8
        height: win.box.h + 8
        color: "transparent"
        border.width: 2
        border.color: Theme.ink.accent
    }
}
