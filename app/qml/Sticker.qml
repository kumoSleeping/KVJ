import QtQuick
import QtQuick.Window
import KVJ

// One sticker: an image (animated when it is a GIF or WebP within limits,
// Motion.plays) or words, centred at (px, py) of `area`, `size` of its height
// tall and turned by `angle` degrees. The preview loads it small.
Item {
    id: root

    property string kind: "image"
    property string source: ""
    property string text: ""
    property real px: 0.5
    property real py: 0.5
    property real size: 0.3
    property real angle: 0
    property Item area
    property bool lite: false
    readonly property real tall: size * (area ? area.height : 0)
    readonly property bool words: kind === "text"
    // (Still until the file is read: Motion.revision then says to ask again.)
    readonly property bool moving: !words && Motion.revision >= 0 && Motion.plays(source)
    readonly property Item shown: words ? label : moving ? motion : still

    width: shown.implicitHeight > 0 && !words ? tall * shown.implicitWidth / shown.implicitHeight : words ? label.implicitWidth : tall
    height: tall
    x: px * (area ? area.width : 0) - width / 2
    y: py * (area ? area.height : 0) - height / 2
    rotation: angle
    readonly property int previewRows: {
        const need = Math.ceil(tall * Math.max(1, Screen.devicePixelRatio))
        return need <= 256 ? 256 : need <= 512 ? 512 : need <= 1024 ? 1024 : 1440
    }

    Image {
        id: still
        anchors.fill: parent
        visible: !root.words && !root.moving
        source: visible ? root.source : ""
        // The preview's as sharp as it is drawn on this screen, in steps (no
        // decoding again at every size while it is sized); the projection's
        // large.
        sourceSize.height: root.lite ? root.previewRows : 1440
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
    }
    // GIFs play in the preview too, so what is posted is seen moving. Each
    // frame is decoded when due, never all kept: a long 1080p GIF cached whole
    // takes gigabytes, once for the projection and once for the preview.
    AnimatedImage {
        id: motion
        anchors.fill: parent
        visible: root.moving
        cache: false
        source: visible ? root.source : ""
        fillMode: Image.PreserveAspectFit
        smooth: true
        // Round and round, whatever loop count the file gives: a GIF without
        // one plays once and would stand on its last frame; and when it is
        // loaded again (hidden, shown). Started a moment later, never from
        // inside the stop (a broken file stops again).
        onPlayingChanged: if (!playing) again.restart()
        onStatusChanged: if (status === AnimatedImage.Ready) again.restart()
        Timer {
            id: again
            interval: 50
            onTriggered: if (!motion.playing && motion.visible && motion.status === AnimatedImage.Ready && motion.frameCount > 1) motion.playing = true
        }
    }
    Text {
        id: label
        anchors.centerIn: parent
        visible: root.words
        text: root.words ? root.text : ""
        color: "white"
        font.pixelSize: Math.max(1, root.tall * 0.8)
        font.weight: Font.Bold
        style: Text.Outline
        styleColor: "#aa000000"
    }

    // Posted ones pop in on the projection.
    NumberAnimation on scale {
        running: !root.lite
        from: 0.6
        to: 1
        duration: 260
        easing.type: Easing.OutBack
    }
}
