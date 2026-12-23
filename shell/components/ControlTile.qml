import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.core
import qs.components
import qs.services

// One control tile of any kind at any size ("WxH" in cells, 1x1 to 4x3).
// Bigger tiles show more: Sound and Brightness get a slider beside the text
// when one row high and wide, a slider along the bottom when taller, and a
// big number when both wide and tall. `held` is a long press (quick edit).
Item {
    id: root

    property string kind
    property string size: "1x1"
    readonly property int cols: Number(size[0]) || 1
    readonly property int rows: Number(size[2]) || 1
    readonly property bool wide: cols > 1
    readonly property bool tall: rows > 1
    readonly property bool big: wide && tall
    // Slider beside the text (one row, wide) or along the bottom (taller)
    readonly property bool sideSlider: wide && !tall
    readonly property bool bottomSlider: tall
    readonly property real sideSliderWidth: (width - 28) * 0.5
    signal held

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var btConnected: adapter?.devices.values.filter(d => d.connected) ?? []

    Loader {
        id: loader
        anchors.fill: parent
        sourceComponent: ({
            net: net, bt: bt, sound: sound, night: night, dnd: dnd, awake: awake, game: game,
            brightness: brightness, shot: shot, record: record,
            dark: dark, mic: mic, picker: picker, clipboard: clipboard, wallpaper: wallpaper, preset: preset, lock: lock, share: share,
            warp: warp, battery: battery, osk: osk
        })[root.kind] ?? null
    }
    Connections {
        target: loader.item
        ignoreUnknownSignals: true
        function onHeld() { root.held(); }
    }

    Component {
        id: net
        Tile {
            icon: Network.icon
            label: "Internet"
            sub: Network.label
            active: Network.online
            more: true
            onClicked: Network.hasWifi ? Network.setWifi(!Network.wifiOn) : Ui.detail = "net"
            onOpened: Ui.detail = "net"
        }
    }
    Component {
        id: bt
        Tile {
            icon: root.adapter?.enabled ? "bluetooth" : "bluetooth_disabled"
            label: "Bluetooth"
            sub: !root.adapter ? "No adapter" : !root.adapter.enabled ? "Off"
                : root.btConnected.length ? root.btConnected.map(d => d.name).join(", ") : "On"
            active: root.adapter?.enabled ?? false
            enabled: root.adapter !== null
            more: true
            onClicked: if (root.adapter) root.adapter.enabled = !root.adapter.enabled
            onOpened: Ui.detail = "bt"
        }
    }
    Component {
        id: sound
        Tile {
            icon: Audio.muted ? "volume_off" : Audio.volume > 0.5 ? "volume_up" : "volume_down"
            label: "Sound"
            sub: root.big ? Audio.name(Audio.sink)
                : Audio.muted ? "Muted" : Math.round(Audio.volume * 100) + "%" + (root.wide ? "  ·  " + Audio.name(Audio.sink) : "")
            more: true
            onClicked: Audio.toggleMute()
            onOpened: Ui.detail = "sound"
            reserveBottom: root.bottomSlider ? 34 : 0
            reserveRight: root.sideSlider ? root.sideSliderWidth + 14 : 0

            Digits {
                visible: root.big
                anchors.right: parent.right
                anchors.rightMargin: 34
                anchors.top: parent.top
                anchors.topMargin: -4
                text: String(Math.round(Audio.volume * 100))
                size: 52
                color: Theme.ink.fg
            }
            BarSlider {
                visible: root.sideSlider || root.bottomSlider
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.bottomSlider ? 0 : 4
                width: root.bottomSlider ? parent.width : root.sideSliderWidth
                height: root.bottomSlider ? 24 : 16
                bars: Math.max(10, Math.round(width / 10.5))
                value: Math.min(1, Audio.volume)
                fill: Audio.muted ? Theme.ink.mute : Theme.ink.fg
                onMoved: v => Audio.setVolume(v)
            }
        }
    }
    Component {
        id: brightness
        Tile {
            icon: "light_mode"
            label: "Brightness"
            sub: !Brightness.available ? "Not available"
                : root.sideSlider ? Brightness.value + "%  ·  " + Brightness.label
                : root.big ? Brightness.label : Brightness.value + "%"
            // The page (per-monitor brightness, monitors on/off, extend,
            // mirror) is useful without brightness too
            enabled: Brightness.available || Displays.live.length > 1
            more: true
            onClicked: Ui.detail = "display"
            onOpened: Ui.detail = "display"
            reserveRight: root.sideSlider ? root.sideSliderWidth + 14 : 0
            reserveBottom: root.bottomSlider ? 34 : 0
            Digits {
                visible: root.big && Brightness.available
                anchors.right: parent.right
                // Clear of the page arrow
                anchors.rightMargin: 34
                anchors.top: parent.top
                anchors.topMargin: -4
                text: String(Brightness.value)
                size: 52
                color: Theme.ink.fg
            }
            BarSlider {
                visible: (root.sideSlider || root.bottomSlider) && Brightness.available
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.bottomSlider ? 0 : 4
                width: root.bottomSlider ? parent.width : root.sideSliderWidth
                height: root.bottomSlider ? 24 : 16
                bars: Math.max(10, Math.round(width / 10.5))
                value: Brightness.value / 100
                onMoved: v => Brightness.set(v * 100)
            }
        }
    }
    Component {
        id: night
        Tile {
            icon: "nightlight"
            label: "Night light"
            sub: NightLight.on ? NightLight.temperature + " K" : Config.nightLight.auto ? "From " + Config.nightLight.from : "Off"
            active: NightLight.on
            more: true
            onClicked: NightLight.toggle()
            onOpened: Ui.detail = "night"
        }
    }
    Component {
        id: dnd
        Tile {
            icon: "do_not_disturb_on"
            label: "Do not disturb"
            sub: Notifications.dnd ? "On" : "Off"
            active: Notifications.dnd
            onClicked: Notifications.dnd = !Notifications.dnd
        }
    }
    Component {
        id: awake
        Tile {
            icon: "coffee"
            label: "Keep awake"
            sub: KeepAwake.status
            active: KeepAwake.on
            more: true
            onClicked: KeepAwake.toggle()
            onOpened: Ui.detail = "awake"
        }
    }
    Component {
        id: game
        Tile {
            icon: "sports_esports"
            label: "Game mode"
            sub: GameMode.active ? "On" : "Auto"
            active: GameMode.active
            onClicked: GameMode.toggle()
        }
    }
    Component {
        id: shot
        Tile {
            icon: "screenshot_region"
            label: "Screenshot"
            sub: "Region"
            onClicked: Capture.start("shot")
        }
    }
    Component {
        id: record
        Tile {
            icon: "screen_record"
            label: "Record"
            sub: Recorder.recording ? "Stop" : "Screen"
            active: Recorder.recording
            onClicked: {
                Ui.close();
                Recorder.toggle(false);
            }
        }
    }

    // New with quick edit
    Component {
        id: dark
        Tile {
            icon: Theme.dark ? "dark_mode" : "light_mode"
            label: "Dark mode"
            sub: Theme.dark ? "On" : "Off"
            active: Theme.dark
            onClicked: Config.theme.mode = Theme.dark ? "light" : "dark"
        }
    }
    Component {
        id: mic
        Tile {
            icon: Audio.micMuted ? "mic_off" : "mic"
            label: "Microphone"
            sub: !Audio.source ? "No microphone" : Audio.micMuted ? "Off" : "On"
            active: !!Audio.source && !Audio.micMuted
            enabled: !!Audio.source
            onClicked: Audio.toggleMic()
        }
    }
    Component {
        id: picker
        Tile {
            icon: "colorize"
            label: "Color picker"
            sub: "Copies the color"
            onClicked: {
                Ui.close();
                Quickshell.execDetached(["sh", "-c", "sleep 0.4; hyprpicker -a"]);
            }
        }
    }
    Component {
        id: clipboard
        Tile {
            icon: "content_paste"
            label: "Clipboard"
            sub: "Super+V"
            onClicked: Ui.openPage("clipboard")
        }
    }
    Component {
        id: wallpaper
        Tile {
            icon: "shuffle"
            label: "Wallpaper"
            sub: "Random"
            more: true
            onClicked: Wallpapers.random()
            onOpened: Ui.edit("wallpaper")
        }
    }
    Component {
        id: preset
        Tile {
            icon: "dashboard_customize"
            label: "Preset"
            sub: Desktop.preset || "None"
            more: true
            onClicked: Ui.openPage("search", false, "/preset ")
            onOpened: Ui.edit("presets")
        }
    }
    // On-screen keyboard: shows or hides the keys (for apps; shell fields
    // bring them up by themselves when a finger focuses them)
    Component {
        id: osk
        Tile {
            icon: "keyboard"
            label: "Keyboard"
            sub: Ui.osk ? "Showing" : "On-screen keys"
            active: Ui.osk
            onClicked: Ui.toggleOsk()
        }
    }
    Component {
        id: lock
        Tile {
            icon: "lock"
            label: "Lock"
            sub: "Lock the screen"
            onClicked: {
                Ui.close();
                Quickshell.execDetached(["loginctl", "lock-session"]);
            }
        }
    }
    // Quick Share: a click turns receiving on or off; the arrow (and a right
    // click, Shift+Enter) opens the Quick Share page
    Component {
        id: share
        Tile {
            icon: "share"
            label: "Quick Share"
            active: Share.alive && Share.receiving
            sub: !Share.adapter ? "No Bluetooth"
                : !Share.installed ? "Not installed"
                : Jobs.list.some(j => j.kind === "send" || j.kind === "receive") ? "Sharing…"
                : Share.receiving ? "Receiving on" : "Receiving off"
            enabled: !!Share.adapter && Share.installed
            more: true
            onClicked: Share.toggleReceive()
            onOpened: Share.openPage()
        }
    }
    // Battery: a click turns Power saver on or off; the arrow opens the
    // Battery page (mode, charge limit)
    Component {
        id: battery
        Tile {
            icon: PowerMode.saver ? "energy_savings_leaf" : Battery.icon
            label: "Battery"
            sub: {
                const p = Battery.percent + "%";
                const state = Battery.held ? "Held" : Battery.charging ? "Charging" : PowerMode.available ? PowerMode.label : "";
                return state ? p + "  ·  " + state : p;
            }
            active: PowerMode.saver
            more: true
            onClicked: PowerMode.available ? PowerMode.toggleSaver() : Ui.detail = "battery"
            onOpened: Ui.detail = "battery"
        }
    }
    // WARP: a click connects or disconnects; the arrow (and a right click,
    // Shift+Enter) opens the WARP page with the mode
    Component {
        id: warp
        Tile {
            icon: Warp.connected ? "vpn_lock" : "vpn_key_off"
            label: "WARP"
            sub: Warp.connected && root.wide ? "Connected  ·  " + Warp.modeLabel : Warp.label
            active: Warp.on
            enabled: Warp.installed
            more: true
            onClicked: Warp.toggle()
            onOpened: Ui.detail = "warp"
        }
    }
}
