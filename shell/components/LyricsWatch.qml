import QtQuick
import qs.services

// Keeps the playing song's lyrics looked up and followed (Lyrics.current)
// while `active`: a view that shows them is on screen.
//   LyricsWatch { active: root.visible }
QtObject {
    id: root

    property bool active: false
    property bool counted: false

    function sync() {
        if (active === counted)
            return;
        counted = active;
        const by = active ? 1 : -1;
        Lyrics.viewers += by;
        Media.watchers += by;
    }
    onActiveChanged: sync()
    Component.onCompleted: sync()
    Component.onDestruction: {
        if (counted) {
            Lyrics.viewers--;
            Media.watchers--;
        }
    }
}
