import QtQuick
import Quickshell
import Quickshell.Io
import qs.core
import qs.components
import qs.services

// Settings 08 About: this machine, the versions, and what helps when something
// is wrong: restart the shell, its log, a check of Hyprland's config.
Flickable {
    id: root

    readonly property var c: Theme.paper
    property var info: ({})
    // The config check: "", "checking", "ok" or what is wrong
    property string checked: ""

    contentHeight: col.implicitHeight + 40
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    acceptedButtons: Qt.NoButton

    Process {
        running: true
        command: [Quickshell.shellPath("lib/about.sh"), Quickshell.shellPath(".")]
        stdout: StdioCollector {
            onStreamFinished: { try { root.info = JSON.parse(text); } catch (e) {} }
        }
    }
    Process {
        id: verify
        command: ["sh", "-c", "Hyprland --verify-config 2>&1 | grep -iE 'error|:[0-9]+:' | grep -viE '^(\\[LOG\\]|config ok)' | head -n 4"]
        stdout: StdioCollector { id: found }
        onExited: root.checked = found.text.trim() || "ok"
    }

    component Fact: SetRow {
        property string value
        visible: value !== ""
        Txt {
            text: parent.parent.value
            face: Theme.font.regular
            color: root.c.fg
        }
    }

    Column {
        id: col
        width: root.width

        SetSection { text: "This machine" }
        Fact { label: "System"; value: root.info.system ?? "" }
        Fact { label: "Processor"; value: root.info.cpu ?? "" }
        Fact { label: "Graphics"; value: root.info.gpu ?? "" }
        Fact { label: "Memory"; value: root.info.memory ?? "" }
        Fact { label: "Disk"; value: root.info.disk ?? "" }

        SetSection { text: "Versions" }
        Fact { label: "SomeShell"; value: root.info.commit ?? "" }
        Fact { label: "Hyprland"; value: root.info.hyprland ?? "" }
        Fact { label: "Quickshell"; value: root.info.quickshell ?? "" }
        Fact { label: "Kernel"; value: root.info.kernel ?? "" }

        SetSection { text: "When something is wrong" }
        SetRow {
            label: "Restart the shell"
            hint: "Ctrl+Super+R. Your windows stay."
            SetButton {
                text: "Restart"
                icon: "restart_alt"
                onClicked: Quickshell.execDetached(["hyprctl", "eval", "hl.exec_cmd(SCRIPTS .. '/shell.sh')"])
            }
        }
        SetRow {
            label: "The shell's log"
            hint: "Opens as a text file."
            SetButton {
                text: "Open"
                icon: "description"
                onClicked: Run.app(["sh", "-c", "f=\"${XDG_RUNTIME_DIR:-/tmp}/someshell-log.txt\"; qs -c someshell log 2>/dev/null | sed 's/\\x1b\\[[0-9;]*m//g' > \"$f\"; exec xdg-open \"$f\""])
            }
        }
        SetRow {
            label: "Hyprland's config"
            hint: root.checked === "" ? "Looks for mistakes without loading it." : root.checked === "checking" ? "Checking…" : root.checked === "ok" ? "No mistakes found." : root.checked
            SetButton {
                text: "Check"
                icon: "rule"
                enabled: root.checked !== "checking"
                onClicked: {
                    root.checked = "checking";
                    verify.running = true;
                }
            }
        }
    }
}
