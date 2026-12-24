import QtQuick
import Quickshell
import Quickshell.Io
import qs.core
import qs.components
import qs.services

// Settings 06 Apps: which app opens what (xdg-mime, and the app keys such as
// Super+W for the same kinds), apps that start with the session, the dock's
// pinned apps.
Flickable {
    id: root

    readonly property var c: Theme.paper
    readonly property string script: Quickshell.shellPath("lib/apps.sh")

    // `types`: the files, the first one asked about. `key`: the app of a key
    // bind (hypr/apps.lua), changed along
    readonly property var kinds: [
        { name: "Browser", types: ["text/html", "x-scheme-handler/http", "x-scheme-handler/https"], key: "browser", keys: "Super+W" },
        { name: "Files", types: ["inode/directory"], key: "fileManager", keys: "Super+E" },
        { name: "Text", types: ["text/plain"], key: "textEditor", keys: "Super+X" },
        { name: "Pictures", types: ["image/png", "image/jpeg", "image/webp", "image/gif", "image/bmp", "image/avif", "image/svg+xml"] },
        { name: "Video", types: ["video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo"] },
        { name: "Music", types: ["audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav", "audio/mp4"] },
        { name: "PDF", types: ["application/pdf"] }
    ]
    // { type: { now, apps } } (lib/apps.sh)
    property var known: ({})

    contentHeight: col.implicitHeight + 40
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    acceptedButtons: Qt.NoButton

    Process {
        id: reader
        running: true
        command: [root.script, "list"]
        stdout: StdioCollector {
            onStreamFinished: { try { root.known = JSON.parse(text); } catch (e) {} }
        }
    }
    Process {
        id: setter
        onExited: reader.running = true
    }

    function entryOf(file) { return DesktopEntries.byId(file.replace(/\.desktop$/, "")); }
    // A command line for a key bind: what the entry runs, quoted where needed
    // (an app for the terminal gets one)
    function commandOf(entry) {
        const words = (entry?.command ?? []).map(a => /^[\w@%+=:,./-]+$/.test(a) ? a : "'" + a.replace(/'/g, "'\\''") + "'").join(" ");
        return words && entry.runInTerminal ? (keyed.terminal || "kitty") + " -e " + words : words;
    }
    function setKey(key, entry) {
        const command = commandOf(entry);
        if (!command)
            return;
        HyprConfig.setRoot(["apps", key], command, "APPS." + key + " = " + JSON.stringify(command));
        keyed = Object.assign({}, keyed, { [key]: command });
    }
    // What the key binds start now (hypr/apps.lua with this machine's changes)
    property var keyed: ({})
    readonly property var keyNames: ["browser", "fileManager", "textEditor", "terminal", "codeEditor"]
    Process {
        running: true
        command: ["hyprctl", "repl", "return " + root.keyNames.map(k => "(APPS." + k + " or '')").join(" .. '|' .. ")]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("|"), out = {};
                if (parts.length === root.keyNames.length)
                    root.keyNames.forEach((k, i) => out[k] = parts[i]);
                root.keyed = out;
            }
        }
    }
    // "Super+X", and what it opens when that is another app
    function keyHint(kind, file) {
        const command = kind.key ? keyed[kind.key] ?? "" : "";
        if (!command)
            return kind.keys ?? "";
        const entry = entryOf(file);
        const does = command.split(" ")[0].split("/").pop(), starts = (entry?.command[0] ?? "").split("/").pop();
        // (one app under two names: zen-browser starts zen)
        return !entry || command === commandOf(entry) || does.startsWith(starts) || starts.startsWith(does)
            ? kind.keys : kind.keys + " opens " + does;
    }
    // The app of a key bind only: the one its command starts
    function byCommand(list, command) {
        const first = (command ?? "").split(" ")[0].split("/").pop();
        return list.find(e => (e.command[0] ?? "").split("/").pop() === first)?.id ?? "";
    }
    readonly property var terminals: Apps.all.filter(e => (e.categories ?? []).includes("TerminalEmulator"))
    readonly property var editors: Apps.all.filter(e => (e.categories ?? []).some(k => k === "IDE" || k === "TextEditor"))

    // ── Start with the session (hypr.json "autostart") ──
    readonly property var autostart: HyprConfig.getRoot(["autostart"], []).filter(e => e && typeof e.command === "string")
    function setAutostart(list) { HyprConfig.setRoot(["autostart"], list); }

    Column {
        id: col
        width: root.width

        SetSection { text: "Opens with" }
        Repeater {
            model: root.kinds
            SetRow {
                id: kindRow
                required property var modelData
                readonly property var info: root.known[modelData.types[0]] ?? { now: "", apps: [] }
                label: modelData.name
                hint: root.keyHint(modelData, info.now)
                Select {
                    width: 280
                    placeholder: "None"
                    options: {
                        const out = [];
                        const files = kindRow.info.apps.includes(kindRow.info.now) || !kindRow.info.now ? kindRow.info.apps : [kindRow.info.now].concat(kindRow.info.apps);
                        for (const f of files) {
                            const e = root.entryOf(f);
                            if (e)
                                out.push({ value: f, label: e.name });
                        }
                        return out;
                    }
                    value: kindRow.info.now
                    onPicked: v => {
                        setter.command = [root.script, "set", v].concat(kindRow.modelData.types);
                        setter.running = true;
                        if (kindRow.modelData.key)
                            root.setKey(kindRow.modelData.key, root.entryOf(v));
                    }
                }
            }
        }
        SetRow {
            label: "Terminal"
            hint: "Super+Enter"
            Select {
                width: 280
                options: root.terminals.map(e => ({ value: e.id, label: e.name }))
                value: root.byCommand(root.terminals, root.keyed.terminal)
                onPicked: v => root.setKey("terminal", root.entryOf(v))
            }
        }
        SetRow {
            label: "Code"
            hint: "Super+C"
            Select {
                width: 280
                options: root.editors.map(e => ({ value: e.id, label: e.name }))
                value: root.byCommand(root.editors, root.keyed.codeEditor)
                placeholder: "Not installed"
                onPicked: v => root.setKey("codeEditor", root.entryOf(v))
            }
        }

        SetSection { text: "Starts with the session" }
        Repeater {
            model: root.autostart
            SetRow {
                id: startRow
                required property var modelData
                required property int index
                label: modelData.name || modelData.command.split(" ")[0]
                hint: modelData.command
                Row {
                    spacing: 14
                    Switch {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: startRow.modelData.enabled !== false
                        onToggled: on => root.setAutostart(root.autostart.map((e, i) => i === startRow.index ? Object.assign({}, e, { enabled: on }) : e))
                    }
                    SetButton {
                        text: "Remove"
                        onClicked: root.setAutostart(root.autostart.filter((e, i) => i !== startRow.index))
                    }
                }
            }
        }
        SetRow {
            label: root.autostart.length ? "Another app" : "Nothing yet"
            hint: "From the next login on"
            Select {
                width: 280
                placeholder: "Add an app"
                options: Apps.all.slice().sort((a, b) => a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1).map(e => ({ value: e.id, label: e.name }))
                value: ""
                onPicked: v => {
                    const e = root.entryOf(v), command = root.commandOf(e);
                    if (command && !root.autostart.some(a => a.command === command))
                        root.setAutostart(root.autostart.concat([{ name: e.name, command: command, enabled: true }]));
                }
            }
        }

        SetSection { text: "GIFs" }
        SetRow {
            label: "Klipy key"
            hint: "For searching GIFs (/gif, or Ctrl+Tab from the clipboard). Yours, from partner.klipy.com; it stays on this machine."
            Row {
                spacing: 8
                SetButton {
                    visible: Config.gif.key === ""
                    text: "Get one"
                    icon: "open_in_new"
                    onClicked: Run.app(["xdg-open", "https://partner.klipy.com"])
                }
                SetField {
                    width: 260
                    secret: true
                    placeholder: "Paste it here"
                    text: Config.gif.key
                    onAccepted: t => Config.gif.key = t
                }
            }
        }
        SetRow {
            visible: Config.gif.key !== ""
            label: "Filter"
            hint: "Hides GIFs that are not for everyone."
            Select {
                width: 200
                options: [{ value: "off", label: "Off" }, { value: "low", label: "Low" }, { value: "medium", label: "Medium" }, { value: "high", label: "High" }]
                value: Config.gif.filter
                onPicked: v => Config.gif.filter = v
            }
        }

        SetSection { text: "Dock" }
        SetRow {
            label: "Pinned apps"
            hint: Desktop.dock.pinned.length + " in the dock. Edit mode adds, moves and removes them."
            SetButton {
                text: "Edit"
                icon: "edit"
                onClicked: Ui.edit("dock")
            }
        }
    }
}
