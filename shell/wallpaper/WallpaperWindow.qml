import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.core
import qs.services
import "../widgets"

// The wallpaper on one monitor, with its desktop widgets on top. Decoded at
// the monitor's size (sourceSize), so a big image does not stay in memory at
// full size. A new wallpaper fades in over the old one.
PanelWindow {
    id: win

    required property ShellScreen modelData
    screen: modelData
    // A monitor that goes off takes its screen away before the window
    readonly property string output: modelData?.name ?? ""
    readonly property size area: Qt.size(modelData?.width ?? 0, modelData?.height ?? 0)
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    // Always transparent so Qt Wayland allocates an ARGB surface from start;
    // the black backdrop lives in a child Rectangle hidden while somewall runs.
    color: "transparent"

    WlrLayershell.namespace: "someshell:wallpaper"
    // somewall draws this monitor's wallpaper on the Background layer: this
    // window moves above it and draws nothing but widgets
    readonly property bool live: Wallpaper.liveOn(output)
    WlrLayershell.layer: live ? WlrLayer.Bottom : WlrLayer.Background

    Rectangle {
        anchors.fill: parent
        color: "black"
        visible: !win.live
    }

    // Two images: `a` lies on top of `b`. A new wallpaper loads into the hidden
    // one; once it is decoded, `a` fades in or out to reveal it.
    property bool showA: true
    readonly property string still: Wallpaper.stillFor(output)
    // The picture's fit (its own setting)
    readonly property int fill: WallSettings.fillFor(Wallpaper.pathFor(output))
    readonly property string source: Paths.url(still)
    onSourceChanged: {
        const hidden = showA ? b : a;
        // Back to the picture the hidden image already holds (A → B → A):
        // its source does not change, so no Ready comes; show it at once
        if (hidden.source == source && hidden.status === Image.Ready)
            showA = !showA;
        else
            hidden.source = source;
    }
    Component.onCompleted: a.source = source
    // The picture before is let go once the fade is over: decoded, it is as big
    // as the screen. (The shown one stays under a live wallpaper, which would
    // else leave black behind when it ends.)
    onShowAChanged: drop.restart()
    Timer {
        id: drop
        interval: 600
        onTriggered: {
            const hidden = win.showA ? b : a;
            if (hidden.source != win.source)
                hidden.source = "";
        }
    }

    // A right click or a long press on the empty desktop opens edit mode
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        pressAndHoldInterval: 700
        // A web wallpaper under this window gets the left button too
        property bool told: false
        function tell(x, y, down) {
            if (down || told)
                Wallpaper.button(win.output, x, y, down);
            told = down;
        }
        onPressed: mouse => { if (mouse.button === Qt.LeftButton && win.live) tell(mouse.x, mouse.y, true); }
        onReleased: mouse => { if (mouse.button === Qt.LeftButton) tell(mouse.x, mouse.y, false); }
        onCanceled: tell(mouseX, mouseY, false)
        onClicked: mouse => { if (mouse.button === Qt.RightButton) Ui.edit(); }
        onPressAndHold: Ui.edit()
    }

    Image {
        id: b
        visible: !win.live
        anchors.fill: parent
        fillMode: win.fill
        sourceSize: win.area
        asynchronous: true
        cache: false
        onStatusChanged: if (status === Image.Ready && source == win.source) win.showA = false
    }
    Image {
        id: a
        visible: !win.live
        anchors.fill: parent
        fillMode: win.fill
        sourceSize: win.area
        asynchronous: true
        cache: false
        opacity: win.showA ? 1 : 0
        onStatusChanged: if (status === Image.Ready && source == win.source) win.showA = true
        Behavior on opacity {
            NumberAnimation { duration: 400 }
        }
    }

    // Desktop widgets: drawn here (no extra full-screen surface), unloaded
    // while a game or a fullscreen window is on this monitor
    readonly property bool covered: GameMode.active
        || Ui.fullscreenOn(Hyprland.monitors.values.find(m => m.name === win.output)?.activeWorkspace)
    Loader {
        active: Desktop.widgets.length > 0 && !win.covered
        sourceComponent: WidgetLayer {
            screen: win.modelData
        }
    }
}
