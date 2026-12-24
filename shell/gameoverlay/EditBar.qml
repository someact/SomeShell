import QtQuick
import qs.core
import qs.components
import qs.services

// The bar of the overlay's edit view: a chip per panel (a click turns it on
// and shows its options; again turns it off), the chosen panel's options, and
// quick actions.
Rectangle {
    id: root

    readonly property string kind: GameOverlay.chosen
    readonly property var o: GameOverlay.panels[kind]
    readonly property var info: GameOverlay.kind(kind)
    function set(changes) { GameOverlay.set(kind, changes); }

    width: col.width + 48
    height: col.height + 36
    radius: Theme.shape.openRadius
    color: Theme.ink.bg

    // A click on the bar is not a click on the veil
    MouseArea { anchors.fill: parent }

    component Opt: Row {
        property string label
        anchors.verticalCenter: parent?.verticalCenter
        default property alias content: holder.data
        spacing: 10
        Txt {
            anchors.verticalCenter: parent.verticalCenter
            caps: true
            color: Theme.ink.mute
            text: parent.label
        }
        Row { id: holder; anchors.verticalCenter: parent.verticalCenter; spacing: 6 }
    }

    Column {
        id: col
        x: 24
        y: 18
        spacing: 16

        // ── The panels ──
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            Repeater {
                model: GameOverlay.kinds
                Chip {
                    required property var modelData
                    icon: modelData.icon
                    label: modelData.label
                    active: GameOverlay.panels[modelData.id].on
                    onClicked: {
                        // On but not chosen: its options first
                        if (!active || GameOverlay.chosen === modelData.id)
                            GameOverlay.toggle(modelData.id);
                        GameOverlay.chosen = modelData.id;
                    }
                    Rectangle {
                        visible: GameOverlay.chosen === parent.modelData?.id
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height + 5
                        width: 14
                        height: 2
                        radius: 1
                        color: Theme.ink.fg
                    }
                }
            }
        }

        Rectangle { width: Math.max(chosenRow.width, chosenMore.width, actions.width, 760); height: 1; color: Theme.ink.line }

        // ── The chosen one's options ──
        Row {
            id: chosenRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 26
            opacity: root.o.on ? 1 : 0.4
            enabled: root.o.on
            Opt {
                label: "Size"
                IconChoice {
                    c: Theme.ink
                    showLabel: false
                    options: [{ value: 0, text: "S" }, { value: 1, text: "M" }, { value: 2, text: "L" }]
                    value: root.o.size
                    onPicked: v => root.set({ size: v })
                }
            }
            Opt {
                visible: root.kind !== "crosshair"
                label: "Card"
                Switch { c: Theme.ink; checked: root.o.card !== false; onToggled: on => root.set({ card: on }) }
            }
            Opt {
                label: "Only over games"
                Switch { c: Theme.ink; checked: root.o.games; onToggled: on => root.set({ games: on }) }
            }
            Opt {
                visible: root.kind === "lyrics"
                label: "Next line"
                Switch { c: Theme.ink; checked: !!root.o.next; onToggled: on => root.set({ next: on }) }
            }
            Opt {
                visible: root.kind === "clock"
                label: "Played time"
                Switch { c: Theme.ink; checked: !!root.o.played; onToggled: on => root.set({ played: on }) }
            }
            Opt {
                visible: root.kind === "crosshair"
                label: "Shape"
                IconChoice {
                    c: Theme.ink
                    showLabel: false
                    options: [{ value: "cross", text: "Cross" }, { value: "gap", text: "Gap" }, { value: "dot", text: "Dot" }, { value: "ring", text: "Ring" }]
                    value: root.o.shape ?? ""
                    onPicked: v => root.set({ shape: v })
                }
            }
            Row {
                visible: root.kind === "crosshair"
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Repeater {
                    model: ["#ffffff", "#3dff7c", "#ff4d4d", "#4de8ff", "#ffe14d"]
                    Rectangle {
                        required property string modelData
                        width: 24
                        height: 24
                        radius: 12
                        color: modelData
                        border.width: root.o.color === modelData ? 3 : 0
                        border.color: Theme.ink.line
                        scale: root.o.color === modelData ? 1.15 : 1
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.set({ color: parent.modelData }) }
                    }
                }
            }
            Opt {
                visible: root.kind === "timer"
                label: "Count"
                IconChoice {
                    c: Theme.ink
                    showLabel: false
                    options: [{ value: 0, text: "Up" }, { value: 5, text: "5" }, { value: 10, text: "10" }, { value: 15, text: "15" }, { value: 30, text: "30" }, { value: 60, text: "60" }]
                    value: root.o.minutes ?? 0
                    onPicked: v => root.set({ minutes: v })
                }
            }
            Chip {
                visible: root.kind === "timer"
                anchors.verticalCenter: parent.verticalCenter
                icon: GameOverlay.timerRuns ? "pause" : "play_arrow"
                label: GameOverlay.timerRuns ? "Pause" : "Start"
                onClicked: GameOverlay.timerToggle()
            }
            Chip {
                visible: root.kind === "timer"
                anchors.verticalCenter: parent.verticalCenter
                icon: "restart_alt"
                label: "Reset"
                onClicked: GameOverlay.timerReset()
            }
        }
        // Translate: where it reads and what
        Row {
            id: chosenMore
            visible: root.kind === "translate"
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 26
            opacity: root.o.on ? 1 : 0.4
            enabled: root.o.on
            Chip {
                anchors.verticalCenter: parent.verticalCenter
                visible: GameOverlay.canTranslate
                active: !GameOverlay.area
                icon: "screenshot_region"
                label: GameOverlay.area ? "Another box" : "Choose the box"
                onClicked: GameOverlay.choosing = true
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                visible: !GameOverlay.canTranslate
                color: Theme.ink.mute
                text: !GameOverlay.helperThere ? "The reader is not built: run ./install.sh builds" : "No language for tesseract is installed"
            }
            Opt {
                visible: GameOverlay.canTranslate
                label: "On screen"
                Select {
                    c: Theme.ink
                    width: 170
                    options: GameOverlay.languages.map(l => ({ value: l, label: root.languageName(l) }))
                    value: GameOverlay.readLanguage
                    onPicked: v => root.set({ read: v })
                }
            }
            Opt {
                visible: GameOverlay.canTranslate
                label: "Into"
                Select {
                    c: Theme.ink
                    width: 170
                    options: [{ value: "auto", label: "Thai or English" }, { value: "th", label: "Thai" }, { value: "en", label: "English" }]
                    value: root.o.into ?? "auto"
                    onPicked: v => root.set({ into: v })
                }
            }
            Opt {
                visible: GameOverlay.canTranslate
                label: "Original"
                Switch { c: Theme.ink; checked: !!root.o.original; onToggled: on => root.set({ original: on }) }
            }
        }

        Rectangle { width: parent.width; height: 1; color: Theme.ink.line }

        // ── Quick actions ──
        Row {
            id: actions
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            Chip { icon: "screenshot_monitor"; label: "Screenshot"; onClicked: GameOverlay.closeThen(() => Capture.screen()) }
            Chip {
                icon: Recorder.recording ? "stop_circle" : "screen_record"
                label: Recorder.recording ? "Stop recording" : "Record"
                active: Recorder.recording
                onClicked: GameOverlay.closeThen(() => Recorder.toggle(true))
            }
            Chip { icon: Audio.micMuted ? "mic_off" : "mic"; label: Audio.micMuted ? "Mic off" : "Mic on"; active: Audio.micMuted; onClicked: Audio.toggleMic() }
            Chip { icon: "do_not_disturb_on"; label: "Do not disturb"; active: Notifications.dnd; onClicked: Notifications.dnd = !Notifications.dnd }
            Chip { icon: "sports_esports"; label: "Game mode"; active: GameMode.active; onClicked: GameMode.toggle() }
        }
    }

    function languageName(code) {
        const names = { eng: "English", tha: "Thai", jpn: "Japanese", jpn_vert: "Japanese, vertical", kor: "Korean", chi_sim: "Chinese, simplified",
            chi_tra: "Chinese, traditional", fra: "French", deu: "German", spa: "Spanish", rus: "Russian", ita: "Italian", por: "Portuguese", vie: "Vietnamese" };
        return names[code] ?? code;
    }
}
