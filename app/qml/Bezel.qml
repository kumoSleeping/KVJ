import QtQuick

// A key's frame with some body, the one every framed key and group of keys
// is drawn in: its face a touch lighter at the top, its edge lit along the
// top and shaded along the foot; pressed, it sinks (the light below).
// `on`: inked, as a primary key or the one chosen.
Item {
    id: bz
    property bool down: false
    property bool hovered: false
    property bool on: false
    property real radius: Theme.radius
    readonly property bool dark: Theme.dark

    readonly property color faceTop: on ? (dark ? "#ffffff" : "#3a3a3e")
                                    : dark ? (hovered ? "#252c36" : "#1c222b") : (hovered ? "#ffffff" : "#ffffff")
    readonly property color faceFoot: on ? (dark ? "#d4d9df" : "#1c1c1e")
                                     : dark ? (hovered ? "#1a2028" : "#12171e") : (hovered ? "#f2f2f5" : "#ececf0")
    readonly property color edgeLit: on ? (dark ? "#ffffff" : "#5a5a60") : dark ? "#3d4652" : "#e4e4e9"
    readonly property color edgeShade: on ? (dark ? "#8b939c" : "#000000") : dark ? "#07090d" : "#bcbcc6"

    // The edge.
    Rectangle {
        anchors.fill: parent
        radius: bz.radius
        gradient: Gradient {
            GradientStop { position: 0; color: bz.down ? bz.edgeShade : bz.edgeLit }
            GradientStop { position: 1; color: bz.down ? bz.edgeLit : bz.edgeShade }
        }
    }
    // The face.
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, bz.radius - 1)
        gradient: Gradient {
            GradientStop { position: 0; color: bz.down ? bz.faceFoot : bz.faceTop }
            GradientStop { position: 1; color: bz.down ? Qt.darker(bz.faceFoot, 1.06) : bz.faceFoot }
        }
    }
}
