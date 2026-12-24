import QtQuick
import qs.core

// One line of lyrics that changes with the song: the old line fades out and
// the new one in. Wraps to `rows` lines.
//   LyricLine { width: 400; line: Lyrics.line; size: 24 }
Item {
    id: root

    property string line
    property real size: Theme.font.title
    property string face: Theme.font.medium
    property color color: Theme.ink.fg
    property int align: Text.AlignLeft
    property int rows: 2
    property bool tight: false
    // Lines sit on the bottom of the item instead of its top
    property bool fromBottom: false

    implicitHeight: label.implicitHeight

    onLineChanged: turn.restart()
    SequentialAnimation {
        id: turn
        NumberAnimation { target: label; property: "opacity"; to: 0; duration: Motion.quick }
        ScriptAction { script: label.text = root.line }
        NumberAnimation { target: label; property: "opacity"; to: 1; duration: Motion.fast }
    }

    Txt {
        id: label
        width: root.width
        y: root.fromBottom ? root.height - implicitHeight : 0
        size: root.size
        face: root.face
        color: root.color
        horizontalAlignment: root.align
        wrapMode: Text.Wrap
        maximumLineCount: root.rows
        lineHeight: root.tight ? 0.9 : 1.1
        Component.onCompleted: label.text = root.line
    }
}
