import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.core
import qs.components
import qs.services

// The on-screen keyboard (SomeShell.md section 5, "Touch"), loaded only while
// `Ui.osk`, on the touch screen's monitor (else the island's). It never takes
// the keyboard: keys go through ydotool (services/KeyInject.qml) to whatever
// has focus, the island's fields included.
//   docked    full width along the bottom, above the windows, which Hyprland
//             moves up out of its way (exclusive zone)
//   floating  a smaller keyboard with a grip bar, dragged anywhere on the
//             monitor. The window covers the monitor and takes input only on
//             the keyboard (mask), so a drag moves an item inside one surface
//             and follows the finger exactly
// The float key switches; the choice and the position stay in shell.json (osk).
PanelWindow {
    id: win

    screen: Quickshell.screens.find(s => s.name === (Touch.monitor || Ui.monitor)) ?? Quickshell.screens[0]
    readonly property bool floating: Config.osk.floating
    readonly property real sw: screen?.width ?? 1280
    readonly property real sh: screen?.height ?? 800

    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    anchors.top: floating
    implicitHeight: floating ? sh : keys.implicitHeight
    exclusiveZone: floating ? 0 : keys.implicitHeight
    exclusionMode: floating ? ExclusionMode.Ignore : ExclusionMode.Normal
    color: "transparent"
    mask: floating ? floatMask : null
    WlrLayershell.namespace: "someshell:osk"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Region {
        id: floatMask
        item: maskBox
    }

    // The island's focus grab counts this window as its own (a tap on a key
    // is not a tap outside)
    Component.onCompleted: Ui.oskWindow = win
    Component.onDestruction: if (Ui.oskWindow === win) Ui.oskWindow = null

    readonly property var c: Theme.ink

    // Floating size and place (logical px on the monitor)
    readonly property real floatW: Math.round(Math.max(560, Math.min(sw * 0.6, 1100)))
    readonly property real gripH: 28
    readonly property real floatH: gripH + keys.implicitHeight
    property real fx: 0
    property real fy: 0
    function clampX(x) { return Math.max(0, Math.min(sw - floatW, x)); }
    function clampY(y) { return Math.max(0, Math.min(sh - floatH, y)); }
    function place() {
        fx = clampX(Config.osk.x < 0 ? (sw - floatW) / 2 : Config.osk.x);
        fy = clampY(Config.osk.y < 0 ? sh - floatH - 24 : Config.osk.y);
    }
    onFloatingChanged: if (floating) place()
    onSwChanged: place()
    onShChanged: place()

    // Where the keys are on the monitor (fingers there type: no gestures)
    readonly property rect keysRect: floating ? Qt.rect(fx, fy, floatW, floatH) : Qt.rect(0, sh - keys.height, sw, keys.height)
    // The middle of a key on the monitor (logical px), for tests: a KeyPad
    // name ("up") or key code ("30")
    function keyCenter(which) {
        const p = keys.centerOf(which);
        return p ? Qt.point((floating ? fx : 0) + p.x, floating ? fy + gripH + p.y : sh - keys.height + p.y) : null;
    }

    // The mask's own still copy of the board's rectangle (a Region does not
    // follow an item while it animates)
    Item {
        id: maskBox
        x: win.fx
        y: win.fy
        width: win.floatW
        height: win.floatH
    }

    Item {
        id: board
        x: win.floating ? win.fx : 0
        width: win.floating ? win.floatW : win.width
        height: win.floating ? win.floatH : keys.implicitHeight
        // Slides up into place when it appears
        property bool shown: false
        readonly property real restY: win.floating ? win.fy : 0
        y: shown ? restY : win.height
        Behavior on y {
            enabled: !grip.pressed
            NumberAnimation { duration: Motion.normal; easing.type: Motion.easing }
        }
        Component.onCompleted: {
            win.place();
            shown = true;
        }

        Rectangle {
            visible: win.floating
            anchors.fill: parent
            radius: 18
            color: win.c.bg
            border.width: 1
            border.color: win.c.line
        }

        // Grip: drag the floating keys around
        MouseArea {
            id: grip
            visible: win.floating
            width: parent.width
            height: win.gripH
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property point from
            onPressed: mouse => from = Qt.point(mouse.x, mouse.y)
            onPositionChanged: mouse => {
                win.fx = win.clampX(win.fx + mouse.x - from.x);
                win.fy = win.clampY(win.fy + mouse.y - from.y);
            }
            onReleased: {
                Config.osk.x = Math.round(win.fx);
                Config.osk.y = Math.round(win.fy);
            }
            Rectangle {
                anchors.centerIn: parent
                width: 56
                height: 5
                radius: 2.5
                color: grip.pressed ? win.c.fg : win.c.mute
                opacity: grip.pressed ? 1 : 0.6
            }
        }

        KeyPad {
            id: keys
            y: win.floating ? win.gripH : 0
            width: parent.width

            layout: Keyboard.code === "TH" ? "th" : "us"
            layoutLabel: Keyboard.code || "EN"
            bg: win.c.bg
            fill: win.floating ? "transparent" : win.c.bg
            keyColor: win.c.raised
            fg: win.c.fg
            mute: win.c.mute
            accent: win.c.accent
            accentFg: win.c.onAccent
            family: Theme.font.family
            iconFamily: Theme.font.icons
            iconAxes: ({ "FILL": 0, "wght": 300, "opsz": 24 })
            showFloat: true
            floating: win.floating

            onTyped: (code, shifted, text) => KeyInject.key(code, shifted)
            onChord: (code, mods) => KeyInject.chord(code, mods)
            onSpecial: name => {
                if (name === "layout")
                    Keyboard.next();
                else if (name === "float")
                    Config.osk.floating = !Config.osk.floating;
                else if (name === "hide")
                    Ui.toggleOsk();
                else
                    KeyInject.special(name);
            }
        }
    }
}
