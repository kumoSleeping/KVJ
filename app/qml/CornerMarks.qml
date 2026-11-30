import QtQuick
import QtQuick.Shapes

// Where a layer is, told by its four corners only: a short rounded L at each,
// a little outside it so they wrap the picture, never a line all round. A
// faint dark stroke under the light one keeps them seen on any picture.
Item {
    id: marks
    // How long each arm is at most (shorter on a small layer), how thick,
    // how far outside the layer, and the ink.
    property real reach: 16
    property real weight: 2.5
    property real outset: 3
    property color ink: "#ffffff"
    property real halo: 0.45
    readonly property real arm: Math.max(4, Math.min(reach, width / 3, height / 3))
    readonly property real bend: Math.min(5, arm / 2)
    anchors.fill: parent

    Repeater {
        // Each corner: where it is (0 or 1 of the width and height).
        model: [[0, 0], [1, 0], [0, 1], [1, 1]]
        Shape {
            id: corner
            required property var modelData
            // Its arms go towards the layer's inside.
            readonly property real sx: modelData[0] === 0 ? 1 : -1
            readonly property real sy: modelData[1] === 0 ? 1 : -1
            readonly property real cx: modelData[0] * marks.width - sx * marks.outset
            readonly property real cy: modelData[1] * marks.height - sy * marks.outset
            readonly property int turn: sx * sy > 0 ? PathArc.Clockwise : PathArc.Counterclockwise
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Qt.rgba(0, 0, 0, marks.halo)
                strokeWidth: marks.weight + 2
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                startX: corner.cx
                startY: corner.cy + corner.sy * marks.arm
                PathLine { x: corner.cx; y: corner.cy + corner.sy * marks.bend }
                PathArc {
                    x: corner.cx + corner.sx * marks.bend
                    y: corner.cy
                    radiusX: marks.bend
                    radiusY: marks.bend
                    direction: corner.turn
                }
                PathLine { x: corner.cx + corner.sx * marks.arm; y: corner.cy }
            }
            ShapePath {
                strokeColor: marks.ink
                strokeWidth: marks.weight
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                startX: corner.cx
                startY: corner.cy + corner.sy * marks.arm
                PathLine { x: corner.cx; y: corner.cy + corner.sy * marks.bend }
                PathArc {
                    x: corner.cx + corner.sx * marks.bend
                    y: corner.cy
                    radiusX: marks.bend
                    radiusY: marks.bend
                    direction: corner.turn
                }
                PathLine { x: corner.cx + corner.sx * marks.arm; y: corner.cy }
            }
        }
    }
}
