pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland


// What the island is doing. One island, shown on one monitor at a time.
Singleton {
    id: root

    readonly property var pages: [
        { id: "search", label: "Search", icon: "search" },
        { id: "control", label: "Control", icon: "tune" },
        { id: "media", label: "Media", icon: "music_note" },
        { id: "notify", label: "Notify", icon: "notifications" },
        { id: "calendar", label: "Calendar", icon: "calendar_month" },
        { id: "system", label: "System", icon: "monitoring" },
        { id: "power", label: "Power", icon: "power_settings_new" }
    ]
    // Pages with no tab: only their shortcut opens them, and Tab or a tab
    // click leaves them for the tab row
    readonly property var extraPages: [
        { id: "clipboard", label: "Clipboard", icon: "content_paste", keys: "Super+V" },
        { id: "emoji", label: "Emoji", icon: "mood", keys: "Super+." },
        { id: "gifs", label: "GIFs", icon: "gif_box", keys: "/gif" },
        { id: "keys", label: "Keybinds", icon: "keyboard", keys: "Super+/" },
        { id: "drop", label: "Dropped", icon: "move_to_inbox", keys: "Drag & drop" },
        { id: "share", label: "Quick Share", icon: "share", keys: "Wi-Fi · Bluetooth" },
        { id: "auth", label: "Password", icon: "lock", keys: "An app asks" }
    ]

    // The tabless pages for things to paste, side by side: Ctrl+Tab and the
    // chips beside the title (Open.qml) go between them
    readonly property var picks: ["clipboard", "emoji", "gifs"]
    readonly property bool picking: picks.includes(extra)
    function pick(id) {
        if (id === extra)
            return;
        direction = picks.indexOf(id) > picks.indexOf(extra) ? 1 : -1;
        query = "";
        openedByHover = false;
        extra = id;
    }
    function nextPick(by) {
        const to = picks[(picks.indexOf(extra) + by + picks.length) % picks.length];
        pick(to);
        direction = by;
    }

    property bool open: false
    property int page: 0
    // The tabless page shown instead of `page` ("" for none)
    property string extra: ""
    readonly property string pageId: extra || pages[page].id
    readonly property var pageInfo: extraPages.find(p => p.id === extra) ?? pages[page]
    // A tile's own page on the control page ("net", "bt", "sound", "night",
    // "warp", "display", "awake")
    property string detail: ""
    // Quick edit of the control page's tiles
    property bool controlEdit: false
    // The thing marked with the keyboard in the open island (Open.qml moves
    // it with the arrows; components show a KeyRing while it is them)
    property Item kbItem: null
    onDetailChanged: kbItem = null
    onControlEditChanged: kbItem = null
    onExtraChanged: kbItem = null
    // Which way the last switch went (1: right, -1: left), for the page
    // motion. Tab wraps around but still counts as its own direction.
    property int direction: 1
    property int previousPage: 0
    property int step: 0
    onPageChanged: {
        kbItem = null;
        detail = "";
        controlEdit = false;
        direction = step !== 0 ? step : page >= previousPage ? 1 : -1;
        step = 0;
        previousPage = page;
    }
    // Opened by a click after a hover: it closes when the mouse leaves.
    // Opened by Super, a shortcut or IPC: it stays until Esc or a click outside.
    property bool openedByHover: false
    // Hidden by Super+J until shown again
    property bool hidden: false
    // Text for the search box when it opens ("/wall "), or for the emoji and GIFs pages
    property string query: ""

    // The monitor the island is on. It follows the mouse only while closed,
    // so it never jumps away while you use it.
    readonly property string followed: Hyprland.focusedMonitor?.name ?? ""
    property string monitor: ""
    readonly property string wantedMonitor: Config.island.follow || !Config.island.monitor
        ? followed : Config.island.monitor
    onWantedMonitorChanged: if (!open) monitor = wantedMonitor
    onOpenChanged: if (!open && monitor !== wantedMonitor) monitor = wantedMonitor
    Component.onCompleted: monitor = wantedMonitor

    // Quiet: a game is playing, or a window is fullscreen on the island's monitor.
    // Hyprland's hasFullscreen is also true for a maximized window (Super+D),
    // which leaves the island room, so read each window's mode: bit 2 is
    // real fullscreen (1 maximized, 3 both).
    readonly property var monitorObject: Hyprland.monitors.values.find(m => m.name === monitor) ?? null
    readonly property bool fullscreen: fullscreenOn(monitorObject?.activeWorkspace)
    function fullscreenOn(ws) {
        if (!ws?.hasFullscreen)
            return false;
        const wins = ws.toplevels?.values ?? [];
        for (let i = 0; i < wins.length; i++)
            if ((wins[i].lastIpcObject?.fullscreen ?? 0) & 2)
                return true;
        return false;
    }
    // A window's mode is only in its IPC object, which Quickshell does not
    // reread on a fullscreen change
    readonly property Connections fullscreenEvents: Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "fullscreen")
                Hyprland.refreshToplevels();
        }
    }
    readonly property bool quiet: !open && (GameMode.active || fullscreen)

    // Edit mode (edit/EditWindow.qml): the desktop as a card with the
    // editing panel below. `editTab`: wallpaper, island, dock, widgets,
    // workspaces, presets.
    property bool editing: false
    property string editTab: "wallpaper"
    // Where the panel is: the island's monitor when it opened, wherever the
    // mouse goes meanwhile
    property string editMonitor: ""
    // Wallpaper tab with each monitor its own: the monitor the thumbnails set
    // (a click on a monitor's card picks it; "" = the panel's monitor)
    property string wallTarget: ""
    readonly property string wallMonitor: (Quickshell.screens.some(s => s.name === wallTarget) ? wallTarget : "")
        || (Quickshell.screens.some(s => s.name === editMonitor) ? editMonitor : "")
        || monitor || (Quickshell.screens[0]?.name ?? "")
    // Closing: the card zooms back to the full desktop, then edit mode ends
    property bool editClosing: false
    // Widgets tab: the chosen widget's id ("" for none: the drawer shows),
    // and a widget being dragged from the drawer: { kind, x, y } in the
    // edit window's coordinates, null when none
    property string editWidget: ""
    property var drawerDrag: null
    signal drawerDropped(string kind, real x, real y)
    function edit(tab, widget) {
        editMonitor = monitor; // before the island closes and follows the mouse again
        close();
        alert = null;
        if (tab)
            editTab = tab;
        editWidget = widget ?? "";
        drawerDrag = null;
        editClosing = false;
        editing = true;
    }
    function endEdit() {
        if (!editing || editClosing)
            return;
        editClosing = true;
        editTimer.restart();
    }
    Timer {
        id: editTimer
        interval: Motion.slow
        onTriggered: {
            root.editing = false;
            root.editClosing = false;
        }
    }

    // The overview (overview/Overview.qml, Super+Tab): all ten workspaces on
    // the monitor the mouse was on when it opened
    // The settings window (settings/SettingsWindow.qml), loaded while open
    property bool settings: false
    property string settingsPage: "general"
    function openSettings(page) {
        if (page)
            settingsPage = page;
        settings = true;
    }

    property bool overview: false
    property string overviewMonitor: ""
    function openOverview(monitorName) {
        if (editing)
            return;
        close();
        overviewMonitor = monitorName || followed || monitor;
        overview = true;
    }
    function closeOverview() {
        overview = false;
    }
    function toggleOverview() {
        overview ? closeOverview() : openOverview();
    }

    // A short alert shown over everything else, then gone
    property var alert: null
    // extra: { image: a picture shown instead of the icon, open: a file a click opens }
    // extra: { image, open (a file or address a click opens), wide (a long
    // text, e.g. a translation: shown wider and longer) }
    property int alertTime: 4500
    function showAlert(title, body, app, icon, extra) {
        const wide = extra?.wide ?? false;
        // A wide alert stays long enough to read: 4.5 s plus 40 ms a letter, up to 12 s
        alertTime = wide ? Math.min(12000, 4500 + 40 * String(title ?? "").length) : 4500;
        alert = { title: title ?? "", body: body ?? "", app: app ?? "", icon: icon || "notifications", image: extra?.image ?? "", open: extra?.open ?? "", wide: wide };
        alertTimer.restart();
    }
    Timer {
        id: alertTimer
        interval: root.alertTime
        onTriggered: root.alert = null
    }

    // A level a key just changed: "volume", "mic" or "brightness". Shown for
    // a moment after the last press; touching its bars keeps it up.
    property string level: ""
    function showLevel(kind) {
        level = kind;
        levelTimer.restart();
    }
    function keepLevel() {
        if (level !== "")
            levelTimer.restart();
    }
    Timer {
        id: levelTimer
        interval: 1600
        onTriggered: root.level = ""
    }

    function pageIndex(id) {
        const i = pages.findIndex(p => p.id === id);
        return i < 0 ? 0 : i;
    }

    function openPage(id, byHover, query) {
        root.query = query ?? "";
        if (extraPages.some(p => p.id === id)) {
            direction = 1;
            extra = id;
        } else {
            extra = "";
            page = pageIndex(id);
        }
        openedByHover = byHover === true;
        hidden = false;
        open = true;
    }
    // Touch (top/TouchEdges.qml): a finger pulling the island down from the
    // top edge. `pull` is how far (px; -1 when no finger pulls): the open
    // island is cut to it and springs after it. `pullFull` is the open
    // island's whole height (Island writes it), to decide on release.
    property real pull: -1
    property real pullFull: 0
    // Pulled from the top edge of `monitorName`: opens Control there
    function pullStart(monitorName) {
        if (editing || overview)
            return;
        if (monitorName)
            monitor = monitorName;
        pull = 0;
        openPage("control", false);
    }
    function pullEnd() {
        const keep = pull >= Math.max(40, pullFull / 3);
        pull = -1;
        if (!keep)
            close();
    }
    // A swipe up from the bottom edge, or the mouse on it: the dock of that
    // monitor shows (Dock.qml); by touch it stays a few seconds
    signal dockReveal(string monitorName, bool byTouch)

    // The on-screen keyboard (osk/Osk.qml). `oskAuto`: opened by a finger on
    // a shell field, so it goes away with the island
    property bool osk: false
    property bool oskAuto: false
    property var oskWindow: null
    function toggleOsk() {
        osk = !osk;
        oskAuto = false;
    }
    function oskForField() {
        if (!osk) {
            osk = true;
            oskAuto = true;
        }
    }

    function close() {
        if (oskAuto) {
            osk = false;
            oskAuto = false;
        }
        kbItem = null;
        open = false;
        extra = "";
        detail = "";
        controlEdit = false;
        openedByHover = false;
    }
    // Super tap: open on search, or close
    function toggle(id) {
        if (open && (id === undefined || pageId === id))
            close();
        else
            openPage(id ?? "search");
    }
    function nextPage(by) {
        step = by > 0 ? 1 : -1;
        // From a tabless page, Tab goes back to the tab you were on
        if (extra !== "") {
            direction = step;
            step = 0;
            extra = "";
            return;
        }
        page = (page + by + pages.length) % pages.length;
    }
    function goTo(index) {
        if (extra !== "" && index === page)
            direction = -1;
        extra = "";
        page = index;
    }
}
