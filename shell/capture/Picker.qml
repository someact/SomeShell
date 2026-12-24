import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.core
import qs.components
import qs.services

// The capture picker on one monitor: the frozen picture, dimmed except the
// chosen box. Hover (or a finger) lights a window, a click takes it, a drag
// draws a box, Enter takes the whole monitor, Esc or a right click cancels;
// with a touch screen the bar has buttons for both. The bar at the
// bottom switches the mode (Screenshot, Text, Lens, Translate, Color,
// Record; also Tab, Shift+Tab, 1-6), the Cursor switch (C) and, for Record,
// the Sound switch (S). Color: a magnifier follows the pointer, a click takes
// the pixel.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData
    readonly property var mon: Capture.monitor(modelData.name)
    readonly property string mode: Capture.session?.mode ?? "shot"
    readonly property var modeInfo: Capture.modes.find(m => m.id === mode) ?? Capture.modes[0]
    readonly property bool colorMode: mode === "color"
    readonly property bool withCursor: mode === "shot" && Config.capture.cursor
    // Where the pointer is (for the magnifier); -1 when it is not here
    property point pointer: Qt.point(-1, -1)

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "black"
    WlrLayershell.namespace: "someshell:capture"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    // Windows on this monitor in its own coordinates, front first
    readonly property var windows: {
        const out = [];
        for (const w of Capture.session?.windows ?? []) {
            if (mon && w.monitor === mon.name)
                out.push({ x: w.x - mon.x, y: w.y - mon.y, w: w.w, h: w.h });
        }
        return out;
    }
    function windowAt(x, y) {
        return windows.find(w => x >= w.x && x < w.x + w.w && y >= w.y && y < w.y + w.h) ?? null;
    }

    property point from: Qt.point(0, 0)
    property point to: Qt.point(0, 0)
    property bool dragging: false
    property var hovered: null
    // The box that would be taken now (none in color mode)
    readonly property var box: colorMode ? null : dragging
        ? { x: Math.min(from.x, to.x), y: Math.min(from.y, to.y), w: Math.abs(to.x - from.x), h: Math.abs(to.y - from.y) }
        : hovered

    function take(b) {
        // A monitor plugged in since the freeze has no picture
        if (!mon)
            return Capture.cancel();
        // A window can reach past the monitor's edge
        const x = Math.max(0, b.x), y = Math.max(0, b.y);
        Capture.finish(mon.name, { x: x, y: y, w: Math.min(b.x + b.w, width) - x, h: Math.min(b.y + b.h, height) - y });
    }

    Image {
        anchors.fill: parent
        // Screenshot with the Cursor switch on: the picture with the cursor
        source: !win.mon ? "" : "file://" + (win.withCursor && win.mon.cursorFile ? win.mon.cursorFile : win.mon.file)
        fillMode: Image.Stretch
        // Every freeze writes the same file names: never the last one's picture
        cache: false
        smooth: true
        mipmap: true
    }

    // Dim everything but the box
    readonly property color dim: Qt.rgba(0, 0, 0, 0.5)
    Rectangle { visible: !win.box; anchors.fill: parent; color: win.dim }
    Item {
        visible: !!win.box
        anchors.fill: parent
        readonly property var b: win.box ?? { x: 0, y: 0, w: 0, h: 0 }
        Rectangle { x: 0; y: 0; width: parent.width; height: parent.b.y; color: win.dim }
        Rectangle { x: 0; y: parent.b.y + parent.b.h; width: parent.width; height: parent.height - y; color: win.dim }
        Rectangle { x: 0; y: parent.b.y; width: parent.b.x; height: parent.b.h; color: win.dim }
        Rectangle { x: parent.b.x + parent.b.w; y: parent.b.y; width: parent.width - x; height: parent.b.h; color: win.dim }
        Rectangle {
            x: parent.b.x - 1
            y: parent.b.y - 1
            width: parent.b.w + 2
            height: parent.b.h + 2
            color: "transparent"
            border.width: 2
            border.color: Theme.ink.accent
        }
        // Size in picture pixels, above the box (inside it at the top edge)
        Rectangle {
            readonly property real above: parent.b.y - height - 8
            x: Math.min(parent.b.x, parent.width - width - 8)
            y: above >= 8 ? above : parent.b.y + 8
            width: size.implicitWidth + 20
            height: size.implicitHeight + 10
            radius: height / 2
            color: Theme.ink.bg
            Txt {
                id: size
                anchors.centerIn: parent
                text: Math.round(parent.parent.b.w * (win.mon?.scale ?? 1)) + " × " + Math.round(parent.parent.b.h * (win.mon?.scale ?? 1))
                caps: true
                size: Theme.font.small
            }
        }
    }

    // What to do, at the top
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        // Below the island
        y: 64
        width: hint.implicitWidth + 32
        height: hint.implicitHeight + 16
        radius: height / 2
        color: Theme.ink.bg
        Txt {
            id: hint
            anchors.centerIn: parent
            text: win.modeInfo.label + "   ·   " + win.modeInfo.hint + "   ·   esc"
            caps: true
            size: Theme.font.small
            color: Theme.ink.fg
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.CrossCursor
        onExited: win.pointer = Qt.point(-1, -1)
        onPressed: event => {
            if (event.button === Qt.RightButton) {
                Capture.cancel();
                return;
            }
            // A finger comes without a hover first
            win.pointer = Qt.point(event.x, event.y);
            if (win.colorMode)
                return;
            win.from = Qt.point(event.x, event.y);
            win.to = win.from;
            win.hovered = win.windowAt(event.x, event.y);
        }
        onPositionChanged: event => {
            win.pointer = Qt.point(event.x, event.y);
            if (win.colorMode)
                return;
            if (pressed && !win.dragging && Math.abs(event.x - win.from.x) + Math.abs(event.y - win.from.y) > 6)
                win.dragging = true;
            if (win.dragging)
                win.to = Qt.point(Math.max(0, Math.min(win.width, event.x)), Math.max(0, Math.min(win.height, event.y)));
            else
                win.hovered = win.windowAt(event.x, event.y);
        }
        onCanceled: win.dragging = false
        onReleased: event => {
            if (event.button !== Qt.LeftButton)
                return;
            if (win.colorMode) {
                Capture.pickColor(win.mon.name, Math.max(0, Math.min(win.width - 1, event.x)), Math.max(0, Math.min(win.height - 1, event.y)));
                return;
            }
            if (win.dragging) {
                win.dragging = false;
                win.take({ x: Math.min(win.from.x, win.to.x), y: Math.min(win.from.y, win.to.y), w: Math.abs(win.to.x - win.from.x), h: Math.abs(win.to.y - win.from.y) });
            } else if (win.hovered) {
                win.take(win.hovered);
            }
        }
    }

    // Color: a magnifier at the pointer, 8x, the pixel under it boxed
    ClippingRectangle {
        id: loupe
        visible: win.colorMode && win.pointer.x >= 0
        readonly property int zoom: 8
        readonly property real side: 136
        // Beside the pointer; above a finger, which would cover it
        readonly property real over: win.pointer.y - side - 56
        x: Touch.touchMode ? Math.max(8, Math.min(win.pointer.x - side / 2, win.width - side - 8))
            : Math.min(win.pointer.x + 24, win.width - side - 8)
        y: !Touch.touchMode ? Math.min(win.pointer.y + 24, win.height - side - 8)
            : over >= 8 ? over : win.pointer.y + 56
        width: side
        height: side
        radius: 14
        color: Theme.ink.bg
        Image {
            x: -win.pointer.x * loupe.zoom + loupe.side / 2 - loupe.zoom / 2
            y: -win.pointer.y * loupe.zoom + loupe.side / 2 - loupe.zoom / 2
            width: win.width * loupe.zoom
            height: win.height * loupe.zoom
            source: win.mon && win.colorMode ? "file://" + win.mon.file : ""
            cache: false
            fillMode: Image.Stretch
            smooth: false
        }
        Rectangle {
            anchors.centerIn: parent
            width: loupe.zoom + 4
            height: loupe.zoom + 4
            color: "transparent"
            border.width: 2
            border.color: Theme.ink.fg
        }
        // The frame, over the picture
        Rectangle {
            anchors.fill: parent
            radius: loupe.radius
            color: "transparent"
            border.width: 2
            border.color: Theme.ink.fg
        }
    }

    // The mode bar: one outlined pill per mode, the chosen one filled
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 48
        width: modeRow.implicitWidth + 16
        height: modeRow.implicitHeight + 16
        radius: height / 2
        color: Theme.ink.bg
        // A press between the buttons, or on one that is off, is not a press
        // on the picture behind
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton }
        Row {
            id: modeRow
            anchors.centerIn: parent
            spacing: 6
            Repeater {
                model: Capture.modes
                Chip {
                    required property var modelData
                    required property int index
                    icon: modelData.icon
                    label: (index + 1) + "  " + modelData.label
                    active: win.mode === modelData.id
                    onClicked: Capture.setMode(modelData.id)
                }
            }
            Rectangle {
                width: 1
                height: 22
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.ink.fg
                opacity: 0.25
            }
            // Mouse cursor in the screenshot (only Screenshot uses it)
            Chip {
                visible: win.mode !== "record"
                icon: "arrow_selector_tool"
                label: "C  Cursor"
                active: Config.capture.cursor
                opacity: win.mode === "shot" ? 1 : 0.4
                onClicked: Capture.toggleCursor()
            }
            // What the computer plays, in the recording
            Chip {
                visible: win.mode === "record"
                icon: Config.capture.sound ? "volume_up" : "volume_off"
                label: "S  Sound"
                active: Config.capture.sound
                onClicked: Capture.toggleSound()
            }
            // Enter and Esc for a finger
            Rectangle {
                visible: Touch.hasTouch
                width: 1
                height: 22
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.ink.fg
                opacity: 0.25
            }
            Chip {
                visible: Touch.hasTouch
                enabled: !win.colorMode
                icon: "fullscreen"
                label: "Whole screen"
                onClicked: win.take({ x: 0, y: 0, w: win.width, h: win.height })
            }
            Chip {
                visible: Touch.hasTouch
                icon: "close"
                label: "Cancel"
                onClicked: Capture.cancel()
            }
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: Capture.cancel()
        Keys.onReturnPressed: if (!win.colorMode) win.take({ x: 0, y: 0, w: win.width, h: win.height })
        Keys.onEnterPressed: if (!win.colorMode) win.take({ x: 0, y: 0, w: win.width, h: win.height })
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Tab)
                Capture.stepMode(1);
            else if (event.key === Qt.Key_Backtab)
                Capture.stepMode(-1);
            else if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + Capture.modes.length)
                Capture.setMode(Capture.modes[event.key - Qt.Key_1].id);
            else if (event.key === Qt.Key_C && win.mode !== "record")
                Capture.toggleCursor();
            else if (event.key === Qt.Key_S && win.mode === "record")
                Capture.toggleSound();
            else
                return;
            event.accepted = true;
        }
    }
}
