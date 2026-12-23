import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.core
import qs.services

// Where a window in the hand goes when it is let go now: half the screen, or
// all of it (services/WindowGrab.qml `snap`). Only drawn; it takes no input.
PanelWindow {
    id: root

    screen: WindowGrab.screen
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region {}
    WlrLayershell.namespace: "someshell:snap"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Rectangle {
        id: area
        readonly property rect r: WindowGrab.snapRect
        x: r.x
        y: r.y
        width: r.width
        height: r.height
        radius: 16
        color: Qt.alpha(Theme.ink.accent, 0.22)
        border.width: 2
        border.color: Theme.ink.accent
        opacity: 0
        scale: 0.96
        Component.onCompleted: {
            opacity = 1;
            scale = 1;
        }
        Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Motion.easing } }
        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Motion.easing } }
    }
}
