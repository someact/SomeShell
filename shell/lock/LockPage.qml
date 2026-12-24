import QtQuick
import Quickshell
import Quickshell.Io
import qs.core
import qs.components
import qs.services

// The lock page (SomeShell.md section 5): the keys, what every style shows,
// and the chosen style (Config.lock.style: Headline, IslandLock or Contents)
// drawn from it. Typing goes to Locker; the page only draws it.
// With a touch screen, on-screen keys (components/KeyPad.qml) type straight
// into the password: a tap on the page in touch mode or the keyboard button
// brings them up. The power button opens Sleep, Restart, Android (where the
// root service for it is installed) and Shut down; in a preview it only says
// what it would run.
FocusScope {
    id: root

    readonly property var c: Theme.paper
    // One unit is 1% of a 16:9 screen; other shapes fit by the shorter side
    readonly property real u: Math.min(width / 100, height / 56.25)
    // The monitor this page is on, for its wallpaper
    property string monitor: ""

    focus: true
    Component.onCompleted: forceActiveFocus()

    // Lines come in one after another; unlocking takes them all away
    property real enter: 0
    NumberAnimation on enter { from: 0; to: 1; duration: 700; easing.type: Easing.OutCubic }
    readonly property real leave: Locker.opening ? 1 : 0
    property real leaveAnim: leave
    Behavior on leaveAnim { NumberAnimation { duration: 260; easing.type: Easing.InCubic } }
    function step(i) {
        return Math.max(0, Math.min(1, (enter - i * 0.09) / 0.45)) * (1 - leaveAnim);
    }

    // A tap wakes the page; a finger's brings up the keys
    MouseArea {
        anchors.fill: parent
        onPressed: {
            root.forceActiveFocus();
            if (Touch.hasTouch && Touch.touchMode && !Touch.hasKeyboard)
                root.keysShown = true;
        }
    }

    property bool keysShown: false
    property bool powerOpen: false
    property string powerNote: ""
    // Things at the bottom step aside for the keys
    readonly property real lowAway: keysShown ? 0 : 1
    property real low: lowAway
    Behavior on low { NumberAnimation { duration: Motion.fast } }

    readonly property var powerActions: [
        { name: "Sleep", command: ["systemctl", "suspend"] },
        { name: "Restart", command: ["systemctl", "reboot"] }
    ].concat(DualBoot.available && DualBoot.service ? [{ name: "Android", android: true }] : [], [
        { name: "Shut down", command: ["systemctl", "poweroff"] }
    ])
    function runPower(a) {
        const dry = Locker.preview || Quickshell.env("SOMESHELL_DRY_POWER") === "1";
        powerOpen = false;
        if (dry) {
            powerNote = "Would run: " + (a.android ? "systemctl start someshell-android.service" : a.command.join(" "));
            return;
        }
        if (a.android)
            DualBoot.go();
        else
            Quickshell.execDetached(a.command);
    }

    Keys.onPressed: event => {
        const k = event.key;
        if (k === Qt.Key_Return || k === Qt.Key_Enter)
            Locker.submit();
        else if (k === Qt.Key_Backspace)
            (event.modifiers & Qt.ControlModifier) ? Locker.clear() : Locker.erase();
        else if (k === Qt.Key_Escape)
            Locker.cancel();
        else if (event.text.length > 0 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
            Locker.add(event.text);
        event.accepted = true;
    }
    // Hyprland sends no event for Caps Lock: ask after it is pressed
    Keys.onReleased: event => {
        if (event.key === Qt.Key_CapsLock)
            Keyboard.readCaps();
    }

    readonly property date seconds: ticking.date
    SystemClock {
        id: ticking
        precision: SystemClock.Seconds
    }

    // The host name, for the line under the user's name
    FileView {
        id: hostFile
        path: "/etc/hostname"
    }
    readonly property string host: hostFile.text().trim()
    readonly property string user: Quickshell.env("USER") || ""

    function romanYear(n) {
        const map = [[1000, "M"], [900, "CM"], [500, "D"], [400, "CD"], [100, "C"], [90, "XC"], [50, "L"], [40, "XL"], [10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]];
        let out = "";
        for (const [v, s] of map) {
            while (n >= v) {
                out += s;
                n -= v;
            }
        }
        return out;
    }

    // ── What every style says ──
    readonly property int away: Math.max(0, Math.round((Clock.now - Locker.lockedAt) / 60000))
    // Notifications since it locked, by app: names and counts only, a lock
    // screen is for everyone's eyes
    readonly property var missed: {
        const since = Locker.lockedAt.getTime();
        const by = {};
        for (const e of Notifications.history)
            if (e.time >= since)
                by[e.app] = (by[e.app] ?? 0) + 1;
        return Object.keys(by).map(app => ({ app: app, count: by[app] })).sort((a, b) => b.count - a.count);
    }
    readonly property int waiting: missed.reduce((n, m) => n + m.count, 0)

    readonly property string missedLine: missed.slice(0, 3).map(m => m.count + " " + m.app).join("  ·  ")
        + (missed.length > 3 ? "  ·  +" + (missed.length - 3) : "")

    // The line being sung (empty without synced lyrics, or with them off)
    readonly property bool singing: Config.lock.lyrics && Media.active && Media.playing && Lyrics.status === "synced" && Lyrics.shown
    readonly property string lyric: singing ? (Lyrics.line || "♪") : ""
    LyricsWatch { active: Config.lock.lyrics && Media.active && Media.playing }

    // ── The style ──
    Loader {
        anchors.fill: parent
        sourceComponent: ({ island: islandStyle, contents: contentsStyle })[Config.lock.style] ?? headlineStyle
    }
    Component { id: headlineStyle; Headline { page: root } }
    Component { id: islandStyle; IslandLock { page: root } }
    Component { id: contentsStyle; Contents { page: root } }

    // Where the on-screen keys begin (the bottom edge while they are away)
    readonly property real keysTop: height - keys.height * (1 - low)

    // What a preview's power button would have run
    Txt {
        visible: root.powerNote !== ""
        anchors.right: parent.right
        anchors.rightMargin: 7.5 * root.u
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 3.4 * root.u
        caps: true
        size: Math.max(10, 0.78 * root.u)
        color: root.c.mute
        text: root.powerNote
        opacity: root.low
    }

    // ── On-screen keys: typed straight into the password ──
    KeyPad {
        id: keys
        width: parent.width
        y: root.keysShown ? parent.height - height : parent.height
        visible: y < parent.height
        Behavior on y { NumberAnimation { duration: Motion.normal; easing.type: Motion.easing } }
        apps: false
        layout: Keyboard.code === "TH" ? "th" : "us"
        layoutLabel: Keyboard.code || "EN"
        bg: root.c.bg
        keyColor: root.c.raised
        fg: root.c.fg
        mute: root.c.mute
        accent: root.c.accent
        accentFg: root.c.onAccent
        family: Theme.font.family
        iconFamily: Theme.font.icons
        iconAxes: ({ "FILL": 0, "wght": 300, "opsz": 24 })
        onTyped: (code, shifted, text) => Locker.add(text)
        onSpecial: name => {
            if (name === "backspace")
                Locker.erase();
            else if (name === "enter")
                Locker.submit();
            else if (name === "layout")
                Keyboard.next();
            else if (name === "hide")
                root.keysShown = false;
        }
    }
}
