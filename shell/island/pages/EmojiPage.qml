import QtQuick
import qs.core
import qs.components
import qs.services

// Emoji (Super+. or /emoji). A page with no tab, beside the clipboard and the
// GIFs (Ctrl+Tab or the header's chips go between them). One long list by
// category, the recent ones first; the bar on top jumps to a category and
// marks the one you are in, PageUp and PageDown too. Typing searches all.
// Arrows choose, Enter copies and closes.
Item {
    id: root

    readonly property int pageWidth: 588
    readonly property int columns: 10
    readonly property real cell: pageWidth / columns
    readonly property int headHeight: 32
    readonly property int maxHeight: 360

    // One entry a line: { group, head } or { group, first, items }
    property var rows: []
    // The place of each emoji shown: { e, row, col }
    property var cells: []
    property int sel: 0
    // The column Up and Down keep to over shorter lines
    property int column: 0
    // Moved by keys: what scrolls under a still pointer is not chosen
    property bool byKeys: false
    readonly property var chosen: cells[sel]?.e ?? null
    readonly property bool searching: input.text.trim() !== ""
    property string group: ""

    implicitWidth: pageWidth
    implicitHeight: col.implicitHeight

    function update() {
        const q = input.text.trim();
        const parts = [];
        if (q) {
            const found = Emojis.search(q, 200);
            if (found.length)
                parts.push({ id: "", label: found.length + " found", items: found });
        } else {
            for (const g of Emojis.groups) {
                const items = Emojis.inGroup(g.id);
                if (items.length)
                    parts.push({ id: g.id, label: g.label, items: items });
            }
        }
        const r = [], c = [];
        for (const p of parts) {
            r.push({ group: p.id, head: p.label });
            for (let i = 0; i < p.items.length; i += columns) {
                const line = p.items.slice(i, i + columns);
                r.push({ group: p.id, first: c.length, items: line });
                for (let k = 0; k < line.length; k++)
                    c.push({ e: line[k], row: r.length - 1, col: k });
            }
        }
        sel = 0;
        column = 0;
        cells = c;
        rows = r;
        list.positionViewAtBeginning();
        follow();
    }
    // The category at the top of what shows
    function follow() {
        const at = list.indexAt(4, list.contentY + headHeight);
        group = searching ? "" : rows[Math.max(0, at)]?.group ?? "";
    }

    function choose(i) {
        byKeys = true;
        sel = i;
        const row = cells[i].row;
        // The first line of a category with its name
        if (rows[row - 1]?.head !== undefined)
            list.positionViewAtIndex(row - 1, ListView.Contain);
        list.positionViewAtIndex(row, ListView.Contain);
    }
    function step(by) {
        const to = sel + by;
        if (to < 0 || to >= cells.length)
            return;
        choose(to);
        column = cells[to].col;
    }
    function line(by) {
        if (!cells.length)
            return;
        let r = cells[sel].row + by;
        while (rows[r] && !rows[r].items)
            r += by;
        if (rows[r])
            choose(rows[r].first + Math.min(column, rows[r].items.length - 1));
    }
    function jump(id) {
        if (searching)
            input.text = "";
        const r = rows.findIndex(x => x.group === id);
        if (r < 0)
            return;
        byKeys = true;
        sel = rows[r + 1].first;
        column = 0;
        list.positionViewAtIndex(r, ListView.Beginning);
        follow();
    }
    function nextGroup(by) {
        const ids = rows.filter(r => r.head !== undefined).map(r => r.group);
        const i = ids.indexOf(rows[cells[sel]?.row]?.group);
        if (!searching && i >= 0 && ids[i + by] !== undefined)
            jump(ids[i + by]);
    }
    function activate(i) {
        const e = cells[i]?.e;
        if (!e)
            return;
        Emojis.copy(e.emoji);
        Ui.close();
    }

    Connections {
        target: Emojis
        function onListChanged() { root.update(); }
        function onRecentLoaded() { root.update(); }
    }
    Component.onCompleted: {
        input.text = Ui.query;
        Ui.query = "";
        Emojis.load();
        update();
        input.forceActiveFocus();
    }

    Column {
        id: col
        width: root.pageWidth
        spacing: 12

        Row {
            width: parent.width
            spacing: 14
            Icon {
                id: glass
                anchors.verticalCenter: parent.verticalCenter
                name: "search"
                size: 24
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
                font.pixelSize: 22
                clip: true
                focus: true
                // A finger that focuses it brings up the on-screen keys
                onActiveFocusChanged: if (activeFocus && Touch.touchMode && !Touch.hasKeyboard) Ui.oskForField()
                onTextChanged: {
                    if (text !== "")
                        Ui.openedByHover = false;
                    root.update();
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Right) root.step(1);
                    else if (event.key === Qt.Key_Left) root.step(-1);
                    else if (event.key === Qt.Key_Down) root.line(1);
                    else if (event.key === Qt.Key_Up) root.line(-1);
                    else if (event.key === Qt.Key_PageDown) root.nextGroup(1);
                    else if (event.key === Qt.Key_PageUp) root.nextGroup(-1);
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.activate(root.sel);
                    else return;
                    event.accepted = true;
                }

                Txt {
                    visible: input.text === ""
                    text: "Search emoji"
                    size: 22
                    face: Theme.font.light
                    color: Theme.ink.mute
                    opacity: 0.6
                }
            }
        }

        // The categories
        Row {
            id: bar
            readonly property var shown: Emojis.groups.filter(g => g.id !== "recent" || Emojis.recent.length > 0)
            Repeater {
                model: bar.shown
                Tap {
                    id: tab
                    required property var modelData
                    width: root.pageWidth / bar.shown.length
                    height: 38
                    radius: 12
                    active: root.group === modelData.id
                    onClicked: root.jump(modelData.id)
                    Icon {
                        anchors.centerIn: parent
                        name: tab.modelData.icon
                        filled: tab.active
                        size: 21
                        color: tab.pressed || tab.active ? tab.fg : Theme.ink.mute
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.ink.line
        }

        ListView {
            id: list
            visible: root.cells.length > 0
            width: parent.width
            height: {
                let h = 0;
                for (const r of root.rows) {
                    h += r.items ? root.cell : root.headHeight;
                    if (h >= root.maxHeight)
                        return root.maxHeight;
                }
                return h;
            }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: false
            model: root.rows
            onContentYChanged: root.follow()

            HoverHandler {
                onPointChanged: root.byKeys = false
            }

            delegate: Item {
                id: row
                required property var modelData
                width: ListView.view.width
                height: modelData.items ? root.cell : root.headHeight

                Txt {
                    visible: !row.modelData.items
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.head ?? ""
                    caps: true
                    color: Theme.ink.accent
                }
                Row {
                    Repeater {
                        model: row.modelData.items ?? []
                        Tap {
                            id: tile
                            required property var modelData
                            required property int index
                            readonly property int at: row.modelData.first + index
                            width: root.cell
                            height: root.cell
                            radius: 12
                            highlighted: at === root.sel
                            onClicked: root.activate(at)
                            onHoveredChanged: {
                                if (hovered && !root.byKeys) {
                                    root.sel = at;
                                    root.column = index;
                                }
                            }
                            Text {
                                anchors.centerIn: parent
                                text: tile.modelData.emoji
                                // fontconfig's emoji alias: the colour emoji
                                // font, also for text-default ones like ☺
                                // (else a text font draws them black)
                                font.family: "emoji"
                                font.pixelSize: 32
                            }
                        }
                    }
                }
            }
        }

        Txt {
            visible: root.cells.length === 0
            topPadding: 8
            bottomPadding: 8
            text: root.searching && Emojis.list.length ? "No emoji found" : ""
            caps: true
            color: Theme.ink.mute
        }

        // The chosen one's name
        Txt {
            visible: root.chosen !== null
            width: parent.width
            text: root.chosen?.name ?? ""
            face: Theme.font.regular
        }

        // Hints
        Row {
            spacing: 20
            Repeater {
                model: ["Arrows choose", "Enter copies", "PgUp PgDn category", "Ctrl+Tab GIFs"]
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
