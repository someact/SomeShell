pragma Singleton
import QtQuick
import Quickshell
import qs.core

// Edit mode's memory: every change first records the look as it was, so
// Undo can step back; `edited` says the look differs from its preset.
Singleton {
    id: root

    property var history: []
    property bool edited: false
    readonly property bool canUndo: history.length > 0
    signal undone

    function look() {
        return { preset: Desktop.preset, edited: edited, desktop: Desktop.snapshot(), wallpaper: Wallpaper.snapshot(), wallSettings: WallSettings.snapshot(), mode: Config.theme.mode, scheme: Config.theme.scheme };
    }

    // Call before changing anything
    function record() {
        history = history.concat([look()]).slice(-40);
        edited = true;
    }

    function undo() {
        if (!history.length)
            return;
        const l = history[history.length - 1];
        history = history.slice(0, -1);
        Desktop.load(l.desktop, l.preset);
        // matugen only when the colors change
        if (!WallSettings.sameAs(l.wallSettings))
            WallSettings.load(l.wallSettings);
        if (!Wallpaper.sameAs(l.wallpaper) || l.mode !== Config.theme.mode || l.scheme !== Config.theme.scheme)
            Wallpaper.applyLook(l.wallpaper, l.mode, l.scheme);
        edited = l.edited;
        undone();
    }

    // The look was saved as `name`. The steps since the last preset was applied
    // belong to that name now, and every step under it differs from what is
    // saved. Call before Desktop.preset changes.
    function saved(name) {
        let since = true;
        history = history.slice().reverse().map(l => {
            since = since && l.preset === Desktop.preset;
            return since || l.preset === name ? Object.assign({}, l, { preset: name, edited: true }) : l;
        }).reverse();
        edited = false;
    }
    // A preset got a new name, or was deleted ("")
    function renamed(old, name) {
        history = history.map(l => l.preset === old ? Object.assign({}, l, { preset: name }) : l);
    }

    // A fresh start each time edit mode opens; applying a preset makes the
    // look match it again
    function start() {
        history = [];
        edited = false;
    }
    function matched() {
        edited = false;
    }
}
