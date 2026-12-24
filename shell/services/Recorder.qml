pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.core

// Screen recording with wf-recorder: the focused monitor, or a box on one
// (the capture picker's Record mode), with or without sound, saved to
// ~/Videos/Recordings. While it runs the island shows it, and a line stands
// around the box (capture/RecordFrame.qml).
Singleton {
    id: root

    readonly property bool recording: proc.running
    property bool sound: false
    property real startedAt: 0
    property int seconds: 0
    property string file: ""
    property string output: ""
    // The box recorded, in layout pixels inside the monitor (null: all of it)
    property var box: null

    // By itself wf-recorder writes TV levels and calls them full range: black
    // plays as dark grey. So: TV levels in BT.709, and the file says so
    readonly property string colors: " -F scale=out_range=tv:out_color_matrix=bt709"
        + " -p color_range=tv -p colorspace=bt709 -p color_primaries=bt709 -p color_trc=bt709"

    function toggle(withSound) {
        if (recording) {
            stop();
            return;
        }
        start(withSound === true, Hyprland.focusedMonitor?.name ?? "", null);
    }
    // area: { x, y, w, h, left, top }, left and top being the monitor's place
    // in the layout. It must lie inside the monitor: wf-recorder answers a box
    // that does not by recording everything
    function start(withSound, monitor, area) {
        if (recording)
            return;
        sound = withSound;
        output = monitor;
        box = area;
        const dir = Paths.home + "/Videos/Recordings";
        file = dir + "/Recording_" + Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH.mm.ss") + ".mp4";
        const place = area ? (area.left + area.x) + "," + (area.top + area.y) + " " + area.w + "x" + area.h : "";
        // Sound = what the computer plays (the default output's monitor), not the mic
        proc.command = ["sh", "-c",
            "mkdir -p \"$1\"; f=\"$2\"; o=\"$3\"; s=\"$4\"; g=\"$5\"; set -- wf-recorder -f \"$f\"" + root.colors + "; "
            + "[ -n \"$o\" ] && set -- \"$@\" -o \"$o\"; "
            + "[ -n \"$g\" ] && set -- \"$@\" -g \"$g\"; "
            + "[ \"$s\" = 1 ] && set -- \"$@\" --audio=\"$(pactl get-default-sink).monitor\"; exec \"$@\"",
            "sh", dir, file, output, sound ? "1" : "0", place];
        proc.running = true;
        startedAt = Date.now();
        seconds = 0;
    }
    // Once: a second SIGINT while it finishes the file would cut it off
    property bool stopping: false
    function stop() {
        if (stopping)
            return;
        stopping = true;
        proc.signal(2); // SIGINT: wf-recorder finishes the file
    }

    Process {
        id: proc
        property string last: ""
        stderr: SplitParser {
            onRead: line => { if (line.trim()) proc.last = line.trim(); }
        }
        onStarted: {
            last = "";
            root.stopping = false;
        }
        onExited: code => {
            if (code === 0)
                Ui.showAlert("Recording saved", root.file.replace(Paths.home, "~"), "Record", "screen_record", { open: root.file });
            else
                Ui.showAlert("Recording failed", code === 127 ? "wf-recorder is not installed" : last, "Record", "error");
        }
    }
    Timer {
        running: root.recording
        interval: 1000
        repeat: true
        onTriggered: root.seconds = Math.round((Date.now() - root.startedAt) / 1000)
    }
}
