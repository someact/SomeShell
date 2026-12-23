import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.core
import qs.services

// The bar over the focused floating window (SomeShell.md section 5, "Touch"):
// one finger drags the window by it. Loaded only while there is one and a
// finger is the pointer (services/WindowGrab.qml, which moves the window).
// The window covers the monitor and takes input only on the bar (mask), so
// the finger stays on one still surface while the bar moves under it.
PanelWindow {
    id: root

    screen: WindowGrab.screen
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region { item: zone }
    WlrLayershell.namespace: "someshell:handle"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    readonly property var win: WindowGrab.held ?? { address: "", x: 0, y: 0, w: 0, h: 0 }
    readonly property var c: Theme.ink

    // What a finger can hit: over the window's top edge, below the top bar
    Item {
        id: zone
        width: 132
        height: 40
        x: Math.round(Math.max(0, Math.min(WindowGrab.sw - width, root.win.x + (root.win.w - width) / 2)))
        y: Math.round(Math.max(Theme.shape.band, root.win.y - 30))

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(2, root.win.y - zone.y - height - 5)
            width: 84
            height: 18
            radius: 9
            color: grip.pressed ? root.c.fg : root.c.bg
            border.width: 1
            border.color: grip.pressed ? root.c.fg : root.c.line
            Rectangle {
                anchors.centerIn: parent
                width: 44
                height: 4
                radius: 2
                color: grip.pressed ? root.c.bg : root.c.fg
            }
        }
    }

    // As large as the monitor (the mask lets only the bar's touches in), so
    // the finger's place is the monitor's, not the moving bar's
    MouseArea {
        id: grip
        anchors.fill: parent
        preventStealing: true
        property point from
        property bool mine: false
        onPressed: m => {
            from = Qt.point(m.x, m.y);
            mine = true;
            WindowGrab.start("handle", m.x, m.y, root.win.address);
        }
        onPositionChanged: m => {
            if (mine)
                WindowGrab.move([m.x - from.x, m.y - from.y, 0, 0]);
        }
        onReleased: end()
        onCanceled: end()
        function end() {
            if (mine)
                WindowGrab.drop();
            mine = false;
        }
        // More fingers came down: a gesture, the bar lets go
        Connections {
            target: Gestures
            function onActiveChanged() {
                if (Gestures.active)
                    grip.end();
            }
        }
    }
}
