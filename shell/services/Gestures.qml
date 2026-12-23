pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.core

// Gestures with three and four fingers on a touch screen (SomeShell.md
// section 5, "Touch"). The helper (touch/, installed to
// ~/.local/lib/someshell/someshell-touch) watches the touch screen beside
// Hyprland and tells what the fingers did; a sideways three-finger swipe it
// passes to Hyprland itself, so the workspaces follow the fingers.
//   3 left/right  the next / previous workspace
//   3 down        the overview
//   3 up          closes the overview, else opens the island on Search
//   3 tap         shows or hides the on-screen keys
//   4 left/right  takes the window along to the next / previous workspace
//   4 up          maximizes the window, or puts it back
//   4 tap         floats the window, or tiles it again
//   4 hold, drag  moves the window; pinch or spread resizes it
//                 (services/WindowGrab.qml)
// It runs only while a touch screen exists and nothing else owns the fingers
// (lock screen, edit mode, capture picker, game mode).
Singleton {
    id: root

    readonly property string helper: Paths.home + "/.local/lib/someshell/someshell-touch"
    property bool installed: false
    readonly property var mon: Hyprland.monitors.values.find(m => m.name === (Touch.monitor || Hyprland.monitors.values[0]?.name)) ?? null
    readonly property var screen: Quickshell.screens.find(s => s.name === mon?.name) ?? null
    readonly property int transform: Displays.live.find(m => m.name === mon?.name)?.transform ?? 0
    readonly property bool wanted: installed && Config.touch.gestures && Touch.hasTouch && Touch.access && screen !== null
        && !Locker.shown && !Ui.editing && !Capture.picking && !GameMode.active

    // Three or more fingers are down: what one finger was doing is off
    // (the overview drops its drag)
    property bool active: false
    property bool follows: false
    property string last: ""

    // What the helper was started for: anything of it changing (a screen
    // plugged in, the monitor turned) starts it again
    readonly property string setup: wanted ? [Math.round(screen.width), Math.round(screen.height), transform, Touch.touchScreens.join("|")].join(" ") : ""
    onSetupChanged: again.restart()
    Timer {
        id: again
        interval: 100
        onTriggered: {
            if (run.running) {
                run.anew = true;        // onExited starts it again
                run.running = false;
            } else
                root.start();
        }
    }
    function start() {
        if (setup === "")
            return;
        run.command = ["setpriv", "--pdeathsig", "TERM", helper].concat(setup.split(" ").slice(0, 3));
        run.running = true;
    }

    Process {
        id: run
        property real since: 0
        property bool anew: false
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => root.take(line)
        }
        stderr: SplitParser {
            onRead: line => console.warn("someshell-touch:", line)
        }
        onStarted: since = Date.now()
        onExited: {
            root.active = false;
            WindowGrab.drop();
            // Stopped for a new setup, or its touch screen went away; a
            // helper that ends at once is not started over and over
            // (a screen that went away may be back in a moment: give it one)
            again.interval = anew ? 100 : 1000;
            if (anew || Date.now() - since > 1000)
                again.restart();
            anew = false;
        }
    }

    // Fingers on the on-screen keys are typing
    readonly property string avoid: {
        const w = Ui.oskWindow;
        if (!w || w.screen?.name !== screen?.name)
            return "avoid";
        const r = w.keysRect;
        return ["avoid", r.x, r.y, r.width, r.height].map(v => typeof v === "number" ? Math.round(v) : v).join(" ");
    }
    onAvoidChanged: tell()
    function tell() {
        if (run.running)
            run.write(avoid + "\n");
    }

    function take(line) {
        const words = line.split(" ");
        const [what, a, b] = words;
        if (what === "drag") {
            WindowGrab.move(words.slice(1).map(Number));
            return;
        }
        if (what === "ready") {
            follows = a === "follow";
            tell();
        } else if (what === "begin") {
            active = true;
        } else if (what === "end") {
            active = false;
        } else if (what === "grab") {
            last = line;
            if (!Ui.overview && !Ui.open)
                hold(a, Number(b), Number(words[3]));
        } else if (what === "drop") {
            WindowGrab.drop();
        } else if (what === "tap" && a === "4") {
            last = line;
            if (!Ui.overview && !Ui.open)
                hold("tap", Number(b), Number(words[3]));
        } else if (what === "swipe" || what === "tap") {
            last = line;
            act(a, what === "tap" ? "tap" : b);
        }
    }

    function hold(what, x, y) {
        WindowGrab.mon = mon;
        WindowGrab.sw = screen.width;
        WindowGrab.sh = screen.height;
        WindowGrab.start(what, x, y);
    }

    // The workspace `by` steps away, 10 → 1 and 1 → 10 (as workspace_step)
    function step(by) {
        const id = mon?.activeWorkspace?.id ?? 1;
        return ((id >= 1 && id <= 10 ? id : 1) - 1 + by + 10) % 10 + 1;
    }
    function act(fingers, way) {
        const side = way === "left" ? 1 : way === "right" ? -1 : 0;
        const name = mon?.name ?? "";
        if (fingers === "3") {
            if (side)
                Hyprland.dispatch(`hl.dsp.focus({ workspace = ${step(side)} })`);
            else if (way === "down" && !Ui.overview)
                Ui.openOverview(name);
            else if (way === "up" && Ui.overview)
                Ui.closeOverview();
            else if (way === "up") {
                Ui.monitor = name;
                Ui.openPage("search");
            } else if (way === "tap")
                Ui.toggleOsk();
        } else if (fingers === "4" && !Ui.overview) {
            if (side)
                Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${step(side)} })`);
            else if (way === "up")
                Hyprland.dispatch(`hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })`);
        }
    }

    Process {
        running: true
        command: ["test", "-x", root.helper]
        onExited: code => root.installed = code === 0
    }
}
