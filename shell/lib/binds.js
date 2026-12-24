.pragma library

// Hyprland's binds (`hyprctl -j binds`) as the keybind list shows them. Only
// binds with a description ("Group: Action") are listed: extra keys for the
// same action have none (hypr/binds/keybinds.lua).

const ORDER = ["Shell", "App", "Window", "Workspace", "Utilities", "Media", "Screen", "Session"];
const TITLES = { App: "Apps", Workspace: "Workspaces", Window: "Windows" };
const MODS = [[64, "Super"], [4, "Ctrl"], [1, "Shift"], [8, "Alt"]];
const NAMES = {
    slash: "/", period: ".", comma: ",", minus: "-", equal: "=", semicolon: ";", apostrophe: "'",
    bracketleft: "[", bracketright: "]", backslash: "\\", grave: "`", return: "Enter", escape: "Esc",
    print: "PrtSc", page_up: "PgUp", page_down: "PgDn", delete: "Del", space: "Space", tab: "Tab",
    left: "←", right: "→", up: "↑", down: "↓", super_l: "Tap", super_r: "Tap",
    "mouse:272": "Left drag", "mouse:273": "Right drag", "mouse:274": "Middle drag",
    "mouse:275": "Mouse back", "mouse:276": "Mouse forward", mouse_up: "Wheel up", mouse_down: "Wheel down"
};
const ARROWS = ["←", "→", "↑", "↓"];

function keyName(b) {
    // The number row is bound by key code (the same on every layout)
    if (!b.key)
        return b.keycode >= 10 && b.keycode <= 19 ? String((b.keycode - 9) % 10) : "Key " + b.keycode;
    return NAMES[b.key.toLowerCase()] ?? (b.key.length === 1 ? b.key.toUpperCase() : b.key.replace(/^XF86/, "").replace(/_/g, " "));
}

// "Focus left", "Focus right" → "Focus left, right"
function join(labels) {
    const first = labels[0].split(" ")[0];
    const same = labels.every(l => l.startsWith(first + " "));
    return labels.map((l, i) => i === 0 ? l : same ? l.slice(first.length + 1) : l.toLowerCase()).join(", ");
}

// [{ title, rows: [{ label, keys: ["Super", "V"], hay }] }]
function groups(binds) {
    const by = {};
    for (const b of binds) {
        if (!b.description)
            continue;
        const cut = b.description.indexOf(": ");
        const name = cut > 0 ? b.description.slice(0, cut) : "Other";
        const label = cut > 0 ? b.description.slice(cut + 2) : b.description;
        const mods = MODS.filter(m => b.modmask & m[0]).map(m => m[1]);
        const key = keyName(b);
        const list = by[name] = by[name] ?? [];
        // A series is one row: the numbers 1 to 10, the arrows
        const number = !b.key && /^(.*\D)(\d+)$/.exec(label);
        const kind = number ? "number " + number[1] : ARROWS.includes(key) ? "arrows" : "";
        const row = kind ? list.find(r => r.kind === kind && r.mods.join() === mods.join()) : null;
        if (row) {
            row.labels.push(label);
            row.ends.push(key);
        } else if (!list.some(r => r.labels[0] === label && r.ends[0] === key && r.mods.join() === mods.join())) {
            list.push({ kind: kind, mods: mods, labels: [label], ends: [key] });
        }
    }
    const rank = n => ORDER.includes(n) ? ORDER.indexOf(n) : ORDER.length;
    return Object.keys(by).sort((a, b) => rank(a) - rank(b) || a.localeCompare(b)).map(name => ({
        title: TITLES[name] ?? name,
        rows: by[name].map(r => {
            const many = r.ends.length > 1, number = r.kind.startsWith("number") && many;
            const label = !many ? r.labels[0] : number ? r.labels[0] + " – " + /\d+$/.exec(r.labels[r.labels.length - 1])[0] : join(r.labels);
            const keys = r.mods.concat(number ? r.ends[0] + " … " + r.ends[r.ends.length - 1] : r.ends.join(" "));
            return { label: label, keys: keys, hay: (name + " " + r.labels.join(" ") + " " + keys.join(" ") + (r.kind === "arrows" ? " arrows" : "")).toLowerCase() };
        })
    }));
}

// Every word typed is in the action, its group or its keys; "+" counts as a
// space ("super+v"), and a single letter means that key
function filter(list, text) {
    const words = text.toLowerCase().split(/[\s+]+/).filter(w => w);
    if (!words.length)
        return list;
    const hit = r => words.every(w => w.length === 1 ? r.keys.some(k => k.toLowerCase() === w) : r.hay.includes(w));
    return list.map(g => ({ title: g.title, rows: g.rows.filter(hit) })).filter(g => g.rows.length);
}

// The groups over `count` columns, each into the shortest one so far
function columns(list, count, rowHeight, headHeight) {
    const out = [];
    for (let i = 0; i < Math.max(1, Math.min(count, list.length)); i++)
        out.push({ height: 0, groups: [] });
    for (const g of list) {
        const c = out.reduce((a, b) => b.height < a.height ? b : a);
        c.groups.push(g);
        c.height += headHeight + g.rows.length * rowHeight;
    }
    return out.map(c => c.groups);
}
