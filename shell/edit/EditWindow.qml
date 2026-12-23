import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.core
import qs.components
import qs.services

// Edit mode on one monitor: the desktop zooms down into a live card, the
// strip on top (preset, Undo, Save, Save as new, Done) and the editing panel
// below with its tabs. The strip and panel are on the island's monitor only;
// other monitors show their card. One motion: the zoom in and out.
PanelWindow {
    id: win

    required property ShellScreen modelData
    readonly property bool main: (Quickshell.screens.find(s => s.name === Ui.editMonitor) ?? Quickshell.screens[0])?.name === modelData.name
    readonly property real sw: modelData.width
    readonly property real sh: modelData.height

    screen: modelData
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "someshell:edit"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: main ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // 0: the card fills the screen (the desktop as it is), 1: zoomed out
    property real zoom: 0
    Component.onCompleted: {
        if (main)
            Editor.start();
        zoom = 1;
    }
    Behavior on zoom {
        NumberAnimation { duration: Motion.slow; easing.type: Easing.InOutCubic }
    }
    // Done: zoom back to the full desktop, then close
    function done() {
        Ui.endEdit();
    }
    Connections {
        target: Ui
        function onEditClosingChanged() { if (Ui.editClosing) win.zoom = 0; }
    }

    // Where the card ends up: centred at the top, as large as the panel allows.
    // The Wallpaper tab has the taller, wider panel (library and the chosen
    // wallpaper side by side): the card zooms out further while it shows.
    readonly property bool widePanel: main && Ui.editTab === "wallpaper"
    // 0: the usual panel, 1: the Wallpaper tab's (one value, so height,
    // width and the card move together)
    property real wideness: widePanel ? 1 : 0
    Behavior on wideness {
        NumberAnimation { duration: Motion.slow; easing.type: Easing.InOutCubic }
    }
    readonly property real panelHeight: main ? 280 + 140 * wideness : 0
    // At least what the tabs need, also under a small card (the tablet)
    readonly property real usualWidth: Math.max(target.width, Math.min(sw - 80, 1080))
    readonly property real panelWidth: usualWidth + Math.max(0, Math.min(sw - 160, 1440) - usualWidth) * wideness
    readonly property real cardScale: Math.min(0.66, (sh - panelHeight - 140) / sh)
    readonly property rect target: Qt.rect((sw - sw * cardScale) / 2, 72, sw * cardScale, sh * cardScale)

    function askName() {
        saveAs.text = "";
        saveAs.visible = true;
        saveAs.focusField();
    }
    // The thumbnail is the card itself, without the outline of a chosen part
    function save(name) {
        Presets.save(name, "none");
    }
    Connections {
        target: Presets
        enabled: win.main
        function onSaved(name, dir) {
            card.showChoice = false;
            Qt.callLater(() => card.grabToImage(r => {
                r.saveToFile(dir + "/thumb.png");
                card.showChoice = true;
                Presets.refresh();
            }, Qt.size(360, Math.round(360 * win.sh / win.sw))));
        }
    }

    // Everything the window shows, in one focus scope: a key the focused
    // control does not use comes up to here, so the keys below work wherever
    // the focus is.
    // Esc lets go of a field, then of a chosen widget, then closes; Ctrl+Z
    // undoes (in a field: the typing); Delete removes the chosen widget
    FocusScope {
        id: keys
        anchors.fill: parent
        focus: win.main

        // Takes the keyboard back from a field or a control
        function release() {
            const it = Window.activeFocusItem;
            if (!it || it === keys)
                return;
            // (cleared first: a scope hands the focus back to what had it)
            it.focus = false;
            keys.forceActiveFocus();
        }
        Connections {
            target: Ui
            enabled: win.main
            function onEditWidgetChanged() { keys.release(); }
            function onEditTabChanged() { keys.release(); }
        }
        Keys.onPressed: event => {
            const typing = Window.activeFocusItem?.cursorPosition !== undefined;
            if (event.key === Qt.Key_Escape && typing)
                release();
            else if (event.key === Qt.Key_Escape && Ui.editWidget !== "")
                Ui.editWidget = "";
            else if (event.key === Qt.Key_Escape)
                win.done();
            else if ((event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) && !typing && Ui.editTab === "widgets" && Ui.editWidget !== "") {
                Editor.record();
                Widgets.remove(Ui.editWidget);
                Ui.editWidget = "";
            }
            else if (event.key === Qt.Key_Z && (event.modifiers & Qt.ControlModifier) && !typing)
                Editor.undo();
            else
                return;
            event.accepted = true;
        }

        // Behind the card
        Rectangle {
            anchors.fill: parent
            color: Theme.ink.bg
            opacity: win.zoom
        }

        DeskCard {
            id: card
            screen: win.modelData
            interactive: win.main && win.zoom === 1
            corners: win.zoom
            x: win.target.x * win.zoom
            y: win.target.y * win.zoom
            width: win.sw + (win.target.width - win.sw) * win.zoom
            height: win.sh + (win.target.height - win.sh) * win.zoom
        }

        // Top strip
        Item {
            visible: win.main
            opacity: win.zoom
            x: Math.min(card.x, panel.x)
            width: Math.max(card.width, panel.width)
            height: 72
            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 14
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Edit desktop"
                    caps: true
                    size: Theme.font.title
                    face: Theme.font.bold
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (Desktop.preset || "No preset") + (Editor.edited ? "  ·  edited" : "")
                    caps: true
                    color: Theme.ink.mute
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                StripButton {
                    icon: "undo"
                    label: "Undo"
                    enabled: Editor.canUndo
                    onClicked: Editor.undo()
                }
                StripButton {
                    icon: "save"
                    label: "Save"
                    visible: !saveAs.visible
                    onClicked: Desktop.preset ? win.save(Desktop.preset) : win.askName()
                }
                Field {
                    id: saveAs
                    visible: false
                    anchors.verticalCenter: parent.verticalCenter
                    width: 200
                    placeholder: "Preset name, Enter"
                    onAccepted: text => {
                        if (text.trim())
                            win.save(text.trim());
                        visible = false;
                    }
                    Keys.onEscapePressed: visible = false
                }
                StripButton {
                    icon: "bookmark_add"
                    label: "Save as new"
                    visible: !saveAs.visible
                    onClicked: win.askName()
                }
                StripButton {
                    icon: "check"
                    label: "Done"
                    active: true
                    onClicked: win.done()
                }
            }
        }

        // (only here: a hidden panel on another monitor would load its tab too)
        Loader {
            id: panel
            active: win.main
            source: "EditPanel.qml"
            opacity: win.zoom
            x: (win.sw - width) / 2
            y: win.target.y + win.target.height + 20
            width: win.panelWidth
            height: win.panelHeight
        }

        // A widget dragged from the drawer: its icon under the mouse (the card
        // shows where it lands)
        Rectangle {
            visible: win.main && Ui.drawerDrag !== null
            x: (Ui.drawerDrag?.x ?? 0) - width / 2
            y: (Ui.drawerDrag?.y ?? 0) - height / 2
            width: 52
            height: 52
            radius: 26
            color: Theme.ink.accent
            Icon {
                anchors.centerIn: parent
                name: Widgets.kind(Ui.drawerDrag?.kind ?? "")?.icon ?? "widgets"
                filled: true
                size: 26
                color: Theme.ink.onAccent
            }
        }
    }

    component StripButton: Tap {
        id: btn
        property string icon
        property string label
        anchors.verticalCenter: parent?.verticalCenter
        implicitWidth: btnRow.implicitWidth + 24
        implicitHeight: 38
        radius: 19
        outlined: true
        Row {
            id: btnRow
            anchors.centerIn: parent
            spacing: 8
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: btn.icon
                size: 18
                color: btn.fg
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: btn.label
                caps: true
                color: btn.fg
            }
        }
    }
}
