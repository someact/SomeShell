import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.core
import qs.components
import qs.services

// Settings 07 Sharing: Quick Share (receiving, the folder) and how Bluetooth
// shows this machine.
Flickable {
    id: root

    readonly property var c: Theme.paper
    readonly property var adapter: Bluetooth.defaultAdapter

    contentHeight: col.implicitHeight + 40
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    acceptedButtons: Qt.NoButton

    Column {
        id: col
        width: root.width

        SetSection { text: "Quick Share" }
        SetRow {
            visible: !Share.available
            label: root.adapter ? "Not running" : "No Bluetooth adapter"
            hint: root.adapter ? (Share.installed ? "The helper has not answered yet." : "The helper is not built: run ./install.sh builds") : "Quick Share needs one to be found by phones."
        }
        SetRow {
            label: "Receive files"
            hint: Config.share.receive ? "Phones nearby can send here; you accept each one." : "Not visible, incoming files are refused. Sending still works."
            Switch {
                checked: Config.share.receive
                onToggled: on => Config.share.receive = on
            }
        }
        SetRow {
            label: "Save to"
            hint: folder.wrong ? "That folder does not exist." : ""
            SetField {
                id: folder
                property bool wrong: false
                width: 320
                placeholder: "Downloads"
                text: Config.share.folder.replace(Paths.home, "~")
                onAccepted: t => {
                    const path = t.replace(/^~(?=\/|$)/, Paths.home).replace(/(.)\/+$/, "$1");
                    check.path = path;
                    check.exec(["test", "-d", path || "/", "-a", "-w", path || Paths.home]);
                }
                FolderCheck {
                    id: check
                    property string path
                    onAnswer: ok => {
                        folder.wrong = !ok;
                        if (ok)
                            Config.share.folder = path;
                    }
                }
            }
        }

        SetSection { visible: root.adapter !== null; text: "Bluetooth" }
        SetRow {
            visible: root.adapter !== null
            label: "Name"
            hint: "What other devices see, in Quick Share too."
            Txt {
                text: root.adapter?.name ?? ""
                face: Theme.font.regular
                color: root.c.fg
            }
        }
        SetRow {
            visible: root.adapter !== null
            label: "Bluetooth"
            Switch {
                checked: root.adapter?.enabled ?? false
                onToggled: on => root.adapter.enabled = on
            }
        }
        SetRow {
            visible: root.adapter?.enabled ?? false
            label: "Visible to every device"
            hint: "Goes off by itself after a few minutes."
            Switch {
                checked: root.adapter?.discoverable ?? false
                onToggled: on => root.adapter.discoverable = on
            }
        }
    }
}
