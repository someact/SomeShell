import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.core
import qs.components
import qs.services

// The on-screen keyboard (SomeShell.md section 5, "Touch"), loaded only while
// `Ui.osk`: the keys along the bottom of the touch screen's monitor (else the
// island's), above the windows, which Hyprland moves up out of its way. It
// never takes the keyboard: keys go through ydotool (services/KeyInject.qml)
// to whatever has focus, the island's fields included.
PanelWindow {
    id: win

    screen: Quickshell.screens.find(s => s.name === (Touch.monitor || Ui.monitor)) ?? Quickshell.screens[0]
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    implicitHeight: keys.implicitHeight
    exclusiveZone: implicitHeight
    color: "transparent"
    WlrLayershell.namespace: "someshell:osk"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // The island's focus grab counts this window as its own (a tap on a key
    // is not a tap outside)
    Component.onCompleted: Ui.oskWindow = win
    Component.onDestruction: if (Ui.oskWindow === win) Ui.oskWindow = null

    readonly property var c: Theme.ink

    KeyPad {
        id: keys
        width: parent.width
        // Slides up into place
        y: shown ? 0 : height
        property bool shown: false
        Component.onCompleted: shown = true
        Behavior on y { NumberAnimation { duration: Motion.normal; easing.type: Motion.easing } }

        layout: Keyboard.code === "TH" ? "th" : "us"
        layoutLabel: Keyboard.code || "EN"
        bg: win.c.bg
        keyColor: win.c.raised
        fg: win.c.fg
        mute: win.c.mute
        accent: win.c.accent
        accentFg: win.c.onAccent
        family: Theme.font.family
        iconFamily: Theme.font.icons
        iconAxes: ({ "FILL": 0, "wght": 300, "opsz": 24 })

        onTyped: (code, shifted, text) => KeyInject.key(code, shifted)
        onSpecial: name => {
            if (name === "layout")
                Keyboard.next();
            else if (name === "hide")
                Ui.toggleOsk();
            else
                KeyInject.special(name);
        }
    }
}
