import QtQuick
import Quickshell
import Quickshell.Io
import qs.core
import qs.components
import qs.services

// Settings 05 Night light: when it comes on (fixed hours, or with the sun in a
// city) and how warm it is, shown on the screen while the slider moves.
Flickable {
    id: root

    readonly property var c: Theme.paper
    readonly property string when: !Config.nightLight.auto ? "off" : Config.nightLight.sun ? "sun" : "hours"
    readonly property var halves: {
        const out = [];
        for (let i = 0; i < 48; i++)
            out.push(String(i >> 1).padStart(2, "0") + (i % 2 ? ":30" : ":00"));
        return out;
    }
    // A time set by hand in shell.json stays in the list
    function times(now) { return halves.includes(now) ? halves : halves.concat([now]).sort(); }

    contentHeight: col.implicitHeight + 40
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    acceptedButtons: Qt.NoButton
    Component.onCompleted: NightLight.citiesWanted = true
    Component.onDestruction: {
        NightLight.citiesWanted = false;
        NightLight.preview = 0;
    }

    Column {
        id: col
        width: root.width

        SetSection { text: "Now" }
        SetRow {
            label: "Night light"
            hint: NightLight.on ? "On, " + NightLight.temperature + " K" : root.when === "off" ? "Off" : "Off until " + NightLight.from
            Switch {
                checked: NightLight.manual || NightLight.scheduled
                onToggled: NightLight.toggle()
            }
        }
        SetRow {
            label: "Warmth"
            hint: "Lower is warmer. The screen shows it while you drag."
            SetSlider {
                id: warmth
                from: 2500
                to: 6500
                step: 100
                value: Config.nightLight.temperature
                format: v => Math.round(v) + " K"
                onShownChanged: if (dragging) NightLight.preview = shown
                onChanged: v => {
                    NightLight.preview = v;
                    Config.nightLight.temperature = v;
                    rest.restart();
                }
                onDraggingChanged: if (!dragging) rest.restart()
            }
            Timer {
                id: rest
                interval: 1500
                onTriggered: if (!warmth.dragging) NightLight.preview = 0
            }
        }

        SetSection { text: "Schedule" }
        SetRow {
            label: "Turn on by itself"
            IconChoice {
                options: [
                    { value: "off", icon: "block", label: "Never" },
                    { value: "hours", icon: "schedule", label: "At set hours" },
                    { value: "sun", icon: "wb_twilight", label: "Sunset to sunrise" }
                ]
                value: root.when
                onPicked: v => {
                    Config.nightLight.auto = v !== "off";
                    if (v !== "off")
                        Config.nightLight.sun = v === "sun";
                }
            }
        }
        SetRow {
            visible: root.when === "hours"
            label: "Hours"
            Row {
                spacing: 10
                Select {
                    width: 120
                    options: root.times(Config.nightLight.from)
                    value: Config.nightLight.from
                    onPicked: v => Config.nightLight.from = v
                }
                Txt { anchors.verticalCenter: parent.verticalCenter; text: "to"; color: root.c.mute }
                Select {
                    width: 120
                    options: root.times(Config.nightLight.to)
                    value: Config.nightLight.to
                    onPicked: v => Config.nightLight.to = v
                }
            }
        }
        SetRow {
            visible: root.when === "sun"
            label: "Near"
            hint: NightLight.sun ? "Today " + NightLight.sun.set + " to " + NightLight.sun.rise
                : NightLight.place ? "The sun does not set there today: " + Config.nightLight.from + " to " + Config.nightLight.to
                : NightLight.cities.length ? "Choose a city" : ""
            Select {
                width: 260
                options: NightLight.cities.map(c => ({ value: c.zone, label: c.name + " · " + c.country }))
                value: NightLight.city
                onPicked: v => Config.nightLight.city = v
            }
        }
    }
}
