import QtQuick
import KVJ

// A soft glow along the inside of its parent's edge, breathing: a band of
// colour at the edge fading to nothing inwards, so it never reads as one more
// line beside a frame's white one. Laid over a layer or a sticker not on the
// air yet (确认后上屏, before ✓).
Item {
    id: glow
    property color color: Theme.danger
    // How far in it reaches, at most a quarter of the shorter side.
    property real reach: 14
    readonly property real band: Math.max(2, Math.min(reach, width / 4, height / 4))
    anchors.fill: parent

    Rectangle {
        width: parent.width
        height: glow.band
        gradient: Gradient {
            GradientStop { position: 0; color: glow.color }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Rectangle {
        y: parent.height - height
        width: parent.width
        height: glow.band
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: glow.color }
        }
    }
    Rectangle {
        width: glow.band
        height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: glow.color }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Rectangle {
        x: parent.width - width
        width: glow.band
        height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: glow.color }
        }
    }

    SequentialAnimation on opacity {
        running: glow.visible
        loops: Animation.Infinite
        NumberAnimation { from: 0.9; to: 0.3; duration: 600; easing.type: Easing.InOutSine }
        NumberAnimation { from: 0.3; to: 0.9; duration: 600; easing.type: Easing.InOutSine }
    }
}
