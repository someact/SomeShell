import QtQuick
import qs.core
import qs.services

// A one-line text field on the island. Enter calls `accepted`.
//   Field { placeholder: "Password"; secret: true; onAccepted: ... }
Rectangle {
    id: root

    property alias text: input.text
    property string placeholder
    property bool secret: false
    signal accepted(string text)
    // Typed by the user (not set from code)
    signal edited(string text)

    function focusField() { input.forceActiveFocus(); }
    // A hidden field would keep the keyboard
    onVisibleChanged: if (!visible) input.focus = false

    // Keyboard (Open.qml): Enter on the marked field starts typing in it
    readonly property bool kbNav: enabled
    readonly property bool kbField: true
    function kbClick() { focusField(); }

    implicitWidth: 220
    implicitHeight: 34
    radius: 10
    color: "transparent"
    border.width: 1
    border.color: input.activeFocus ? Theme.ink.accent : Theme.ink.line

    KeyRing {
        target: root
        radiusOf: root.radius
    }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.ink.fg
        selectionColor: Theme.ink.accent
        selectedTextColor: Theme.ink.onAccent
        font.family: Theme.font.family
        font.styleName: Theme.font.regular
        font.pixelSize: Theme.font.small
        echoMode: root.secret ? TextInput.Password : TextInput.Normal
        clip: true
        // A finger that focuses it brings up the on-screen keys
        onActiveFocusChanged: if (activeFocus && Touch.touchMode && !Touch.hasKeyboard) Ui.oskForField()
        onAccepted: root.accepted(text)
        onTextEdited: root.edited(text)
        Keys.onEscapePressed: event => { event.accepted = false; }

        Txt {
            visible: input.text === ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.placeholder
            size: Theme.font.small
            color: Theme.ink.mute
        }
    }
}
