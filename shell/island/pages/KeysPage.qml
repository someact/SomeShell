import QtQuick
import Quickshell.Io
import Quickshell.Hyprland
import qs.core
import qs.components
import qs.services
import "../../lib/binds.js" as Binds

// Keybind list (Super+/, or /keys in search). A page with no tab. Every bind
// with a description, by group, read from Hyprland itself when the page opens,
// so it is always what the keys really do. Type to filter by action or key
// ("super shift"); Up and Down scroll when it does not fit the screen.
Item {
    id: root

    readonly property int columnWidth: 344
    readonly property int gap: 28
    readonly property int rowHeight: 27
    readonly property int headHeight: 40
    // As many columns as the screen has room for
    readonly property int fit: Math.max(1, Math.min(4, Math.floor((Screen.width * 0.88 - 52 + gap) / (columnWidth + gap))))

    property var all: []
    property bool failed: false
    readonly property var found: Binds.filter(all, input.text)
    readonly property var columns: Binds.columns(found, fit, rowHeight, headHeight)
    readonly property int count: found.reduce((n, g) => n + g.rows.length, 0)

    // The width stays while typing, only the height follows
    implicitWidth: fit * (columnWidth + gap) - gap
    implicitHeight: col.implicitHeight

    Component.onCompleted: {
        reader.running = true;
        input.forceActiveFocus();
    }
    Process {
        id: reader
        command: ["hyprctl", "-j", "binds"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.all = Binds.groups(JSON.parse(text));
                    root.failed = false;
                } catch (e) {
                    root.failed = true;
                }
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) { if (event.name === "configreloaded") reader.running = true; }
    }

    Column {
        id: col
        width: root.implicitWidth
        spacing: 12

        // Filter
        Row {
            width: parent.width
            spacing: 14
            Icon {
                id: glass
                anchors.verticalCenter: parent.verticalCenter
                name: "keyboard"
                size: 24
                color: Theme.ink.mute
            }
            TextInput {
                id: input
                width: parent.width - glass.width - total.width - 28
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
                    list.contentY = 0;
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Down) list.scroll(root.rowHeight * 2);
                    else if (event.key === Qt.Key_Up) list.scroll(-root.rowHeight * 2);
                    else if (event.key === Qt.Key_PageDown) list.scroll(list.height * 0.9);
                    else if (event.key === Qt.Key_PageUp) list.scroll(-list.height * 0.9);
                    else return;
                    event.accepted = true;
                }

                Txt {
                    visible: input.text === ""
                    text: "What to do, or a key"
                    size: 22
                    face: Theme.font.light
                    color: Theme.ink.mute
                    opacity: 0.6
                }
            }
            Txt {
                id: total
                anchors.verticalCenter: parent.verticalCenter
                visible: root.all.length > 0
                text: root.count + (root.count === 1 ? " keybind" : " keybinds")
                caps: true
                color: Theme.ink.mute
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.ink.line
        }

        Flickable {
            id: list
            function scroll(by) { contentY = Math.max(0, Math.min(contentHeight - height, contentY + by)); }
            width: parent.width
            height: Math.min(contentHeight, Screen.height - 260)
            contentHeight: Math.max(sheet.implicitHeight, 60)
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: sheet
                spacing: root.gap
                Repeater {
                    model: root.columns
                    Column {
                        id: column
                        required property var modelData
                        width: root.columnWidth
                        Repeater {
                            model: column.modelData
                            Column {
                                id: group
                                required property var modelData
                                width: root.columnWidth
                                Txt {
                                    height: root.headHeight
                                    verticalAlignment: Text.AlignVCenter
                                    text: group.modelData.title
                                    caps: true
                                    color: Theme.ink.accent
                                }
                                Repeater {
                                    model: group.modelData.rows
                                    Item {
                                        id: bind
                                        required property var modelData
                                        width: root.columnWidth
                                        height: root.rowHeight
                                        Txt {
                                            anchors.left: parent.left
                                            anchors.right: caps.left
                                            anchors.rightMargin: 10
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: bind.modelData.label
                                            size: Theme.font.small
                                            face: Theme.font.regular
                                        }
                                        Row {
                                            id: caps
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 3
                                            Repeater {
                                                model: bind.modelData.keys
                                                Rectangle {
                                                    required property string modelData
                                                    width: Math.max(height, Math.ceil(cap.implicitWidth) + 11)
                                                    height: 21
                                                    radius: 6
                                                    color: Theme.ink.raised
                                                    border.width: 1
                                                    border.color: Theme.ink.line
                                                    Txt {
                                                        id: cap
                                                        anchors.centerIn: parent
                                                        text: parent.modelData
                                                        size: Theme.font.caption
                                                        face: Theme.font.regular
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Txt {
                visible: root.count === 0
                y: 20
                text: root.failed ? "Hyprland did not answer" : reader.running || root.all.length === 0 ? "" : "Nothing matches"
                caps: true
                color: Theme.ink.mute
            }
        }

        // Hints
        Row {
            spacing: 20
            Repeater {
                model: list.contentHeight > list.height ? ["Type to filter", "↑ ↓ scroll", "Esc close"] : ["Type to filter", "Esc close"]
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
