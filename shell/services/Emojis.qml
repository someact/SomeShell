pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.core

// The emoji list (lib/emoji.tsv, built by scripts/emoji-data.sh), read the
// first time the emoji page opens. The ones used last are kept in
// ~/.local/state/someshell/emoji.json.
Singleton {
    id: root

    // The page's categories, in its order; the ids are the file's groups
    readonly property var groups: [
        { id: "recent", label: "Recent", icon: "history" },
        { id: "smileys", label: "Smileys", icon: "mood" },
        { id: "hearts", label: "Hearts and feelings", icon: "favorite" },
        { id: "hands", label: "Hands and body", icon: "back_hand" },
        { id: "people", label: "People", icon: "person" },
        { id: "animals", label: "Animals and plants", icon: "pets" },
        { id: "food", label: "Food and drink", icon: "restaurant" },
        { id: "travel", label: "Places and travel", icon: "directions_car" },
        { id: "sky", label: "Sky and time", icon: "partly_cloudy_day" },
        { id: "activities", label: "Activities", icon: "sports_soccer" },
        { id: "clothes", label: "Clothes", icon: "apparel" },
        { id: "objects", label: "Objects", icon: "lightbulb" },
        { id: "symbols", label: "Symbols", icon: "emoji_symbols" },
        { id: "flags", label: "Flags", icon: "flag" }
    ]

    // { emoji, group, name, hay, names, keys }: the last three to search in
    property var list: []
    property var byGroup: ({})
    readonly property var recent: used.recent
    signal recentLoaded

    property bool wanted: false
    function load() {
        wanted = true;
    }

    function inGroup(id) {
        if (id === "recent")
            return recent.map(e => list.find(x => x.emoji === e)).filter(Boolean);
        return byGroup[id] ?? [];
    }

    // Whole words before beginnings, the name before the keywords. A match
    // inside a word ("cat" in "communication") counts only when nothing else does
    function search(query, limit) {
        const q = query.trim().toLowerCase();
        const words = q.split(/\s+/);
        const scored = [];
        let best = 0;
        for (const e of list) {
            let s = 9;
            for (const w of words)
                s = Math.min(s, e.names.includes(w) ? 5 : e.names.some(n => n.startsWith(w)) ? 4
                    : e.keys.includes(w) ? 3 : e.keys.some(k => k.startsWith(w)) ? 2 : e.hay.includes(w) ? 1 : 0);
            if (!s)
                continue;
            best = Math.max(best, s);
            scored.push({ e: e, at: scored.length, s: s + (e.hay.startsWith(q + "\t") ? 2 : 0) + (recent.includes(e.emoji) ? 0.5 : 0) });
        }
        scored.sort((a, b) => b.s - a.s || a.at - b.at);
        return scored.filter(x => best === 1 || x.s >= 2).slice(0, limit).map(x => x.e);
    }

    function copy(emoji) {
        Quickshell.execDetached(["wl-copy", "--", emoji]);
        used.recent = [emoji].concat(recent.filter(e => e !== emoji)).slice(0, 30);
    }

    FileView {
        path: root.wanted ? Quickshell.shellPath("lib/emoji.tsv") : ""
        onLoaded: {
            const out = [], by = {};
            for (const line of text().split("\n")) {
                const f = line.split("\t");
                if (f.length < 3)
                    continue;
                const name = f[2].toLowerCase(), keys = (f[3] ?? "").toLowerCase();
                const e = { emoji: f[0], group: f[1], name: f[2], hay: name + "\t" + keys, names: name.split(/[\s:,()“”-]+/), keys: keys.split(/\s+/) };
                out.push(e);
                (by[e.group] = by[e.group] ?? []).push(e);
            }
            root.byGroup = by;
            root.list = out;
        }
    }
    FileView {
        path: root.wanted ? Paths.state + "/emoji.json" : ""
        printErrors: false
        onLoaded: root.recentLoaded()
        onAdapterUpdated: writeAdapter()
        JsonAdapter {
            id: used
            property var recent: []
        }
    }
}
