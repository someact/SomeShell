import QtQuick

// The crosshair: a cross, a cross with a gap, a dot or a ring, each with a
// thin dark edge so it shows on any picture. Whole pixels, and an odd size, so
// one pixel is the middle.
Item {
    id: root

    property string shape: "cross"      // cross, gap, dot, ring
    property color ink: "white"
    property real k: 1
    readonly property int arm: Math.round(9 * k)
    readonly property int gap: shape === "gap" ? Math.round(4 * k) : 0

    width: 2 * arm + 3
    height: width

    component Bar: Rectangle {
        color: root.ink
        border.width: 0
        Rectangle {
            z: -1
            anchors.fill: parent
            anchors.margins: -1
            color: Qt.rgba(0, 0, 0, 0.6)
        }
    }
    Repeater {
        model: root.shape === "cross" || root.shape === "gap" ? 4 : 0
        // Right, down, left, up from the middle pixel
        Item {
            required property int index
            anchors.fill: parent
            rotation: index * 90
            Bar {
                x: root.arm + 1 + root.gap
                y: root.arm + 1
                width: root.arm + 1 - root.gap
                height: 1
            }
        }
    }
    Rectangle {
        visible: root.shape === "dot"
        anchors.centerIn: parent
        width: 2 * Math.round(2 * root.k) + 1
        height: width
        radius: width / 2
        color: root.ink
        border.width: 1
        border.color: Qt.rgba(0, 0, 0, 0.6)
    }
    Rectangle {
        visible: root.shape === "ring"
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: 3
        border.color: Qt.rgba(0, 0, 0, 0.6)
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: root.ink
        }
    }
}
