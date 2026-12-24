import QtQuick
import QtQuick.Shapes
import qs.core

// The curve where a tab meets the screen's top edge, on the tab's left (or
// `flip`ped, right) side. Set its place from the tab: x: -size, or the tab's width.
//   Ear { x: -size }    Ear { flip: true; x: tab.width }
Shape {
    id: root

    property bool flip: false
    property color color: Theme.ink.bg
    property real size: Theme.shape.ear
    readonly property real e: size

    // 1 px wider, under the tab: two shapes meeting edge to edge leave an
    // antialiased seam the wallpaper shows through
    width: e + 1
    height: e
    preferredRendererType: Shape.CurveRenderer
    transform: Scale { xScale: root.flip ? -1 : 1; origin.x: root.e / 2 }
    ShapePath {
        fillColor: root.color
        strokeWidth: -1
        startX: 0; startY: 0
        PathLine { x: root.e + 1; y: 0 }
        PathLine { x: root.e + 1; y: root.e }
        PathLine { x: root.e; y: root.e }
        // Quarter circle centred on the ear's bottom-left corner: the tab
        // side flows into the screen edge
        PathCubic { x: 0; y: 0; control1X: root.e; control1Y: root.e * 0.4477; control2X: root.e * 0.5523; control2Y: 0 }
    }
}
