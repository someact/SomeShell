import QtQuick

// The on-screen keys (SomeShell.md section 5, "Touch"): a full keyboard, so
// every Thai Kedmanee key is there and Shift gives the symbols. Plain QtQuick
// with no shell imports: the shell, the lock page and the SDDM theme all use
// this one file (sddm/install.sh copies it), each passing its own colors.
//   typed(code, shifted, text)  a character key: its Linux key code, whether
//                               Shift (or Caps Lock on a letter) applies, and
//                               the character it makes in `layout`
//   special(name)               backspace, enter, tab, esc, left, right, up,
//                               down, home, end, pageup, pagedown, delete,
//                               f1–f12, layout, float, hide
//   chord(code, mods)           a key with modifiers: its key code and the
//                               modifiers ("ctrl", "super", "alt", "shift");
//                               sent instead of typed/special
// Keycaps show `layout`'s characters: "us" or "th" (others show US), with
// what Shift gives in the corner.
// `apps` adds Ctrl, Fn, Super, Alt, Tab, Esc and the arrows (for apps; not on
// a password page). Shift, Ctrl, Super and Alt are one-shot: a tap arms one
// for the next key, a second tap disarms it; held under one finger they apply
// to every key the others press. Fn stays on until tapped again: numbers are
// F1–F12, arrows Home/End/Page Up/Page Down, Backspace is Delete.
// One touch area covers all keys, because a MouseArea gets one finger only and
// fast typing has two down at once. A key types as it goes down (the ones that
// change the keyboard itself wait for the finger to lift), and a touch between
// two keys counts for the nearer one.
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
    property bool alt: false
    property bool fn: false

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
    // The keycap's corner: the character Shift would swap to (not a letter's
    // own capital)
    function hintFor(code) {
        const pair = table[code] ?? us[code];
        if (!pair || table !== th && isLetter(code))
            return "";
        return pair[shiftedFor(code) ? 0 : 1];
    }
    // Thai marks that sit on a letter get a dotted circle on the keycap
    function capText(ch) {
        return /^[ัิ-ฺ็-๎]$/.test(ch) ? "◌" + ch : ch;
    }

    // Rows: a number is a character key's code; an object is a special key
    // (w in units; `gap` draws nothing). Up sits right above Down.
    readonly property var rows: [
        [41, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, { name: "backspace", w: 2 }],
        [{ name: "tab", w: 1.5, gap: !apps }, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, { code: 43, w: 1.5 }],
        [{ name: "caps", w: 1.75 }, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, { name: "enter", w: 2.25 }],
        [{ name: "shift", w: 2 }, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53].concat(apps
            ? [{ name: "up" }, { name: "shift", w: 2 }] : [{ name: "shift", w: 3 }]),
        bottomRow()
    ]
    // Space takes what the others leave
    function bottomRow() {
        const left = apps ? [{ name: "ctrl", w: 1.25 }, { name: "fn" }, { name: "super" }, { name: "alt" }, { name: "esc" }] : [];
        if (showLayout)
            left.push({ name: "layout", w: apps ? 1 : 1.5 });
        const right = showFloat ? [{ name: "float" }] : [];
        if (apps)
            right.push({ name: "left" }, { name: "down" }, { name: "right" });
        if (showHide)
            right.push({ name: "hide", w: apps ? 1 : 1.5 });
        const used = left.concat(right).reduce((n, k) => n + (k.w ?? 1), 0);
        return left.concat([{ name: "space", w: 15 - used }], right);
    }
    // Every key with its row and its place in the row (units)
    readonly property var keys: {
        const out = [];
        for (let r = 0; r < rows.length; r++) {
            let at = 0;
            for (const e of rows[r]) {
                const k = typeof e === "number" ? { code: e } : e;
                const w = k.w ?? 1;
                if (!k.gap)
                    out.push({ code: k.code, name: k.name ?? "", row: r, at: at, w: w });
                at += w;
            }
        }
        return out;
    }

    // What the Fn layer makes of a key
    readonly property var fnNames: ({ backspace: "delete", left: "home", right: "end", up: "pageup", down: "pagedown" })
    function nameOf(k) {
        if (!fn || !apps)
            return k.name;
        if (k.code >= 2 && k.code <= 13)
            return "f" + (k.code - 1);
        return fnNames[k.name] ?? k.name;
    }
    // Key codes of the named keys (what a modifier can go with)
    readonly property var namedCodes: ({
        space: 57, backspace: 14, enter: 28, tab: 15, esc: 1, left: 105, right: 106, up: 103, down: 108,
        home: 102, end: 107, pageup: 104, pagedown: 109, delete: 111,
        f1: 59, f2: 60, f3: 61, f4: 62, f5: 63, f6: 64, f7: 65, f8: 66, f9: 67, f10: 68, f11: 87, f12: 88
    })
    readonly property var glyphs: ({
        backspace: ["backspace", "⌫"], enter: ["keyboard_return", "⏎"], tab: ["keyboard_tab", "⇥"],
        shift: ["shift", "⇧"], caps: ["keyboard_capslock", "⇪"],
        left: ["keyboard_arrow_left", "←"], right: ["keyboard_arrow_right", "→"],
        up: ["keyboard_arrow_up", "↑"], down: ["keyboard_arrow_down", "↓"],
        hide: ["keyboard_hide", "HIDE"]
    })
    readonly property var words: ({
        esc: "ESC", ctrl: "CTRL", super: "SUPER", alt: "ALT", fn: "FN",
        delete: "DEL", home: "HOME", end: "END", pageup: "PG UP", pagedown: "PG DN"
    })

    // ── Modifiers ──
    readonly property var modProps: ({ shift: "shift", ctrl: "ctrl", super: "meta", alt: "alt" })
    function isMod(name) { return modProps[name] !== undefined; }
    // After a key: one-shot modifiers go out, one still under a finger stays
    // until it lifts
    function spend() {
        for (const name in modProps) {
            if (!pad[modProps[name]])
                continue;
            const f = Object.values(fingers).find(f => f.k.name === name);
            if (f)
                f.used = true;
            else
                pad[modProps[name]] = false;
        }
    }

    // ── Pressing ──
    // Fingers down, by touch point: { i: index, k: key, used, wasOn }; and
    // which key indexes are down, for drawing
    property var fingers: ({})
    property var downKeys: ({})
    function showDown() {
        const d = {};
        for (const f of Object.values(fingers))
            d[f.i] = true;
        downKeys = d;
    }

    // These change or close the keyboard: they wait for the finger to lift
    function onLift(name) { return name === "layout" || name === "float" || name === "hide"; }
    readonly property var repeats: ["backspace", "delete", "left", "right", "up", "down", "pageup", "pagedown", "space"]

    // Sends a key once, with the modifiers in `mods`
    function send(k, name, mods) {
        const isChar = k.code !== undefined && !/^f\d+$/.test(name);
        // Shift alone is part of a character; on the other keys it is a
        // modifier (Shift+Left selects), but not on Backspace and Space
        const strong = mods.some(m => m !== "shift");
        const alone = mods.length > 0 && apps && !isChar && name !== "space" && name !== "backspace";
        if (strong || alone)
            chord(isChar ? k.code : namedCodes[name], mods);
        else if (isChar)
            typed(k.code, shiftedFor(k.code), charFor(k.code));
        else if (name === "space")
            typed(57, false, " ");
        else
            special(name);
    }

    function pressKey(id, i) {
        if (i < 0)
            return;
        const k = keys[i];
        const name = nameOf(k);
        const f = { i: i, k: k, used: false, wasOn: false };
        if (isMod(name)) {
            f.wasOn = pad[modProps[name]];
            pad[modProps[name]] = true;
        }
        fingers[id] = f;
        showDown();
        if (isMod(name) || onLift(name))
            return;
        if (name === "caps") {
            caps = !caps;
        } else if (name === "fn") {
            fn = !fn;
        } else {
            const mods = ["ctrl", "super", "alt", "shift"].filter(m => pad[modProps[m]]);
            send(k, name, mods);
            spend();
            if (repeats.includes(name)) {
                repeat.finger = id;
                repeat.again = () => pad.send(k, name, mods);
                repeat.interval = 420;
                repeat.more = 100;
                repeat.restart();
            } else {
                repeat.stop();
            }
        }
    }
    function liftKey(id, i) {
        const f = fingers[id];
        if (!f)
            return;
        delete fingers[id];
        showDown();
        if (repeat.finger === id)
            repeat.stop();
        const name = f.k.name;
        if (isMod(name) && (f.used || f.wasOn) && !Object.values(fingers).some(o => o.k.name === name))
            pad[modProps[name]] = false;
        else if (onLift(name) && i === f.i)
            special(name);
    }
    // Nothing stays down when the keys go away under a finger
    function release() {
        repeat.stop();
        fingers = {};
        downKeys = {};
        shift = ctrl = meta = alt = false;
    }
    onVisibleChanged: if (!visible) release()

    // The key at a point: the nearest one in its row (-1: none)
    function keyAt(x, y) {
        const row = Math.max(0, Math.min(rows.length - 1, Math.floor((y - pad2 + gap / 2) / (keyH + gap))));
        const u = Math.max(0, Math.min(14.99, (x - pad2 + gap / 2) / (unit + gap)));
        return keys.findIndex(k => k.row === row && u >= k.at && u < k.at + k.w);
    }
    // The middle of a key, by name or key code (for tests)
    function centerOf(which) {
        const k = keys.find(k => k.name === which || String(k.code) === which);
        return k ? Qt.point(pad2 + (k.at + k.w / 2) * (unit + gap) - gap / 2, pad2 + k.row * (keyH + gap) + keyH / 2) : null;
    }

    Timer {
        id: repeat
        property var finger: null
        property var again: null
        // A lift can get lost on the way (seen once): a key never repeats on
        // and on by itself. Five seconds, then it has to be pressed again
        property int more: 0
        repeat: true
        onTriggered: {
            interval = 50;
            again();
            if (--more <= 0)
                stop();
        }
    }

    Rectangle {
        anchors.fill: parent
        color: pad.fill
    }

    Repeater {
        model: pad.keys

        Rectangle {
            id: key
            required property var modelData
            required property int index
            readonly property var k: modelData
            // Its name now (Fn renames some); "" for a character key
            readonly property string name: pad.nameOf(k)
            readonly property bool isChar: name === ""
            readonly property bool down: pad.downKeys[index] === true
            readonly property bool lit: name === "caps" && pad.caps || name === "fn" && pad.fn
                || pad.isMod(name) && pad[pad.modProps[name]]
            readonly property color ink: down ? pad.bg : lit ? pad.accentFg : isChar ? pad.fg : pad.mute
            x: pad.pad2 + k.at * (pad.unit + pad.gap)
            y: pad.pad2 + k.row * (pad.keyH + pad.gap)
            width: k.w * (pad.unit + pad.gap) - pad.gap
            height: pad.keyH
            radius: Math.min(12, pad.keyH * 0.22)
            color: down ? pad.fg : lit ? pad.accent : k.code !== undefined || name === "space" ? pad.keyColor : pad.modColor

            Text {
                anchors.centerIn: parent
                readonly property var gl: key.name === "float"
                    ? (pad.floating ? ["dock_to_bottom", "▁"] : ["picture_in_picture", "▭"]) : pad.glyphs[key.name]
                readonly property bool icon: gl !== undefined && pad.iconFamily !== ""
                text: key.isChar ? pad.capText(pad.charFor(key.k.code))
                    : key.name === "layout" ? pad.layoutLabel
                    : key.name === "space" ? ""
                    : gl ? gl[icon ? 0 : 1] : pad.words[key.name] ?? key.name.toUpperCase()
                color: key.ink
                font.family: icon ? pad.iconFamily : pad.family
                font.styleName: icon ? "" : "Regular"
                font.variableAxes: icon ? pad.iconAxes : ({})
                // Words and labels are small; characters and glyphs are not
                readonly property bool word: !key.isChar && !icon && (!gl || text.length > 1)
                readonly property real wordSize: Math.round(Math.min(pad.keyH * 0.28, pad.unit * 0.22))
                font.pixelSize: key.isChar ? Math.round(pad.keyH * 0.4) : word ? wordSize : Math.round(pad.keyH * 0.42)
                font.letterSpacing: word ? wordSize * 0.06 : 0
            }
            Text {
                visible: key.isChar && text !== ""
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: Math.round(pad.keyH * 0.06)
                anchors.rightMargin: Math.round(pad.keyH * 0.14)
                text: key.isChar ? pad.capText(pad.hintFor(key.k.code)) : ""
                color: key.down ? pad.bg : pad.mute
                opacity: 0.75
                font.family: pad.family
                font.styleName: "Regular"
                font.pixelSize: Math.max(10, Math.round(pad.keyH * 0.24))
            }
        }
    }

    // Takes every touch and click on the keyboard: none reach the page below
    MultiPointTouchArea {
        anchors.fill: parent
        onPressed: points => {
            for (const p of points)
                pad.pressKey(p.pointId, pad.keyAt(p.x, p.y));
        }
        onReleased: points => {
            for (const p of points)
                pad.liftKey(p.pointId, pad.keyAt(p.x, p.y));
        }
        onCanceled: points => {
            for (const p of points)
                pad.liftKey(p.pointId, -1);
        }
    }
}
