import QtQuick
import Quickshell
import qs.core
import qs.components
import qs.services
import "../../lib/calc.js" as Calc

// 01 Search. Type to find apps, do math, or search the web; "/" lists the
// commands. The page is as tall as its results, so the island grows and
// shrinks while you type.
//   /gif  GIFs (services/Gifs.qml)
//   /emoji  emoji (Super+.)    /wall  wallpapers    /preset  presets    /edit  edit mode
//   /keys  the keybind list (Super+/)
//   /quickshare  the Quick Share page
//   /settings  the settings window
// The clipboard history has its own page (Super+V), not a command here.
Item {
    id: root

    readonly property int pageWidth: 588
    readonly property string query: input.text
    readonly property string mode: modeOf(query)
    function modeOf(text) {
        return text.startsWith("/emoji") ? "emoji"
            : text.startsWith("/gif") ? "gif"
            : text.startsWith("/wall") ? "wall"
            : text.startsWith("/preset") ? "preset"
            : text.startsWith("/") ? "commands"
            : "apps";
    }
    readonly property int columns: mode === "emoji" ? 9 : mode === "wall" || mode === "gif" ? 3 : 1

    property int sel: 0
    property var results: []

    implicitWidth: pageWidth
    implicitHeight: col.implicitHeight

    readonly property var commands: [
        { cmd: "/emoji", title: "Emoji", icon: "mood", keys: "Super+." },
        { cmd: "/gif", title: "GIFs", icon: "gif_box", keys: "" },
        { cmd: "/wall", title: "Wallpaper", icon: "wallpaper", keys: "" },
        { cmd: "/preset", title: "Presets", icon: "dashboard_customize", keys: "" },
        { cmd: "/edit", title: "Edit desktop", icon: "edit", keys: "Ctrl+Super+E" },
        { cmd: "/keys", title: "Keybinds", icon: "keyboard", keys: "Super+/" },
        { cmd: "/quickshare", title: "Quick Share", icon: "share", keys: "" },
        { cmd: "/settings", title: "Settings", icon: "settings", keys: "Super+I" }
    ]

    // Reads the input directly: inside its change handler the bindings above
    // still hold the previous text
    function update() {
        sel = 0;
        const query = input.text;
        const mode = modeOf(query);
        // The text after the command word
        const rest = mode === "apps" || mode === "commands" ? query : query.replace(/^\/\S+\s*/, "");
        if (mode === "emoji") {
            results = Emojis.search(rest, 45).map(e => ({ kind: "emoji", title: e.name, emoji: e.emoji, data: e }));
        } else if (mode === "gif") {
            Gifs.look(rest);
            results = Gifs.items.map(g => ({ kind: "gif", title: g.title, data: g }));
        } else if (mode === "wall") {
            results = Wallpapers.search(rest, 12).map(f => ({ kind: "wall", title: f.name, thumb: f.thumb, data: f }));
        } else if (mode === "preset") {
            const q = rest.trim().toLowerCase();
            results = Presets.list.filter(p => !q || p.name.toLowerCase().includes(q)).slice(0, 8)
                .map(p => ({ kind: "preset", title: p.name, image: p.thumb, icon: "dashboard_customize", tag: p.name === Presets.current ? "In use" : "Apply", data: p }));
        } else if (mode === "commands") {
            const word = query.split(" ")[0];
            results = commands.filter(c => c.cmd.startsWith(word)).map(c => ({ kind: "command", title: c.title, icon: c.icon, tag: c.cmd, data: c }));
        } else {
            const out = [];
            const value = Calc.evaluate(query);
            if (value !== null)
                out.push({ kind: "math", title: "= " + Calc.format(value), icon: "calculate", tag: "Copy", data: value });
            for (const e of Apps.search(query, value !== null ? 4 : 5))
                out.push({ kind: "app", title: e.name, iconSource: Quickshell.iconPath(e.icon, true), icon: "apps", tag: "App", data: e });
            if (query.trim() && out.length < 2)
                out.push({ kind: "web", title: "Search the web for “" + query.trim() + "”", icon: "travel_explore", tag: "Web", data: query.trim() });
            results = out;
        }
    }

    function activate(i) {
        const r = results[i];
        if (!r)
            return;
        switch (r.kind) {
        case "app":
            Apps.launch(r.data);
            Ui.close();
            break;
        case "math":
            Quickshell.execDetached(["wl-copy", "--", Calc.plain(r.data)]);
            Ui.close();
            break;
        case "web":
            Run.app(["xdg-open", "https://www.google.com/search?q=" + encodeURIComponent(r.data)]);
            Ui.close();
            break;
        case "command":
            if (r.data.cmd === "/edit") {
                Ui.edit();
            } else if (r.data.cmd === "/keys") {
                Ui.openPage("keys");
            } else if (r.data.cmd === "/quickshare") {
                Share.openPage();
            } else if (r.data.cmd === "/settings") {
                Ui.close();
                Ui.openSettings("");
            } else {
                input.text = r.data.cmd + " ";
            }
            break;
        case "emoji":
            Emojis.copy(r.data.emoji);
            Ui.close();
            break;
        case "gif":
            Gifs.copyLink(r.data);
            Ui.close();
            break;
        case "wall":
            Wallpaper.set(r.data.path);
            break;
        case "preset":
            Presets.apply(r.data.slug);
            Ui.close();
            break;
        }
    }

    function move(step) {
        // Past the last row of GIFs is the next page, past the first the one before
        if (mode === "gif" && Math.abs(step) > 1 && (sel + step >= results.length ? Gifs.turn(1) : sel + step < 0 && Gifs.turn(-1)))
            return;
        if (results.length)
            sel = Math.max(0, Math.min(results.length - 1, sel + step));
    }

    onModeChanged: {
        if (mode === "emoji") Emojis.load();
        if (mode === "gif") Gifs.open();
        if (mode === "wall") Wallpapers.refresh();
        if (mode === "preset") Presets.refresh();
    }
    Connections {
        target: Emojis
        function onListChanged() { if (root.mode === "emoji") root.update(); }
    }
    Connections {
        target: Gifs
        function onItemsChanged() { if (root.mode === "gif") root.update(); }
    }
    Connections {
        target: Wallpapers
        function onFilesChanged() { if (root.mode === "wall") root.update(); }
    }
    Connections {
        target: Presets
        function onListChanged() { if (root.mode === "preset") root.update(); }
    }
    Connections {
        target: Apps
        function onAllChanged() { if (root.mode === "apps") root.update(); }
    }

    Component.onCompleted: {
        input.text = Ui.query;
        Ui.query = "";
        update();
        input.forceActiveFocus();
    }

    Column {
        id: col
        width: root.pageWidth
        spacing: 12

        // Query
        Row {
            width: parent.width
            spacing: 14
            Icon {
                id: glass
                anchors.verticalCenter: parent.verticalCenter
                name: root.mode === "apps" ? "search" : root.commands.find(c => root.query.startsWith(c.cmd))?.icon ?? "terminal"
                size: 26
                color: Theme.ink.mute
            }
            TextInput {
                id: input
                width: parent.width - glass.width - 14
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.ink.fg
                selectionColor: Theme.ink.accent
                selectedTextColor: Theme.ink.onAccent
                font.family: Theme.font.family
                font.styleName: Theme.font.regular
                font.pixelSize: 26
                clip: true
                focus: true
                // A finger that focuses it brings up the on-screen keys
                onActiveFocusChanged: if (activeFocus && Touch.touchMode && !Touch.hasKeyboard) Ui.oskForField()
                onTextChanged: {
                    // Typing turns a hover-opened island into one that stays
                    if (text !== "")
                        Ui.openedByHover = false;
                    root.update();
                }
                Keys.onPressed: event => {
                    const grid = root.columns > 1;
                    const gif = root.mode === "gif" ? root.results[root.sel]?.data : null;
                    if (gif && event.key === Qt.Key_S && (event.modifiers & Qt.ControlModifier)) {
                        Gifs.keep(gif);
                        event.accepted = true;
                        return;
                    }
                    if (gif && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ShiftModifier)) {
                        Gifs.copyFile(gif);
                        Ui.close();
                        event.accepted = true;
                        return;
                    }
                    if (event.key === Qt.Key_Down) root.move(root.columns);
                    else if (event.key === Qt.Key_Up) root.move(-root.columns);
                    else if (grid && event.key === Qt.Key_Right) root.move(1);
                    else if (grid && event.key === Qt.Key_Left) root.move(-1);
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.activate(root.sel);
                    else return;
                    event.accepted = true;
                }

                Txt {
                    visible: input.text === ""
                    text: "Apps, math, or / for commands"
                    size: 26
                    face: Theme.font.light
                    color: Theme.ink.mute
                    opacity: 0.6
                }
                Txt {
                    visible: root.mode === "gif" && /^\/gif\s*$/.test(input.text)
                    x: input.contentWidth + 12
                    text: Gifs.place === "online" ? "Search KLIPY" : "Search the saved ones"
                    size: 26
                    face: Theme.font.light
                    color: Theme.ink.mute
                    opacity: 0.6
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.ink.line
        }

        // Rows: apps, math, web, commands
        Column {
            visible: root.columns === 1
            width: parent.width
            spacing: 2

            Repeater {
                model: root.columns === 1 ? root.results : []

                Tap {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool isTop: index === 0 && modelData.kind === "app" && root.query.trim() !== ""
                    width: parent.width
                    height: isTop ? 64 : 50
                    radius: 14
                    highlighted: index === root.sel
                    onClicked: root.activate(index)
                    onHoveredChanged: if (hovered) root.sel = index

                    Rectangle {
                        id: badge
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: row.isTop ? 44 : 36
                        height: width
                        radius: row.isTop ? 13 : 11
                        color: row.isTop ? Theme.ink.accent : "transparent"
                        border.width: row.isTop ? 0 : 1
                        border.color: Theme.ink.line
                        clip: true

                        Image {
                            anchors.fill: parent
                            visible: !!row.modelData.image
                            source: Paths.url(row.modelData.image)
                            sourceSize: Qt.size(72, 72)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                        Image {
                            anchors.centerIn: parent
                            visible: !!row.modelData.iconSource && status === Image.Ready
                            width: parent.width - 12
                            height: width
                            source: row.modelData.iconSource ?? ""
                            sourceSize: Qt.size(width * 2, height * 2)
                            asynchronous: true
                        }
                        Icon {
                            anchors.centerIn: parent
                            visible: !row.modelData.image && !row.modelData.iconSource
                            name: row.modelData.icon ?? "apps"
                            color: row.isTop ? Theme.ink.onAccent : Theme.ink.fg
                        }
                    }

                    Txt {
                        anchors.left: badge.right
                        anchors.leftMargin: 14
                        anchors.right: tag.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.modelData.title.replace(/\s+/g, " ")
                        size: row.isTop ? 22 : Theme.font.body
                        face: row.isTop ? Theme.font.bold : Theme.font.regular
                        color: row.pressed ? row.fg : Theme.ink.fg
                    }
                    Txt {
                        id: tag
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.index === root.sel ? "Enter" : (row.modelData.tag ?? "")
                        caps: true
                        color: row.pressed ? row.fg : Theme.ink.mute
                    }
                }
            }
        }

        // GIFs: where from, and the folder that saves go to
        Flow {
            visible: root.mode === "gif"
            width: parent.width
            spacing: 6
            Chip {
                visible: Gifs.hasKey
                icon: "trending_up"
                label: Gifs.words ? "Klipy" : "Trending"
                active: Gifs.place === "online"
                onClicked: Gifs.show("online", Gifs.folder)
            }
            Chip {
                icon: "bookmark"
                label: "Saved"
                active: Gifs.place === "saved" && Gifs.folder === ""
                onClicked: Gifs.show("saved", "")
            }
            Repeater {
                model: Gifs.folders
                Chip {
                    required property string modelData
                    icon: "folder"
                    label: modelData
                    active: Gifs.place === "saved" && Gifs.folder === modelData
                    onClicked: Gifs.show("saved", modelData)
                }
            }
            Chip {
                visible: Gifs.words !== "" && Gifs.place === "saved" && !Gifs.folders.includes(Gifs.words)
                icon: "create_new_folder"
                label: "New folder " + Gifs.words
                onClicked: {
                    Gifs.newFolder(Gifs.words);
                    input.text = "/gif ";
                }
            }
        }

        // Grids: emoji, wallpapers and GIFs
        Grid {
            visible: root.columns > 1
            columns: root.columns
            spacing: root.mode === "emoji" ? 4 : 10

            Repeater {
                model: root.columns > 1 ? root.results : []

                Tap {
                    id: cell
                    required property var modelData
                    required property int index
                    readonly property bool wall: modelData.kind === "wall" || gif
                    readonly property bool gif: modelData.kind === "gif"
                    width: wall ? (root.pageWidth - 20) / 3 : (root.pageWidth - 32) / 9
                    height: wall ? width * 9 / 16 : width
                    radius: wall ? 12 : 10
                    highlighted: index === root.sel
                    onClicked: root.activate(index)
                    onRightClicked: if (gif) Gifs.keep(modelData.data)
                    onHoveredChanged: if (hovered) root.sel = index

                    Text {
                        anchors.centerIn: parent
                        visible: !cell.wall
                        text: cell.modelData.emoji ?? ""
                        // fontconfig's emoji alias: the colour emoji font,
                        // also for text-default ones like ☺ (else a text font
                        // draws them black on the dark island)
                        font.family: "emoji"
                        font.pixelSize: 30
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 3
                        visible: cell.wall
                        radius: 9
                        color: Theme.ink.raised
                        clip: true
                        Image {
                            anchors.fill: parent
                            visible: !cell.gif
                            source: cell.wall && !cell.gif && Wallpapers.ready[cell.modelData.thumb] ? "file://" + cell.modelData.thumb : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                        }
                        AnimatedImage {
                            visible: cell.gif
                            anchors.fill: parent
                            source: cell.gif ? Paths.url(cell.modelData.data.thumb) : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                        Rectangle {
                            visible: cell.gif ? Gifs.isKept(cell.modelData.data) : cell.wall && Wallpaper.shown(cell.modelData.data.path)
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 6
                            width: 22
                            height: 22
                            radius: 11
                            color: Theme.ink.accent
                            Icon {
                                anchors.centerIn: parent
                                name: cell.gif ? "bookmark" : "check"
                                filled: cell.gif
                                size: 16
                                color: Theme.ink.onAccent
                            }
                        }
                    }
                }
            }
        }

        Txt {
            visible: root.results.length === 0
            width: parent.width
            topPadding: 8
            bottomPadding: 8
            text: root.mode === "gif" ? (Gifs.busy ? "Looking"
                    : Gifs.error === "key" ? "Searching needs your Klipy key: Settings, Apps"
                    : Gifs.error === "offline" ? "Klipy does not answer"
                    : Gifs.error !== "" ? Gifs.error
                    : Gifs.place === "online" ? "Nothing found"
                    : Gifs.hasKey ? "Nothing saved here yet: Ctrl+S on a GIF" : "Nothing saved yet. Searching needs your Klipy key: Settings, Apps")
                : root.mode === "wall" ? "No images in " + Wallpapers.folder
                : root.mode === "preset" ? "No presets yet: save one in edit mode"
                : root.mode === "emoji" ? "No emoji found"
                : "Type to search"
            caps: true
            color: Theme.ink.mute
        }

        // Hints
        Row {
            spacing: 20
            Repeater {
                model: root.mode === "gif" ? ["Enter copies the link", "Shift+Enter the file", "Ctrl+S saves", "↓ more"]
                    : root.columns > 1 ? ["Arrows choose", "Enter picks", "Tab next page", "Esc close"] : ["↑ ↓ choose", "Enter opens", "Tab next page", "Esc close"]
                Txt {
                    required property string modelData
                    text: modelData
                    caps: true
                    color: Theme.ink.mute
                }
            }
        }
    }
}
