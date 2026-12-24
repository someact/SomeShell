pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.core

// Night light through hyprsunset (Hyprland's own). On while `on`, or while
// the schedule says so when `auto` is set (shell.json nightLight): between
// `from` and `to`, or with `sun` from sunset to sunrise in `city`. The
// schedule is checked once a minute with the clock, nothing else polls.
Singleton {
    id: root

    property bool manual: false
    readonly property bool scheduled: Config.nightLight.auto && inWindow(Clock.time)
    readonly property bool on: manual || scheduled || preview > 0
    // The settings slider while it is dragged shows its warmth (0: none)
    property int preview: 0
    readonly property int temperature: preview || Config.nightLight.temperature

    // Today's hours: the sun's, else the fixed ones
    readonly property bool sunny: Config.nightLight.sun && sun !== null
    readonly property string from: sunny ? sun.set : Config.nightLight.from
    readonly property string to: sunny ? sun.rise : Config.nightLight.to

    function inWindow(t) {
        return from <= to ? (t >= from && t < to) : (t >= from || t < to);
    }

    function toggle() {
        // Turning it off during the scheduled window turns the schedule off too
        // (`on` changes with it: remember how it was)
        const was = on;
        if (scheduled)
            Config.nightLight.auto = false;
        manual = !was;
    }

    // hyprsunset runs only while the night light is on
    Process {
        id: sunset
        running: root.on
        command: ["hyprsunset", "-t", String(root.temperature)]
    }
    onTemperatureChanged: if (on) send.start()
    // A drag sends the warmth at most this often
    Timer {
        id: send
        interval: 60
        onTriggered: Quickshell.execDetached(["hyprctl", "hyprsunset", "temperature", String(root.temperature)])
    }

    // ── The sun ──
    // Cities come from the system's time zone table (no network): every zone
    // names one with its place. Empty `city` = this machine's time zone.
    property var cities: []             // { zone, name, lat, lon }
    property string zone: ""            // this machine's
    readonly property string city: Config.nightLight.city || zone
    readonly property var place: cities.find(c => c.zone === city) ?? null
    property bool citiesWanted: false   // the settings page lists them
    FileView {
        path: Config.nightLight.sun || root.citiesWanted ? "/usr/share/zoneinfo/zone.tab" : ""
        onLoaded: {
            const out = [];
            for (const line of text().split("\n")) {
                const c = line.split("\t");
                if (line.startsWith("#") || c.length < 3)
                    continue;
                // +1345+10031: degrees and minutes, sometimes seconds
                const m = /^([+-])(\d{2})(\d{2})(\d{2})?([+-])(\d{3})(\d{2})(\d{2})?$/.exec(c[1]);
                if (!m)
                    continue;
                const deg = (sign, d, min, s) => (sign === "-" ? -1 : 1) * (Number(d) + Number(min) / 60 + Number(s || 0) / 3600);
                out.push({ zone: c[2], name: c[2].split("/").pop().replace(/_/g, " "), country: c[0], lat: deg(m[1], m[2], m[3], m[4]), lon: deg(m[5], m[6], m[7], m[8]) });
            }
            root.cities = out.sort((a, b) => a.name < b.name ? -1 : 1);
        }
    }
    Process {
        running: Config.nightLight.sun || root.citiesWanted
        command: ["readlink", "-f", "/etc/localtime"]
        stdout: StdioCollector {
            onStreamFinished: root.zone = text.trim().replace(/^.*\/zoneinfo\//, "")
        }
    }
    // Today's sunrise and sunset there, as this machine's clock shows them;
    // null without a place, or where the sun does not rise or set today
    readonly property string today: Qt.formatDate(Clock.now, "yyyy-MM-dd")
    readonly property var sun: place ? sunTimes(place.lat, place.lon, today) : null
    function sunTimes(lat, lon, day) {
        const rad = Math.PI / 180;
        const noon = new Date(day + "T12:00:00");
        const n = Math.round(noon.getTime() / 86400000 + 2440587.5 - 2451545.0009 + lon / 360);
        const j = n + 0.0009 - lon / 360;                                  // solar noon, days since 2000
        const m = ((357.5291 + 0.98560028 * j) % 360 + 360) % 360;          // the sun's mean anomaly
        const c = 1.9148 * Math.sin(m * rad) + 0.02 * Math.sin(2 * m * rad) + 0.0003 * Math.sin(3 * m * rad);
        const l = (m + c + 180 + 102.9372) % 360;                           // where it is in its year
        const transit = j + 0.0053 * Math.sin(m * rad) - 0.0069 * Math.sin(2 * l * rad);
        const tilt = Math.asin(Math.sin(l * rad) * Math.sin(23.4397 * rad));
        const w = (Math.sin(-0.833 * rad) - Math.sin(lat * rad) * Math.sin(tilt)) / (Math.cos(lat * rad) * Math.cos(tilt));
        if (Math.abs(w) > 1)
            return null;
        const half = Math.acos(w) / rad / 360;
        const clock = d => Qt.formatTime(new Date((d + 2451545 - 2440587.5) * 86400000), "HH:mm");
        return { rise: clock(transit - half), set: clock(transit + half) };
    }
}
