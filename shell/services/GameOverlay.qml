pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.core

// The game overlay (SomeShell.md section 5): which panels are on, where they
// are and what they show. overlay/OverlayWindow.qml draws them; Super+G opens
// its edit view (`editing`). Saved in ~/.config/someshell/overlay.json.
//
// Positions are fractions of the room a panel has on the screen (0 left or
// top, 1 right or bottom), so they fit every monitor. Panels are on `monitor`,
// where the edit view was last opened; Translate is on its window's.
//
// Translate: a box of one window (fractions of the window, remembered per app
// in `areas`) is read by the helper in watch/ while the window is on screen,
// and its text translated once per line (`cache`).
Singleton {
    id: root

    readonly property var kinds: [
        { id: "lyrics", label: "Lyrics", icon: "lyrics", at: [0.5, 0.9] },
        { id: "translate", label: "Translate", icon: "translate", at: [0.5, 0.75] },
        { id: "stats", label: "Performance", icon: "monitoring", at: [0.01, 0.02] },
        { id: "clock", label: "Clock", icon: "schedule", at: [0.99, 0.02] },
        { id: "timer", label: "Timer", icon: "timer", at: [0.99, 0.14] },
        { id: "crosshair", label: "Crosshair", icon: "point_scan", at: [0.5, 0.5] }
    ]
    function kind(id) { return kinds.find(k => k.id === id) ?? null; }

    // ── What is saved ──
    readonly property var defaults: ({
        lyrics: { on: false, games: false, size: 1, card: false, next: true },
        translate: { on: false, games: false, size: 1, card: true, original: false, read: "eng", into: "auto" },
        stats: { on: false, games: true, size: 1, card: true },
        clock: { on: false, games: true, size: 1, card: true, played: true },
        timer: { on: false, games: false, size: 1, card: true, minutes: 0 },
        crosshair: { on: false, games: true, size: 1, shape: "cross", color: "#ffffff" }
    })
    // Every panel's options, the saved ones over the defaults
    readonly property var panels: {
        const out = {};
        for (const k of kinds)
            out[k.id] = Object.assign({ x: k.at[0], y: k.at[1] }, defaults[k.id], adapter.panels[k.id] ?? {});
        return out;
    }
    function set(id, changes) {
        if (!kind(id))
            return;
        const all = Object.assign({}, adapter.panels);
        all[id] = Object.assign({}, all[id] ?? {}, changes);
        adapter.panels = all;
    }
    function toggle(id) { set(id, { on: !panels[id].on }); }

    FileView {
        id: file
        path: Paths.config + "/overlay.json"
        watchChanges: true
        property real lastWrite: 0
        onFileChanged: if (Date.now() - lastWrite > 600) reload()
        onAdapterUpdated: {
            lastWrite = Date.now();
            writeAdapter();
        }
        JsonAdapter {
            id: adapter
            property var panels: ({})
            property var areas: ({})
            property string monitor: ""
        }
    }

    // ── Where, and the edit view ──
    readonly property string monitor: Quickshell.screens.some(s => s.name === adapter.monitor) ? adapter.monitor
        : Quickshell.screens[0]?.name ?? ""
    property bool editing: false
    property string chosen: "lyrics"    // whose options the edit view shows
    property bool choosing: false       // drawing Translate's box

    function open() {
        if (editing || Locker.locked)
            return;
        const name = Hyprland.focusedMonitor?.name ?? "";
        Ui.close();
        if (name && name !== adapter.monitor)
            adapter.monitor = name;
        choosing = false;
        Hyprland.refreshToplevels();
        look.restart();
        editing = true;
    }
    function close() {
        choosing = false;
        editing = false;
    }
    // Close, and do something once the view is off the screen
    function closeThen(what) {
        close();
        after.what = what;
        after.restart();
    }
    Timer {
        id: after
        property var what: null
        interval: 250
        onTriggered: { what?.(); what = null; }
    }

    // ── What shows now ──
    function workspaceOf(name) { return Hyprland.monitors.values.find(m => m.name === name)?.activeWorkspace ?? null; }
    function gameOn(name) { return GameMode.active || Ui.fullscreenOn(workspaceOf(name)); }
    readonly property bool inGame: gameOn(monitor)
    // (Translate is wherever its window is)
    readonly property bool translateInGame: gameOn(targetMonitor)
    function has(id) {
        if (id === "lyrics")
            return Media.playing && Lyrics.status === "synced" && Lyrics.shown;
        if (id === "translate")
            return translation !== "" && targetShown;
        return true;
    }
    // The panels one monitor draws. None: no window there at all, which keeps
    // a fullscreen game's direct scanout
    function shownOn(name) {
        const out = [];
        for (const k of kinds) {
            const p = panels[k.id];
            if (!p.on || name !== (k.id === "translate" ? targetMonitor : monitor))
                continue;
            if (editing ? k.id !== "translate" || has(k.id) : (!p.games || (k.id === "translate" ? translateInGame : inGame)) && has(k.id))
                out.push(k.id);
        }
        return out;
    }
    readonly property bool lyricsWanted: panels.lyrics.on && (!panels.lyrics.games || inGame || editing)
    // (what components/LyricsWatch.qml does; services never import components)
    readonly property bool lyricsUsed: lyricsWanted && Media.playing
    property bool lyricsCounted: false
    onLyricsUsedChanged: {
        if (lyricsUsed === lyricsCounted)
            return;
        lyricsCounted = lyricsUsed;
        Lyrics.viewers += lyricsUsed ? 1 : -1;
        Media.watchers += lyricsUsed ? 1 : -1;
    }

    // ── Timer ──
    property real timerFrom: 0      // when it was started (ms), 0 while it stands
    property real timerDone: 0      // ms run before that
    readonly property bool timerRuns: timerFrom > 0
    property int timerShown: 0      // seconds on the panel
    readonly property int timerLimit: panels.timer.minutes * 60
    function timerRan() { return timerDone + (timerRuns ? Date.now() - timerFrom : 0); }
    function timerToggle() {
        if (timerRuns) {
            timerDone = timerRan();
            timerFrom = 0;
        } else {
            if (timerLimit > 0 && timerDone >= timerLimit * 1000)
                timerDone = 0;
            timerFrom = Date.now();
        }
        timerRead();
    }
    function timerReset() {
        timerFrom = 0;
        timerDone = 0;
        timerRead();
    }
    function timerRead() {
        const ran = timerRan();
        if (timerLimit > 0 && ran >= timerLimit * 1000 && timerRuns) {
            timerDone = timerLimit * 1000;
            timerFrom = 0;
            Ui.showAlert("Time is up", panels.timer.minutes + (panels.timer.minutes === 1 ? " minute" : " minutes"), "Timer", "timer");
        }
        timerShown = timerLimit > 0 ? Math.max(0, Math.ceil((timerLimit * 1000 - ran) / 1000)) : Math.floor(ran / 1000);
        second.interval = 1000 - Math.floor(timerRan()) % 1000 + 5;
    }
    onTimerLimitChanged: timerReset()
    Timer {
        id: second
        running: root.timerRuns
        repeat: true
        onTriggered: root.timerRead()
    }

    // ── How long the game has run (minutes; -1 for none) ──
    property real gameSince: 0
    readonly property int played: gameSince > 0 ? Math.max(0, Math.floor((Clock.now - gameSince) / 60000)) : -1
    readonly property bool playedWanted: panels.clock.on && panels.clock.played && inGame
    readonly property int gamePid: playedWanted ? gameWindow()?.lastIpcObject?.pid ?? 0 : 0
    // The fullscreen window on the overlay's monitor, else the focused one
    // there: not a window used meanwhile on the other monitor
    function gameWindow() {
        const ws = workspaceOf(monitor);
        const full = Hyprland.toplevels.values.find(t => t.workspace === ws && ((t.lastIpcObject?.fullscreen ?? 0) & 2));
        const now = Hyprland.activeToplevel;
        return full ?? (now?.workspace === ws ? now : null);
    }
    onGamePidChanged: {
        if (gamePid > 0)
            age.exec(["ps", "-o", "etimes=", "-p", String(gamePid)]);
        else if (!playedWanted)
            gameSince = 0;
    }
    Process {
        id: age
        stdout: StdioCollector {
            onStreamFinished: root.gameSince = text.trim() ? Date.now() - Number(text.trim()) * 1000 : 0
        }
    }

    // ── Translate ──
    readonly property string helper: Paths.home + "/.local/lib/someshell/someshell-watch"
    property bool helperThere: false
    property var languages: ["eng"]     // what tesseract can read
    // Looked up when Translate is first wanted, and when the edit view opens
    // (a `running:` binding would run it again on every change of a panel)
    readonly property bool translateOn: panels.translate.on
    onTranslateOnChanged: {
        if (!translateOn)
            return;
        probe.running = true;
        Hyprland.refreshToplevels();
        look.restart();
    }
    onEditingChanged: if (editing) probe.running = true
    Process {
        id: probe
        command: ["sh", "-c", "[ -x \"$1\" ] && echo yes || echo no; tesseract --list-langs 2>/dev/null | tail -n +2", "sh", root.helper]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                root.helperThere = lines[0] === "yes";
                root.languages = lines.slice(1).filter(l => l && l !== "osd" && l !== "equ");
            }
        }
    }
    readonly property bool canTranslate: helperThere && languages.length > 0

    // The window it reads: the last focused one with a box, while it is open
    property string target: ""      // its address
    readonly property var targetTop: Hyprland.toplevels.values.find(t => t.address === target) ?? null
    readonly property var targetInfo: targetTop?.lastIpcObject ?? null
    readonly property string targetMonitor: targetTop?.monitor?.name ?? monitor
    readonly property bool targetShown: {
        const ws = targetTop?.workspace;
        return !!ws && Hyprland.monitors.values.some(m => m.activeWorkspace === ws);
    }
    readonly property var area: adapter.areas[targetInfo?.class ?? ""] ?? null
    // The box on its monitor, in the monitor's own logical pixels
    readonly property rect areaRect: {
        const i = targetInfo, m = targetTop?.monitor;
        if (!i || !m || !area || !i.at)
            return Qt.rect(0, 0, 0, 0);
        return Qt.rect(i.at[0] - m.x + area.x * i.size[0], i.at[1] - m.y + area.y * i.size[1], area.w * i.size[0], area.h * i.size[1]);
    }
    function pickTarget() {
        // (Quickshell knows no active window until the focus first changes)
        const t = Hyprland.activeToplevel ?? Hyprland.toplevels.values.find(t => t.lastIpcObject?.focusHistoryID === 0);
        if (t && adapter.areas[t.lastIpcObject?.class ?? ""])
            target = t.address;
    }
    // A box drawn on a monitor (its logical pixels): of the frontmost window
    // under its middle. False when there is none
    function setArea(name, box) {
        const m = Hyprland.monitors.values.find(m => m.name === name);
        if (!m || box.width < 24 || box.height < 12)
            return false;
        const cx = m.x + box.x + box.width / 2, cy = m.y + box.y + box.height / 2;
        let best = null;
        for (const t of Hyprland.toplevels.values) {
            const i = t.lastIpcObject;
            if (!i?.at || t.workspace !== m.activeWorkspace || cx < i.at[0] || cy < i.at[1] || cx > i.at[0] + i.size[0] || cy > i.at[1] + i.size[1])
                continue;
            if (!best || i.focusHistoryID < best.lastIpcObject.focusHistoryID)
                best = t;
        }
        if (!best)
            return false;
        const i = best.lastIpcObject;
        const x0 = Math.max(0, (m.x + box.x - i.at[0]) / i.size[0]), y0 = Math.max(0, (m.y + box.y - i.at[1]) / i.size[1]);
        const x1 = Math.min(1, (m.x + box.x + box.width - i.at[0]) / i.size[0]), y1 = Math.min(1, (m.y + box.y + box.height - i.at[1]) / i.size[1]);
        const all = Object.assign({}, adapter.areas);
        all[i.class] = { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
        adapter.areas = all;
        target = best.address;
        return true;
    }
    function clearArea() {
        const all = Object.assign({}, adapter.areas);
        delete all[targetInfo?.class ?? ""];
        adapter.areas = all;
    }

    Connections {
        target: Hyprland
        enabled: root.panels.translate.on || root.playedWanted
        function onRawEvent(event) {
            if (["activewindowv2", "openwindow", "fullscreen", "changefloatingmode", "movewindowv2", "workspacev2", "moveworkspacev2", "monitoraddedv2", "monitorremovedv2"].includes(event.name)) {
                Hyprland.refreshToplevels();
                look.restart();
            }
        }
    }
    // (the refresh answers a moment later)
    Timer {
        id: look
        interval: 120
        onTriggered: root.pickTarget()
    }

    // What the helper should be doing: another window, box or language starts
    // it again
    readonly property string watchKey: panels.translate.on && (!panels.translate.games || translateInGame || editing) && canTranslate && targetShown && area && !choosing && targetInfo?.stableId
        ? [targetInfo.stableId, area.x.toFixed(4), area.y.toFixed(4), area.w.toFixed(4), area.h.toFixed(4), readLanguage].join(" ") : ""
    readonly property string readLanguage: panels.translate.read.split("+").every(l => languages.includes(l)) ? panels.translate.read : languages[0] ?? "eng"
    property int tries: 0
    onWatchKeyChanged: {
        tries = 0;
        text = "";
        watcher.running = false;
        again.interval = 60;
        again.restart();
    }
    Timer {
        id: again
        onTriggered: {
            if (root.watchKey === "" || watcher.running)
                return;
            watcher.command = [root.helper].concat(root.watchKey.split(" "));
            watcher.running = true;
        }
    }
    Process {
        id: watcher
        stdout: SplitParser {
            onRead: line => {
                try {
                    const e = JSON.parse(line);
                    if (e.text !== undefined) {
                        root.tries = 0;
                        root.text = e.text;
                        Hyprland.refreshToplevels(); // where the window is now
                    }
                } catch (err) {}
            }
        }
        onExited: {
            // Ended by itself while still wanted: a few more tries
            if (root.watchKey !== "" && root.tries < 4) {
                root.tries++;
                again.interval = 1000 * root.tries;
                again.restart();
            }
        }
    }

    // The text on screen and its translation ("" while there is none)
    property string text: ""
    property string translation: ""
    property bool failed: false
    property var cache: ({})
    readonly property string into: panels.translate.into
    onIntoChanged: { cache = {}; translate(); }
    onTextChanged: translate()
    function translate() {
        // A line break in a subtitle is only its width; a new paragraph stays
        const t = text.trim();
        if (t === "") {
            gone.restart();
            return;
        }
        gone.stop();
        if (cache[t] !== undefined)
            translation = cache[t];
        else if (!asker.running)
            ask(t);
        // (else asked when the one under way is done)
    }
    // Subtitles come one after another: the panel stays through a short gap
    Timer {
        id: gone
        interval: 500
        onTriggered: root.translation = ""
    }
    function ask(t) {
        asker.asked = t;
        asker.askedInto = into;
        asker.command = [Quickshell.shellPath("lib/capture.sh"), "translate-quiet", t.replace(/\n/g, " "), into];
        asker.running = true;
    }
    Process {
        id: asker
        property string asked: ""
        property string askedInto: ""
        stdout: StdioCollector { id: answer }
        onExited: {
            // Another language was chosen meanwhile
            if (askedInto !== root.into)
                return root.translate();
            let r = null;
            try { r = JSON.parse(answer.text); } catch (e) {}
            root.failed = !r || !!r.error || !r.translation;
            const now = root.text.trim();
            if (!root.failed) {
                if (Object.keys(root.cache).length > 300)
                    root.cache = {};
                root.cache[asked] = r.translation;
            }
            if (now !== "" && now !== asked)
                root.translate();
            else if (now !== "" && !root.failed)
                root.translation = root.cache[asked];
        }
    }
}
