pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// The keyboard: the active layout as a short code (EN, TH) from Hyprland's
// events (read once at start), and Caps Lock when asked (`readCaps()`:
// Hyprland sends no event for it). `index` is the main keyboard's layout
// number and `virtualName` the ydotool keyboard's name (the on-screen keys
// type through it, and its layout has to follow the main one).
Singleton {
    id: root

    property string code: ""
    property bool caps: false
    property int index: 0
    property string virtualName: ""

    function next() { switcher.running = true; }
    function readCaps() { devices.running = true; }

    function from(name) {
        if (!name)
            return "";
        if (/^english/i.test(name))
            return "EN";
        return name.replace(/[^A-Za-z]/g, "").slice(0, 2).toUpperCase();
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            // The ydotool keyboard is switched by the on-screen keys; it
            // never says what the user's layout is
            if (event.name === "activelayout" && !/ydotool/.test(event.data.split(",")[0])) {
                root.code = root.from(event.data.split(",").slice(1).join(","));
                reread.restart();
            }
        }
    }
    Process {
        id: switcher
        command: ["hyprctl", "switchxkblayout", "all", "next"]
    }
    Timer {
        id: reread
        interval: 80
        onTriggered: root.readCaps()
    }
    Process {
        id: devices
        running: true
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const kb = JSON.parse(text).keyboards ?? [];
                    const real = kb.filter(k => !/ydotool/.test(k.name));
                    const main = real.find(k => k.main) ?? real[0] ?? kb[0];
                    root.code = root.from(main?.active_keymap ?? "");
                    root.caps = main?.capsLock ?? false;
                    root.index = main?.active_layout_index ?? 0;
                    root.virtualName = kb.find(k => /ydotool/.test(k.name))?.name ?? "";
                } catch (e) {}
            }
        }
    }
}
