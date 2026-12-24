pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The shell's settings (~/.config/someshell/shell.json). Missing keys take the
// defaults below; a change from anywhere (here, the settings window, an
// editor) is picked up live. `Config.theme.mode = "light"` saves at once.
Singleton {
    id: root

    property alias island: adapter.island
    property alias theme: adapter.theme
    property alias wallpaper: adapter.wallpaper
    property alias nightLight: adapter.nightLight
    property alias calendar: adapter.calendar
    property alias gif: adapter.gif
    property alias share: adapter.share
    property alias lock: adapter.lock
    property alias idle: adapter.idle
    property alias capture: adapter.capture
    property alias keepAwake: adapter.keepAwake
    property alias battery: adapter.battery
    property alias osk: adapter.osk
    property alias touch: adapter.touch
    // (the file view says so before the values are in: one pass later)
    property bool loaded: false

    FileView {
        id: file
        path: Paths.config + "/shell.json"
        watchChanges: true
        // Our own write also changes the file: ignore that echo for a moment,
        // or several settings changed in one handler would undo each other
        property real lastWrite: 0
        onFileChanged: if (Date.now() - lastWrite > 600) reload()
        onAdapterUpdated: {
            lastWrite = Date.now();
            writeAdapter();
        }
        onLoadedChanged: Qt.callLater(() => { if (file.loaded) root.loaded = true; })
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                lastWrite = Date.now();
                writeAdapter();
                root.loaded = true;      // the defaults are the settings
            }
        }

        JsonAdapter {
            id: adapter

            property JsonObject island: JsonObject {
                // Follow the mouse to the monitor it is on (while closed), or
                // stay on `monitor` (a monitor name; empty = the first one)
                property bool follow: true
                property string monitor: ""
                // The island's style and color are part of the look: desktop.json (Desktop)
            }

            // Touch screens: three- and four-finger gestures (services/Gestures.qml)
            property JsonObject touch: JsonObject {
                property bool gestures: true
                // A bar over the focused floating window to drag it with one
                // finger (top/WindowHandle.qml)
                property bool handle: true
            }

            // The on-screen keys (osk/OskWindow.qml): docked along the bottom,
            // or floating at x, y (logical px on its monitor; -1 = centred
            // near the bottom)
            property JsonObject osk: JsonObject {
                property bool floating: false
                // The tray's keyboard button (with a touch screen)
                property bool trayButton: true
                property real x: -1
                property real y: -1
            }

            property JsonObject lock: JsonObject {
                // Lock screen style: headline (A), island (B) or contents
                // (C) (SomeShell.md section 5)
                property string style: "headline"
                // The line being sung, while a song with synced lyrics plays
                property bool lyrics: true
            }

            property JsonObject idle: JsonObject {
                // Minutes of no input before each step; 0 = never
                // (services/Idle.qml writes hypr/generated/hypridle.conf)
                property int lock: 10
                property int screenOff: 15
                property int sleep: 30
            }

            property JsonObject keepAwake: JsonObject {
                // Keep awake stays on, also after a reboot (a session's
                // keep awake lives in services/KeepAwake.qml)
                property bool always: false
            }

            property JsonObject battery: JsonObject {
                // Charge limit (services/ChargeLimit.qml): stop charging at
                // `limit` percent (100 = no limit), start again at `start`
                property int limit: 100
                property int start: 75
            }

            property JsonObject capture: JsonObject {
                // Screenshots include the mouse cursor (the picker's Cursor
                // switch, C; PrtSc follows it too)
                property bool cursor: false
                // Region recordings with what the computer plays (Sound, S)
                property bool sound: false
            }

            property JsonObject theme: JsonObject {
                property string mode: "dark"          // dark or light
                property string scheme: "scheme-smart" // matugen scheme
            }

            property JsonObject wallpaper: JsonObject {
                // Where /wall looks for images (empty = ~/Pictures/Wallpapers)
                property string folder: ""
                // Wallpaper Engine's assets/ folder for scenes (empty = the
                // usual Steam paths; wall/install.sh --assets writes it)
                property string assets: ""
                // Animated wallpapers (somewall): frame rate cap for scenes
                // (videos play at their own rate), render scale 0.25..1 (the
                // compositor stretches it), video decoding (auto, none, cuda,
                // vaapi, vulkan, v4l2m2m). A wallpaper's own settings win.
                property int fps: 60
                property real scale: 1
                // Texture resolution for scenes: 1 full, 2 half, 4 quarter
                // (large pictures kept smaller in memory)
                property int texres: 1
                property string hwdec: "auto"
                // Wallpapers may move with the music: levels of what plays, only
                // while one asks for them and something plays; nothing is kept
                property bool react: true
                // When an animated wallpaper stops (per monitor)
                property JsonObject pause: JsonObject {
                    property bool fullscreen: true   // a fullscreen window or a game
                    property bool covered: false     // windows cover the desktop
                    property bool battery: false     // running on battery
                    property bool locked: true       // the lock screen is up (it shows no wallpaper)
                }
            }

            property JsonObject share: JsonObject {
                // Quick Share receiving (visible, phones can send here)
                property bool receive: true
                // Where received files go (empty = ~/Downloads)
                property string folder: ""
            }

            property JsonObject gif: JsonObject {
                // The user's own Klipy key for /gif (partner.klipy.com);
                // filter: off, low, medium, high
                property string key: ""
                property string filter: "medium"
            }

            property JsonObject calendar: JsonObject {
                // Private iCal (ICS) links of online calendars (Google,
                // Outlook, Apple); .ics files in ~/.config/someshell/calendar
                // are read as well
                property var feeds: []
                property string weekStart: "sunday"  // sunday or monday
            }

            property JsonObject nightLight: JsonObject {
                property bool auto: true          // on between `from` and `to`
                property string from: "20:00"
                property string to: "07:00"
                // From sunset to sunrise instead, near `city` (a time zone's
                // name, "Asia/Bangkok"; empty = this machine's)
                property bool sun: false
                property string city: ""
                property int temperature: 4200    // kelvin; lower is warmer
            }
        }
    }
}
