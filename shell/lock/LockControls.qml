import QtQuick
import qs.core
import qs.components
import qs.services

// The lock page's buttons: the on-screen keys (with a touch screen) and
// power, whose row (Sleep, Restart, Android, Shut down) opens to its left.
Row {
    id: root

    required property var page
    property real u: page.u

    spacing: 0.8 * u

    Repeater {
        model: root.page.powerOpen ? root.page.powerActions : []
        PowerPill {
            required property var modelData
            anchors.verticalCenter: parent.verticalCenter
            u: root.u
            label: modelData.name
            onClicked: root.page.runPower(modelData)
        }
    }
    LockButton {
        visible: Touch.hasTouch
        anchors.verticalCenter: parent.verticalCenter
        u: root.u
        icon: "keyboard"
        on: root.page.keysShown
        onClicked: {
            root.page.keysShown = !root.page.keysShown;
            root.page.forceActiveFocus();
        }
    }
    LockButton {
        anchors.verticalCenter: parent.verticalCenter
        u: root.u
        icon: root.page.powerOpen ? "close" : "power_settings_new"
        onClicked: {
            root.page.powerOpen = !root.page.powerOpen;
            root.page.powerNote = "";
            root.page.forceActiveFocus();
        }
    }
}
