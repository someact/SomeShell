import QtQuick
import qs.core
import qs.components
import qs.services

// Presets: a card per saved look (its thumbnail and name). A click applies
// it; on hover, rename and delete (delete asks with a second click).
Item {
    id: root
    property string tab
    property string renaming: ""
    property string deleting: ""

    Component.onCompleted: Presets.refresh()

    ListView {
        id: list
        anchors.fill: parent
        orientation: ListView.Horizontal
        spacing: 14
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: Presets.list
        WheelHandler {
            onWheel: event => list.flick(event.angleDelta.y * 8, 0)
        }

        delegate: Item {
            id: card
            required property var modelData
            readonly property bool current: modelData.name === Desktop.preset
            readonly property bool naming: root.renaming === modelData.slug
            readonly property bool asking: root.deleting === modelData.slug
            width: 220
            height: list.height

            // (a handler: the buttons on the card do not end the hover)
            HoverHandler { id: hover }

            Tap {
                id: face
                anchors.fill: parent
                radius: 18
                outlined: true
                highlighted: card.current || hover.hovered
                onClicked: {
                    if (card.asking)
                        root.deleting = "";
                    else if (!card.naming) {
                        Editor.record();
                        Presets.apply(card.modelData.slug);
                    }
                }

                Rectangle {
                    id: shot
                    x: 10
                    y: 10
                    width: parent.width - 20
                    height: width * 10 / 16
                    radius: 10
                    color: Theme.ink.raised
                    clip: true
                    Image {
                        anchors.fill: parent
                        source: card.modelData.thumb ? "file://" + card.modelData.thumb : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                    }
                }
                Txt {
                    visible: !card.naming
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: tools.visible ? tools.width + 12 : 14
                    anchors.top: shot.bottom
                    anchors.topMargin: 10
                    text: card.modelData.name
                    face: Theme.font.bold
                    color: face.fg
                }
                Txt {
                    visible: card.current
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 10
                    text: "In use"
                    caps: true
                    color: face.pressed ? face.fg : Theme.ink.accent
                }
            }

            // Beside the card's own Tap, not in it: a Tap takes every click
            // over what it holds
            Field {
                visible: card.naming
                x: 10
                y: shot.y + shot.height + 6
                width: parent.width - 20
                text: card.modelData.name
                onVisibleChanged: if (visible) focusField()
                Keys.onEscapePressed: root.renaming = ""
                onAccepted: t => {
                    if (t.trim() && t.trim() !== card.modelData.name)
                        Presets.rename(card.modelData.slug, t.trim());
                    root.renaming = "";
                }
            }
            Row {
                id: tools
                // A finger does not hover: always there for it
                visible: !card.naming && (hover.hovered || card.asking || Touch.touchMode)
                x: parent.width - width - 8
                y: shot.y + shot.height + 4
                Tap {
                    width: 30
                    height: 30
                    radius: 15
                    onClicked: {
                        root.deleting = "";
                        root.renaming = card.modelData.slug;
                    }
                    Icon { anchors.centerIn: parent; name: "edit"; size: 17; color: parent.fg }
                }
                Tap {
                    id: bin
                    width: card.asking ? 74 : 30
                    height: 30
                    radius: 15
                    active: card.asking
                    onClicked: {
                        if (card.asking) {
                            Presets.remove(card.modelData.slug);
                            root.deleting = "";
                        } else {
                            root.deleting = card.modelData.slug;
                        }
                    }
                    Row {
                        anchors.centerIn: parent
                        spacing: 4
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "delete"; size: 17; color: bin.fg }
                        Txt { visible: card.asking; anchors.verticalCenter: parent.verticalCenter; text: "Sure?"; caps: true; color: bin.fg }
                    }
                }
            }
        }

        footer: Item {
            visible: Presets.list.length === 0
            width: visible ? list.width : 0
            height: list.height
            Txt {
                anchors.centerIn: parent
                text: "No presets yet: Save as new keeps this look"
                caps: true
                color: Theme.ink.mute
            }
        }
    }
}
