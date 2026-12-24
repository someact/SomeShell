import QtQuick
import Quickshell
import Quickshell.Io
import qs.core
import qs.components

// The Performance panel: processor, graphics and memory in percent, with the
// temperatures. lib/sysmon.sh samples every 2 s, only while this shows. No
// frame rate: only something inside the game knows it (MangoHud).
Row {
    id: root

    property real k: 1
    property bool card: true
    property var s: null
    // The first sample has nothing to compare with: its load says 0
    property int samples: 0

    spacing: 16 * k

    Process {
        running: true
        command: [Quickshell.shellPath("lib/sysmon.sh"), "2"]
        stdout: SplitParser {
            onRead: line => { try { root.s = JSON.parse(line); root.samples++; } catch (e) {} }
        }
    }

    Repeater {
        model: [
            { name: "CPU", value: root.samples > 1 ? root.s.cpu : -1, heat: root.s ? root.s.cpuTemp : 0 },
            { name: "GPU", value: root.s && root.s.gpu !== null && root.s.gpu !== undefined ? root.s.gpu : -1, heat: root.s ? root.s.gpuTemp : 0 },
            { name: "RAM", value: root.s?.memTotal ? root.s.memUsed / root.s.memTotal * 100 : -1, heat: 0 }
        ].filter(m => m.name !== "GPU" || !root.s || m.value >= 0)
        Row {
            id: one
            required property var modelData
            spacing: 6 * root.k
            Txt {
                anchors.baseline: number.baseline
                caps: true
                size: Math.round(11 * root.k)
                color: root.card ? Theme.ink.mute : "white"
                style: root.card ? Text.Normal : Text.Outline
                styleColor: "black"
                text: one.modelData.name
            }
            Txt {
                id: number
                // As wide as three digits, so the row does not shift
                width: wide.advanceWidth
                horizontalAlignment: Text.AlignRight
                size: Math.round(17 * root.k)
                face: Theme.font.medium
                color: root.card ? Theme.ink.fg : "white"
                style: root.card ? Text.Normal : Text.Outline
                styleColor: "black"
                text: one.modelData.value < 0 ? "–" : Math.round(one.modelData.value) + "%"
                TextMetrics {
                    id: wide
                    font: number.font
                    text: "100%"
                }
            }
            Txt {
                visible: one.modelData.heat > 0
                anchors.baseline: number.baseline
                size: Math.round(13 * root.k)
                color: one.modelData.heat >= 85 ? Theme.ink.error : root.card ? Theme.ink.mute : "white"
                style: root.card ? Text.Normal : Text.Outline
                styleColor: "black"
                text: Math.round(one.modelData.heat) + "°"
            }
        }
    }
}
