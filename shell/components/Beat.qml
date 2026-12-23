import QtQuick

// A slow clock for small endless motion (the level meter, a blinking dot):
// 15 steps a second. An endless NumberAnimation repaints at the screen's rate,
// and with music playing that kept a third of a core busy on the tablet.
//   Beat { id: beat; running: ... }   then use beat.wave(period)
Timer {
    id: root
    property real ms: 0
    interval: 66
    repeat: true
    onTriggered: ms += interval

    // 0 → 1 → 0 once per `period` ms, eased like a sine
    function wave(period) {
        return 0.5 - 0.5 * Math.cos(ms / period * 2 * Math.PI);
    }
}
