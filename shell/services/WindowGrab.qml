pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.core

// Windows in the hand: four fingers on a touch screen move and resize the
// window under them (SomeShell.md section 5, "Touch"). services/Gestures.qml
// passes on what the helper says; positions are logical px on the touch
// monitor.
//   hold, then drag   a floating window follows the fingers, and pinching or
//                     spreading them resizes it on the way. A tiled one is
//                     lifted out (smaller, under the hand) and goes back into
//                     the tiles beside the window it is dropped on
//   pinch or spread   a floating window: as above. A tiled one: its split
//                     moves. A maximized one goes back to its place
//   tap               floats the window (in the middle) or tiles it again
Singleton {
    id: root

    property var mon: null           // the touch monitor (HyprlandMonitor)
    property real sw: 0              // its logical size
    property real sh: 0
    // "" (nothing in the hand), "free", "ready" (a tiled window, not lifted
    // before the fingers move: a resting hand changes nothing), "lift", "split"
    property string mode: ""
    property string address: ""

    // What was asked while Hyprland's windows are read, and the last drag
    property var ask: null           // { what: hold|pinch|tap|drop, x, y }
    property bool dropped: false
    property var drag: [0, 0, 0, 0]
    property var from: null          // { x, y, w, h } of the window (monitor px)
    property var hand: [0, 0]        // where the fingers grabbed
    property string how: ""
    property var signs: [0, 0]       // split: which way a bigger window moves it
    property var given: [0, 0]       // split: how much was sent so far

    readonly property int minW: 240
    readonly property int minH: 160

    function start(what, x, y) {
        if (mode !== "")
            finish();
        dropped = false;
        drag = [0, 0, 0, 0];
        hand = [x, y];
        how = what;
        read({ what: what, x: x, y: y });
    }
    function move(d) {
        drag = d;
        if (mode !== "" && !frame.running)
            frame.start();
    }
    function drop() {
        dropped = true;
        if (mode === "")
            return;                  // still reading: `begin` sees it
        frame.stop();
        apply();
        if (mode === "lift")
            read({ what: "drop", x: hand[0] + drag[0], y: hand[1] + drag[1] });
        else
            finish();
    }

    // ---- What Hyprland has now -----------------------------------------------
    function read(q) {
        ask = q;
        reader.running = false;
        reader.running = true;
    }
    Process {
        id: reader
        command: ["bash", "-c", "jq -cn --argjson c \"$(hyprctl -j clients)\" --argjson m \"$(hyprctl -j monitors)\" '{c: $c, m: $m}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const q = root.ask;
                if (!q || text === "")
                    return;
                root.ask = null;
                let d;
                try {
                    d = JSON.parse(text);
                } catch (e) {
                    root.finish();
                    return;
                }
                q.what === "drop" ? root.putBack(d, q) : root.begin(d, q);
            }
        }
    }
    // The windows on the monitor now, in its own px: floating ones first, the
    // most recent on top
    function shown(d) {
        const m = d.m.find(m => m.name === root.mon?.name);
        if (!m)
            return [];
        const special = m.specialWorkspace?.name ?? "";
        const ws = special !== "" ? special : m.activeWorkspace?.name;
        return d.c.filter(c => c.mapped && !c.hidden && c.monitor === m.id && (c.workspace.name === ws || c.pinned))
            .sort((a, b) => (b.floating - a.floating) || (a.focusHistoryID - b.focusHistoryID))
            .map(c => ({ address: c.address, x: c.at[0] - m.x, y: c.at[1] - m.y, w: c.size[0], h: c.size[1], floating: c.floating, full: c.fullscreen }));
    }
    // The window under a point; a hand is bigger than a small floating
    // window, so those count a little around them too
    function under(list, x, y) {
        const at = (w, by) => x >= w.x - by && y >= w.y - by && x <= w.x + w.w + by && y <= w.y + w.h + by;
        const big = list.find(w => w.full > 0);
        return list.find(w => w.floating && at(w, 40)) ?? (big && at(big, 20) ? big : null) ?? list.find(w => !w.floating && at(w, 20)) ?? null;
    }

    // ---- Doing it ----------------------------------------------------------------
    function lua(lines) {
        Hyprland.dispatch("function() " + lines.map(l => "hl.dispatch(hl.dsp." + l + ")").join(" ") + " end");
    }
    readonly property string win: `window = "address:${address}"`
    function placed(x, y, w, h) {
        return [`window.resize({ x = ${Math.round(w)}, y = ${Math.round(h)}, ${win} })`,
            `window.move({ x = ${Math.round((mon?.x ?? 0) + x)}, y = ${Math.round((mon?.y ?? 0) + y)}, ${win} })`];
    }

    function begin(d, q) {
        const list = shown(d);
        const w = under(list, q.x, q.y);
        // A fullscreen window (a game, a film) is left alone
        if (!w || w.full > 1)
            return;
        address = w.address;
        if (q.what === "tap") {
            if (w.floating) {
                lua([`window.float({ action = "off", ${win} })`]);
            } else {
                const fw = sw * 0.6, fh = sh * 0.65;
                lua((w.full ? [`window.fullscreen({ mode = "maximized", action = "unset", ${win} })`] : [])
                    .concat([`window.float({ action = "on", ${win} })`], placed((sw - fw) / 2, (sh - fh) / 2 + 20, fw, fh), [`focus({ ${win} })`]));
            }
            return;
        }
        if (w.full && q.what === "pinch") {
            lua([`window.fullscreen({ mode = "maximized", action = "unset", ${win} })`]);
            return;
        }
        if (w.floating) {
            from = { x: w.x, y: w.y, w: w.w, h: w.h };
            mode = "free";
            lua([`window.set_prop({ prop = "no_anim", value = "1", ${win} })`, `focus({ ${win} })`, `window.bring_to_top({ ${win} })`]);
        } else if (q.what === "pinch") {
            // Hyprland moves the split right or down: that makes a window
            // whose split is on its left or top smaller. No neighbor on
            // either side: nothing to move
            const edge = 24, band = Theme.shape.band + edge;
            const l = w.x > edge, r = w.x + w.w < sw - edge;
            const t = w.y > band, b = list.some(o => !o.floating && o.address !== w.address && o.y >= w.y + w.h && o.x < w.x + w.w && o.x + o.w > w.x);
            signs = [r ? 1 : l ? -1 : 0, b ? 1 : t ? -1 : 0];
            given = [0, 0];
            mode = "split";
        } else {
            const fw = Math.min(w.w, sw * 0.42), fh = Math.min(w.h, sh * 0.42);
            from = { x: q.x - fw / 2, y: q.y - fh / 2, w: fw, h: fh, full: w.full > 0 };
            mode = "ready";
        }
        if (dropped)
            drop();                  // the fingers were faster than the reading
        else
            frame.start();
    }

    // One step a frame however often the fingers report
    Timer {
        id: frame
        interval: 8
        onTriggered: root.apply()
    }
    // Fingers never keep exactly the same distance while they move: a hold
    // resizes only past a little pinching
    function spread(v) {
        const dead = how === "hold" ? 36 : 0;
        return Math.abs(v) <= dead ? 0 : (v - Math.sign(v) * dead) * 2;
    }
    function apply() {
        const [dx, dy, sx, sy] = drag;
        if (mode === "split") {
            const x = Math.round(spread(sx) * signs[0]), y = Math.round(spread(sy) * signs[1]);
            if (x === given[0] && y === given[1])
                return;
            lua([`window.resize({ x = ${x - given[0]}, y = ${y - given[1]}, relative = true, ${win} })`]);
            given = [x, y];
            return;
        }
        if (mode === "ready" && Math.hypot(dx, dy) > 24) {
            mode = "lift";
            lua((from.full ? [`window.fullscreen({ mode = "maximized", action = "unset", ${win} })`] : [])
                .concat([`window.set_prop({ prop = "no_anim", value = "1", ${win} })`, `window.float({ action = "on", ${win} })`]));
        }
        if (mode !== "free" && mode !== "lift")
            return;
        const w = mode === "lift" ? from.w : Math.max(Math.min(minW, from.w), Math.min(sw, from.w + spread(sx)));
        const h = mode === "lift" ? from.h : Math.max(Math.min(minH, from.h), Math.min(sh - Theme.shape.band, from.h + spread(sy)));
        // Around the window's middle, and always with a part to take it back by
        const x = Math.max(120 - w, Math.min(sw - 120, from.x + dx - (w - from.w) / 2));
        const y = Math.max(Theme.shape.band, Math.min(sh - 80, from.y + dy - (h - from.h) / 2));
        lua(placed(x, y, w, h));
    }

    // A lifted window goes back into the tiles beside the one it was dropped
    // on (Hyprland splits the focused window, on the cursor's side)
    function putBack(d, q) {
        const other = shown(d).find(w => !w.floating && w.address !== address && q.x >= w.x - 12 && q.y >= w.y - 12 && q.x <= w.x + w.w + 12 && q.y <= w.y + w.h + 12);
        lua((other ? [`focus({ window = "address:${other.address}" })`] : [])
            .concat([`cursor.move({ x = ${Math.round((mon?.x ?? 0) + q.x)}, y = ${Math.round((mon?.y ?? 0) + q.y)} })`,
                `window.set_prop({ prop = "no_anim", value = "unset", ${win} })`, `window.float({ action = "off", ${win} })`, `focus({ ${win} })`]));
        mode = "";
    }
    function finish() {
        frame.stop();
        if (mode === "lift")
            lua([`window.set_prop({ prop = "no_anim", value = "unset", ${win} })`, `window.float({ action = "off", ${win} })`]);
        else if (mode === "free")
            lua([`window.set_prop({ prop = "no_anim", value = "unset", ${win} })`]);
        mode = "";
    }
}
