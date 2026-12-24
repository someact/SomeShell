import QtQuick
import qs.core

// A line of text in the settings window. `accepted` on Enter, and when the
// field is left with something else in it.
//   SetField { width: 280; text: Config.share.folder; placeholder: "~/Downloads"; onAccepted: t => ... }
Rectangle {
    id: root

    property string text
    property string placeholder
    property bool secret: false
    property bool enabled: true
    readonly property var c: Theme.paper
    signal accepted(string text)

    implicitWidth: 280
    implicitHeight: 38
    radius: 12
    opacity: enabled ? 1 : 0.4
    color: "transparent"
    border.width: 1
    border.color: input.activeFocus ? c.fg : c.line
    onTextChanged: if (!input.activeFocus) input.text = text

    function done() {
        if (input.text !== text)
            accepted(input.text.trim());
    }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        enabled: root.enabled
        activeFocusOnTab: true
        verticalAlignment: TextInput.AlignVCenter
        color: root.c.fg
        selectionColor: root.c.fg
        selectedTextColor: root.c.bg
        font.family: Theme.font.family
        font.styleName: Theme.font.regular
        font.pixelSize: Theme.font.body
        echoMode: root.secret && !activeFocus ? TextInput.Password : TextInput.Normal
        clip: true
        Component.onCompleted: text = root.text
        onAccepted: root.done()
        onActiveFocusChanged: if (!activeFocus) root.done()
        Txt {
            visible: input.text === ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.placeholder
            color: root.c.mute
        }
    }
}
