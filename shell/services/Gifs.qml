pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.core

// GIFs for the GIFs page (/gif; SomeShell.md section 5): trending and search from
// Klipy with the user's own key (shell.json "gif.key"), and the ones saved in
// ~/Pictures/GIFs. lib/gif.sh does the asking and downloads the previews, so
// only local files are played.
Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("lib/gif.sh")
    readonly property bool hasKey: Config.gif.key !== ""

    // What shows: "online", or "saved" with a folder ("" = the first)
    property string place: hasKey ? "online" : "saved"
    property string folder: ""
    property var folders: []
    property string words: ""
    property int page: 1

    // { id, title, link, thumb, file }
    property var items: []
    property bool more: false
    property bool busy: finder.running || wait.running
    // "" | "key" | "offline" | what the server said
    property string error: ""
    // Saved here, by link: online ones show it
    property var kept: ({})

    // Search as you type, once the typing rests
    function look(text) {
        const w = text.trim();
        if (w === words && (items.length || busy))
            return;
        words = w;
        page = 1;
        if (place === "online")
            wait.restart();
        else
            read();
    }
    function show(where, name) {
        place = where;
        folder = name ?? "";
        page = 1;
        items = [];
        read();
    }
    function open() {
        if (place === "online" && !hasKey)
            place = "saved";
        foldersProc.running = true;
        read();
    }
    function turn(by) {
        if (place !== "online" || busy || (by > 0 && !more) || page + by < 1)
            return false;
        page += by;
        read();
        return true;
    }

    Timer {
        id: wait
        interval: 350
        onTriggered: root.read()
    }
    function read() {
        wait.stop();
        error = "";
        // A newer question: the running one is stopped and asked again
        finder.again = finder.running;
        if (finder.running)
            finder.running = false;
        else
            finder.ask();
    }
    Process {
        id: finder
        property bool again: false
        function ask() {
            again = false;
            command = root.place === "online"
                ? [root.script, "find", root.words, String(root.page), Config.gif.filter]
                : [root.script, "saved", root.folder];
            running = true;
        }
        environment: ({ SOMESHELL_GIF_KEY: Config.gif.key })
        stdout: StdioCollector { id: found }
        onExited: {
            if (again)
                return ask();
            let r = null;
            try { r = JSON.parse(found.text); } catch (e) {}
            root.error = !r ? "No answer" : r.error ?? "";
            const list = r?.items ?? [];
            if (root.place === "saved") {
                const q = root.words.toLowerCase();
                const by = Object.assign({}, root.kept);
                for (const i of list)
                    if (i.link)
                        by[i.link] = i.file;
                root.kept = by;
                root.items = list.filter(i => !q || i.title.toLowerCase().includes(q)).slice(0, 60);
            } else {
                root.items = list;
            }
            root.more = r?.more ?? false;
        }
    }
    Process {
        id: foldersProc
        command: [root.script, "folders"]
        stdout: StdioCollector {
            onStreamFinished: root.folders = text.split("\n").filter(f => f !== "")
        }
    }
    function newFolder(name) {
        const n = name.trim().replace(/\//g, "_").replace(/^\.+/, "");
        if (!n)
            return;
        maker.name = n;
        maker.exec([script, "new", n]);
    }
    Process {
        id: maker
        property string name
        onExited: {
            foldersProc.running = true;
            root.words = "";
            root.show("saved", name);
        }
    }

    // ── What you do with one ──
    function copyLink(item) {
        if (!item.link)
            return copyFile(item);
        Quickshell.execDetached(["wl-copy", "--", item.link]);
        Ui.showAlert("Link copied", item.title || "GIF", "GIF", "gif_box", { image: item.thumb });
    }
    function copyFile(item) {
        copier.item = item;
        copier.exec([script, "copy", item.file || item.link, item.id]);
    }
    Process {
        id: copier
        property var item: null
        onExited: code => code === 0
            ? Ui.showAlert("GIF copied", item.title || "GIF", "GIF", "gif_box", { image: item.thumb })
            : Ui.showAlert("Not copied", "The GIF could not be downloaded", "GIF", "error")
    }
    function isKept(item) { return item.file !== "" || kept[item.link] !== undefined; }
    // Saves it into the folder chosen, or takes it out again (into the trash)
    function keep(item) {
        if (keeper.running)
            return;
        keeper.item = item;
        keeper.file = item.file || kept[item.link] || "";
        keeper.exec(keeper.file ? [script, "remove", keeper.file] : [script, "save", folder, item.id, item.title, item.link]);
    }
    Process {
        id: keeper
        property var item: null
        property string file: ""
        stdout: StdioCollector { id: savedAt }
        onExited: code => {
            if (code !== 0)
                return Ui.showAlert(file ? "Not removed" : "Not saved", item.title || "GIF", "GIF", "error");
            const by = Object.assign({}, root.kept);
            if (file)
                delete by[item.link];
            else
                by[item.link] = savedAt.text.trim();
            root.kept = by;
            if (root.place === "saved")
                root.read();
        }
    }
}
