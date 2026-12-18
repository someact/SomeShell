import QtQuick

// The on-screen keys (SomeShell.md section 5, "Touch"): a full keyboard, so
// every Thai Kedmanee key is there and Shift gives the symbols. Plain QtQuick
// with no shell imports: the shell, the lock page and the SDDM theme all use
// this one file (sddm/install.sh copies it), each passing its own colors.
//   typed(code, shifted, text)  a character key: its Linux key code, whether
//                               Shift (or Caps Lock on a letter) applies, and
//                               the character it makes in `layout`
//   special(name)               backspace (repeats while held), enter, tab,
//                               esc, left, right, layout, float, hide
//   chord(code, mods)           a key with Ctrl and/or Super: its key code
//                               and the held modifiers ("ctrl", "super",
//                               "shift"); sent instead of typed/special
// Keycaps show `layout`'s characters: "us" or "th" (others show US).
// `apps` adds Ctrl, Super, Tab, Esc and the arrows (for apps; not on a
// password page). Shift, Ctrl and Super are one-shot: a tap arms one for the
// next key, a second tap disarms it.
Item {
    id: pad

    property string layout: "us"
    property string layoutLabel: layout === "th" ? "TH" : "EN"
    property bool apps: true
    property bool showLayout: true
    property bool showHide: true
    // A key that docks or floats the keys (the shell's; `floating` picks its icon)
    property bool showFloat: false
    property bool floating: false

    property color bg: "#1b1b1b"
    // The backdrop behind the keys (transparent when a frame draws its own)
    property color fill: bg
    property color keyColor: "#2a2a2a"
    // Special keys: halfway between the background and a key
    property color modColor: Qt.tint(bg, Qt.rgba(keyColor.r, keyColor.g, keyColor.b, 0.5))
    property color fg: "#e2e2e2"
    property color mute: "#c6c6c6"
    property color accent: "#e2e2e2"
    property color accentFg: "#1b1b1b"
    property string family: "Mitr"
    // Material Symbols where it is installed; else plain Unicode arrows
    property string iconFamily: ""
    // The icon font's axes (the shell passes its usual ones: one font face)
    property var iconAxes: ({})

    property bool shift: false
    property bool caps: false
    property bool ctrl: false
    property bool meta: false

    signal typed(int code, bool shifted, string text)
    signal special(string name)
    signal chord(int code, var mods)

    readonly property real gap: Math.max(4, Math.round(width / 220))
    readonly property real pad2: gap * 2
    // One unit = a letter key's width; rows are 15 units wide
    readonly property real unit: (width - 2 * pad2 - 14 * gap) / 15
    readonly property real keyH: Math.round(Math.max(40, Math.min(60, unit * 0.66)))
    implicitHeight: 5 * keyH + 4 * gap + 2 * pad2

    // [base, shifted] per key code
    readonly property var us: ({
        41: ["`", "~"], 2: ["1", "!"], 3: ["2", "@"], 4: ["3", "#"], 5: ["4", "$"], 6: ["5", "%"],
        7: ["6", "^"], 8: ["7", "&"], 9: ["8", "*"], 10: ["9", "("], 11: ["0", ")"], 12: ["-", "_"], 13: ["=", "+"],
        16: ["q", "Q"], 17: ["w", "W"], 18: ["e", "E"], 19: ["r", "R"], 20: ["t", "T"], 21: ["y", "Y"],
        22: ["u", "U"], 23: ["i", "I"], 24: ["o", "O"], 25: ["p", "P"], 26: ["[", "{"], 27: ["]", "}"], 43: ["\\", "|"],
        30: ["a", "A"], 31: ["s", "S"], 32: ["d", "D"], 33: ["f", "F"], 34: ["g", "G"], 35: ["h", "H"],
        36: ["j", "J"], 37: ["k", "K"], 38: ["l", "L"], 39: [";", ":"], 40: ["'", "\""],
        44: ["z", "Z"], 45: ["x", "X"], 46: ["c", "C"], 47: ["v", "V"], 48: ["b", "B"], 49: ["n", "N"],
        50: ["m", "M"], 51: [",", "<"], 52: [".", ">"], 53: ["/", "?"]
    })
    // Thai Kedmanee (xkb symbols/th "basic")
    readonly property var th: ({
        41: ["_", "%"], 2: ["ๅ", "+"], 3: ["/", "๑"], 4: ["-", "๒"], 5: ["ภ", "๓"], 6: ["ถ", "๔"],
        7: ["ุ", "ู"], 8: ["ึ", "฿"], 9: ["ค", "๕"], 10: ["ต", "๖"], 11: ["จ", "๗"], 12: ["ข", "๘"], 13: ["ช", "๙"],
        16: ["ๆ", "๐"], 17: ["ไ", "\""], 18: ["ำ", "ฎ"], 19: ["พ", "ฑ"], 20: ["ะ", "ธ"], 21: ["ั", "ํ"],
        22: ["ี", "๊"], 23: ["ร", "ณ"], 24: ["น", "ฯ"], 25: ["ย", "ญ"], 26: ["บ", "ฐ"], 27: ["ล", ","], 43: ["ฃ", "ฅ"],
        30: ["ฟ", "ฤ"], 31: ["ห", "ฆ"], 32: ["ก", "ฏ"], 33: ["ด", "โ"], 34: ["เ", "ฌ"], 35: ["้", "็"],
        36: ["่", "๋"], 37: ["า", "ษ"], 38: ["ส", "ศ"], 39: ["ว", "ซ"], 40: ["ง", "."],
        44: ["ผ", "("], 45: ["ป", ")"], 46: ["แ", "ฉ"], 47: ["อ", "ฮ"], 48: ["ิ", "ฺ"], 49: ["ื", "์"],
        50: ["ท", "?"], 51: ["ม", "ฒ"], 52: ["ใ", "ฬ"], 53: ["ฝ", "ฦ"]
    })
    readonly property var table: layout === "th" ? th : us

    function isLetter(code) {
        return /^[a-z]$/.test(us[code]?.[0] ?? "");
    }
    // Caps Lock shifts letters only (and only Latin ones: Thai has no case)
    function shiftedFor(code) {
        return shift !== (caps && layout !== "th" && isLetter(code));
    }
    function charFor(code) {
        const pair = table[code] ?? us[code];
        return pair ? pair[shiftedFor(code) ? 1 : 0] : "";
    }
    // Thai marks that sit on a letter get a dotted circle on the keycap
    function capText(ch) {
        return /^[ัิ-ฺ็-๎]$/.test(ch) ? "◌" + ch : ch;
    }

    // Rows: a number is a character key's code; an object is a special key
    // (w in units; `app` ones become gaps without `apps`)
    readonly property var rows: [
        [41, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, { name: "backspace", w: 2 }],
        [{ name: "tab", w: 1.5, app: true }, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, { code: 43, w: 1.5 }],
        [{ name: "caps", w: 1.75 }, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, { name: "enter", w: 2.25 }],
        [{ name: "shift", w: 2.25 }, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, { name: "shift", w: 2.75 }],
        [{ name: "ctrl", w: 1.5, app: true }, { name: "super", w: 1.5, app: true }, { name: "layout", w: 1.5 },
         { name: "esc", w: 1.25, app: true }, { name: "space", w: 4.75 },
         { name: "left", w: 1, app: true }, { name: "right", w: 1, app: true }, { name: "float", w: 1 }, { name: "hide", w: 1.5 }]
    ]
    // Key codes of the special keys a modifier can go with
    readonly property var namedCodes: ({ space: 57, backspace: 14, enter: 28, tab: 15, esc: 1, left: 105, right: 106 })

    readonly property var glyphs: ({
        backspace: ["backspace", "⌫"], enter: ["keyboard_return", "⏎"], tab: ["keyboard_tab", "⇥"],
        shift: ["shift", "⇧"], caps: ["keyboard_capslock", "⇪"], left: ["chevron_left", "‹"],
        right: ["chevron_right", "›"], hide: ["keyboard_hide", "HIDE"]
    })

    // The armed Ctrl/Super (and Shift with them) for the next key, disarmed
    // as they are read; null when neither Ctrl nor Super is armed
    function takeMods() {
        if (!ctrl && !meta)
            return null;
        const m = [];
        if (ctrl) m.push("ctrl");
        if (meta) m.push("super");
        if (shift) m.push("shift");
        ctrl = meta = shift = false;
        return m;
    }

    // Backspace while held: with Ctrl/Super armed, the chord repeats
    property var holdMods: null
    function backspace() {
        if (holdMods)
            chord(14, holdMods);
        else
            special("backspace");
    }

    function press(k) {
        const code = k.code ?? namedCodes[k.name];
        if (code !== undefined && (ctrl || meta)) {
            chord(code, takeMods());
            return;
        }
        if (k.code !== undefined) {
            const s = shiftedFor(k.code);
            typed(k.code, s, charFor(k.code));
            shift = false;
            return;
        }
        if (k.name === "shift")
            shift = !shift;
        else if (k.name === "ctrl")
            ctrl = !ctrl;
        else if (k.name === "super")
            meta = !meta;
        else if (k.name === "caps")
            caps = !caps;
        else if (k.name === "space")
            typed(57, false, " ");
        else
            special(k.name);
    }

    Rectangle {
        anchors.fill: parent
        color: pad.fill
    }
    // Taps between keys land here and go nowhere (not to the window below)
    MouseArea {
        anchors.fill: parent
    }

    Column {
        x: pad.pad2
        y: pad.pad2
        spacing: pad.gap

        Repeater {
            model: pad.rows

            Row {
                id: rowItem
                required property var modelData
                spacing: pad.gap

                Repeater {
                    model: rowItem.modelData

                    Item {
                        id: key
                        required property var modelData
                        readonly property var k: typeof modelData === "number" ? { code: modelData } : modelData
                        readonly property real w: k.w ?? 1
                        readonly property bool gapOnly: k.app === true && !pad.apps
                            || k.name === "layout" && !pad.showLayout || k.name === "hide" && !pad.showHide
                            || k.name === "float" && !pad.showFloat
                        readonly property bool isChar: k.code !== undefined
                        readonly property bool lit: k.name === "shift" && pad.shift || k.name === "caps" && pad.caps
                            || k.name === "ctrl" && pad.ctrl || k.name === "super" && pad.meta
                        readonly property bool down: area.pressed
                        width: pad.unit * w + pad.gap * (w - 1)
                        height: pad.keyH

                        Rectangle {
                            visible: !key.gapOnly
                            anchors.fill: parent
                            radius: Math.min(12, pad.keyH * 0.22)
                            color: key.down ? pad.fg : key.lit ? pad.accent : key.isChar || key.k.name === "space" ? pad.keyColor : pad.modColor
                        }
                        Text {
                            visible: !key.gapOnly
                            anchors.centerIn: parent
                            readonly property var gl: key.k.name === "float"
                                ? (pad.floating ? ["dock_to_bottom", "▁"] : ["picture_in_picture", "▭"]) : pad.glyphs[key.k.name]
                            readonly property bool icon: gl !== undefined && pad.iconFamily !== ""
                            text: key.isChar ? pad.capText(pad.charFor(key.k.code))
                                : key.k.name === "layout" ? pad.layoutLabel
                                : key.k.name === "esc" ? "ESC"
                                : key.k.name === "ctrl" ? "CTRL"
                                : key.k.name === "super" ? "SUPER"
                                : key.k.name === "space" ? ""
                                : gl ? gl[icon ? 0 : 1] : ""
                            color: key.down ? pad.bg : key.lit ? pad.accentFg : key.isChar ? pad.fg : pad.mute
                            font.family: icon ? pad.iconFamily : pad.family
                            font.styleName: icon ? "" : "Regular"
                            font.variableAxes: icon ? pad.iconAxes : ({})
                            // Unicode stand-ins (no icon font) are a glyph or a word
                            readonly property bool word: !key.isChar && !icon && text.length > 1
                            font.pixelSize: key.isChar ? Math.round(pad.keyH * 0.4)
                                : word || !gl ? Math.round(pad.keyH * 0.28) : Math.round(pad.keyH * 0.42)
                            font.letterSpacing: key.isChar ? 0 : Math.round(pad.keyH * 0.28) * 0.08
                        }
                        MouseArea {
                            id: area
                            enabled: !key.gapOnly
                            anchors.fill: parent
                            onPressed: {
                                if (key.k.name === "backspace") {
                                    pad.holdMods = pad.takeMods();
                                    pad.backspace();
                                    repeat.interval = 420;
                                    repeat.start();
                                }
                            }
                            onReleased: repeat.stop()
                            onCanceled: repeat.stop()
                            onClicked: if (key.k.name !== "backspace") pad.press(key.k)
                        }
                        Timer {
                            id: repeat
                            repeat: true
                            onTriggered: {
                                interval = 60;
                                pad.backspace();
                            }
                        }
                    }
                }
            }
        }
    }
}
