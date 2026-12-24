import QtQuick
import qs.core
import qs.components
import qs.services

// GIFs (/gif in search; services/Gifs.qml). A page with no tab, beside the
// clipboard and the emoji (Ctrl+Tab or the header's chips go between them).
// Type to search, arrows choose, Enter copies the link and closes,
// Shift+Enter the file, Ctrl+S or a right click saves it (again: takes it out).
Item {
    id: root

    readonly property int pageWidth: 588
    readonly property int columns: 3
    readonly property int maxRows: 4
    readonly property var results: Gifs.items
    readonly property var chosen: results[sel] ?? null
    property int sel: 0
    // Moved by keys: what scrolls under a still pointer is not chosen
    property bool byKeys: false
    onResultsChanged: sel = 0

    implicitWidth: pageWidth
    implicitHeight: col.implicitHeight

    function move(step) {
        // Past the last row is the next page, past the first the one before
        if (Math.abs(step) > 1 && (sel + step >= results.length ? Gifs.turn(1) : sel + step < 0 && Gifs.turn(-1)))
            return;
        if (!results.length)
            return;
        byKeys = true;
        sel = Math.max(0, Math.min(results.length - 1, sel + step));
        grid.positionViewAtIndex(sel, GridView.Contain);
    }
    function copy(item, asFile) {
        if (!item)
            return;
        asFile ? Gifs.copyFile(item) : Gifs.copyLink(item);
        Ui.close();
    }

    Component.onCompleted: {
        input.text = Ui.query;
        Ui.query = "";
        Gifs.look(input.text);
        Gifs.open();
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
                    Gifs.look(text);
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_S && (event.modifiers & Qt.ControlModifier)) { if (root.chosen) Gifs.keep(root.chosen); }
                    else if (event.key === Qt.Key_Down) root.move(root.columns);
                    else if (event.key === Qt.Key_Up) root.move(-root.columns);
                    else if (event.key === Qt.Key_Right) root.move(1);
                    else if (event.key === Qt.Key_Left) root.move(-1);
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.copy(root.chosen, event.modifiers & Qt.ShiftModifier);
                    else return;
                    event.accepted = true;
                }

                Txt {
                    visible: input.text === ""
                    text: Gifs.place === "online" ? "Search KLIPY" : "Search the saved ones"
                    size: 22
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

        // Where from, and the folder that saves go to
        Flow {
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
                    input.text = "";
                }
            }
        }

        // Only what shows plays
        GridView {
            id: grid
            readonly property int lines: Math.ceil(root.results.length / root.columns)
            visible: root.results.length > 0
            width: parent.width + 10
            height: Math.min(lines, root.maxRows) * cellHeight - 10
            cellWidth: width / root.columns
            cellHeight: (cellWidth - 10) * 9 / 16 + 10
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: false
            model: root.results

            HoverHandler {
                onPointChanged: root.byKeys = false
            }

            delegate: Item {
                id: cell
                required property var modelData
                required property int index
                width: grid.cellWidth
                height: grid.cellHeight

                Tap {
                    width: parent.width - 10
                    height: parent.height - 10
                    radius: 12
                    highlighted: cell.index === root.sel
                    onClicked: root.copy(cell.modelData, false)
                    onRightClicked: Gifs.keep(cell.modelData)
                    onHoveredChanged: if (hovered && !root.byKeys) root.sel = cell.index

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 3
                        radius: 9
                        color: Theme.ink.raised
                        clip: true
                        AnimatedImage {
                            anchors.fill: parent
                            source: Paths.url(cell.modelData.thumb)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                        Rectangle {
                            visible: Gifs.isKept(cell.modelData)
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 6
                            width: 22
                            height: 22
                            radius: 11
                            color: Theme.ink.accent
                            Icon {
                                anchors.centerIn: parent
                                name: "bookmark"
                                filled: true
                                size: 16
                                color: Theme.ink.onAccent
                            }
                        }
                    }
                    // The chosen one: a fill behind a picture hardly shows
                    Rectangle {
                        anchors.fill: parent
                        visible: cell.index === root.sel
                        radius: 12
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.ink.accent
                    }
                }
            }
        }

        Txt {
            visible: root.results.length === 0
            width: parent.width
            topPadding: 8
            bottomPadding: 8
            text: Gifs.busy ? "Looking"
                : Gifs.error === "key" ? "Searching needs your Klipy key: Settings, Apps"
                : Gifs.error === "offline" ? "Klipy does not answer"
                : Gifs.error !== "" ? Gifs.error
                : Gifs.place === "online" ? "Nothing found"
                : Gifs.hasKey ? "Nothing saved here yet: Ctrl+S on a GIF" : "Nothing saved yet. Searching needs your Klipy key: Settings, Apps"
            caps: true
            color: Theme.ink.mute
        }

        // Hints
        Row {
            spacing: 20
            Repeater {
                model: ["Enter copies the link", "Shift+Enter the file", "Ctrl+S saves", "↓ more"]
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
