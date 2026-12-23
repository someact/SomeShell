pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Sends the on-screen keys as real key codes through ydotool (uinput), so
// the active layout decides the letter. ydotool's keyboard is a device of its
// own in Hyprland with its own layout: before each batch it is switched to
// the main keyboard's layout (Keyboard.index) when they differ. Keys pressed
// while a batch runs wait and go in the next one, in order.
Singleton {
    id: root

    property var queue: []
    // The layout the ydotool keyboard is on, as far as we know (-1: unknown)
    property int virtualIndex: -1

    // A character key: its Linux key code, with Shift held when `shifted`
    function key(code, shifted) {
        const k = shifted ? ["42:1", code + ":1", code + ":0", "42:0"] : [code + ":1", code + ":0"];
        queue = queue.concat(k);
        flush();
    }
    // Keys without a character, by KeyPad's names
    readonly property var named: ({
        backspace: 14, enter: 28, tab: 15, esc: 1, left: 105, right: 106, up: 103, down: 108,
        home: 102, end: 107, pageup: 104, pagedown: 109, delete: 111,
        f1: 59, f2: 60, f3: 61, f4: 62, f5: 63, f6: 64, f7: 65, f8: 66, f9: 67, f10: 68, f11: 87, f12: 88
    })
    function special(name) {
        const code = named[name];
        if (code !== undefined)
            key(code, false);
    }
    // A key with modifiers held ("ctrl", "super", "alt", "shift"): down in order,
    // the key, then up in reverse
    readonly property var modCodes: ({ ctrl: 29, super: 125, shift: 42, alt: 56 })
    function chord(code, mods) {
        const held = (mods ?? []).map(m => modCodes[m]).filter(c => c !== undefined);
        const k = held.map(c => c + ":1").concat([code + ":1", code + ":0"]);
        for (let i = held.length - 1; i >= 0; i--)
            k.push(held[i] + ":0");
        queue = queue.concat(k);
        flush();
    }

    function flush() {
        if (send.running || queue.length === 0)
            return;
        const dev = Keyboard.virtualName;
        const want = Keyboard.index;
        const sw = dev !== "" && want !== virtualIndex;
        send.command = ["sh", "-c",
            'if [ -n "$1" ]; then hyprctl switchxkblayout "$1" "$2" >/dev/null; fi; shift 2; exec ydotool key "$@"',
            "sh", sw ? dev : "", String(want)].concat(queue);
        if (sw)
            virtualIndex = want;
        queue = [];
        send.running = true;
    }

    // A layout switch for "all" moves the ydotool keyboard too: ask again
    Connections {
        target: Keyboard
        function onIndexChanged() { root.virtualIndex = -1; }
    }

    Process {
        id: send
        onExited: code => {
            if (code !== 0)
                root.virtualIndex = -1;
            root.flush();
        }
    }
}
