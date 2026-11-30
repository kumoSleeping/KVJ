import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Controls.impl
import QtQuick.Shapes
import KVJ

// One entry on a timeline row: its tempo a block a section with its BPM, its
// frames (upright strips of each frame's middle) over its sound's waveform
// (KDJ's whole-track preview, the part played dimmed), a line down through
// both where the tempo changes, and its name. `view` is its row (TrackRow:
// its pps, viewLeft, emptyClip and tempoColor); `clip` is { entry, n, start,
// length } in seconds along the row.
Item {
    id: piece
    property var view
    property var clip
    property real stripWidth
    property int tempoHeight: 18
    property int filmHeight: 64
    property int waveHeight: 42
    property string playingId
    property real position
    // Dimmed: entries that are off, and silent ones.
    property bool dimOff
    property bool dimSilent
    property bool numbered
    property bool small
    readonly property var modelData: clip || view.emptyClip
    readonly property var entry: modelData.entry
    readonly property real cx: (modelData.start - view.viewLeft) * view.pps
    readonly property real cw: modelData.length * view.pps
    readonly property bool playing: entry.id === playingId
    // Its file being analysed (自动分析): how far ({fraction}, queued when
    // it waits its turn), else null.
    readonly property var job: {
        const a = Engine.analysis || {}
        const path = entry.path
        if (!path || entry.silent)
            return null
        for (const f of (a.files || []))
            if (f.path === path)
                return { fraction: f.fraction || 0, queued: false }
        return (a.queued || []).indexOf(path) >= 0 ? { fraction: 0, queued: true } : null
    }
    x: Math.max(0, cx)
    width: Math.max(0, Math.min(cx + cw, stripWidth) - x)
    height: tempoHeight + filmHeight + 1 + waveHeight
    visible: width > 0

    Rectangle {
        anchors.fill: parent
        color: Theme.inset
    }
    // The entry's tempo, a block a section; its label stays
    // in view while any of the block is.
    Item {
        id: tempoLane
        width: parent.width
        height: piece.tempoHeight
        Repeater {
            model: wave.tempo
            Item {
                required property var modelData
                readonly property bool beat: modelData.bpm !== null && modelData.bpm !== undefined
                x: (modelData.start - wave.from) * piece.view.pps
                width: (modelData.end - modelData.start) * piece.view.pps
                height: tempoLane.height
                visible: x + width > 0 && x < tempoLane.width
                Rectangle {
                    anchors.fill: parent
                    anchors.topMargin: 2
                    anchors.bottomMargin: 2
                    anchors.leftMargin: 1
                    anchors.rightMargin: 1
                    radius: 3
                    color: piece.view.tempoColor(parent.modelData.bpm)
                    // A tempo its beats hardly fit is told with less ink.
                    opacity: !parent.beat || parent.modelData.confidence >= 0.15 ? 1 : 0.6
                }
                Text {
                    id: bpmLabel
                    readonly property string full: parent.beat ? Math.round(parent.modelData.bpm) + " BPM" : "无拍"
                    readonly property string brief: parent.beat ? "" + Math.round(parent.modelData.bpm) : ""
                    text: parent.width >= fullMetrics.width + 12 ? full : parent.width >= briefMetrics.width + 8 ? brief : ""
                    x: Math.max(5, Math.min(-parent.x + 5, parent.width - implicitWidth - 5))
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                    color: parent.beat ? Theme.text : Theme.faint
                    TextMetrics { id: fullMetrics; font: bpmLabel.font; text: bpmLabel.full }
                    TextMetrics { id: briefMetrics; font: bpmLabel.font; text: bpmLabel.brief }
                }
            }
        }
        Text {
            visible: wave.findingTempo && wave.tempo.length === 0 && piece.width > 120
            x: Math.max(6, -piece.cx + 6)
            anchors.verticalCenter: parent.verticalCenter
            text: wave.analysing || piece.job ? "" : "分析速度…"
            font.pixelSize: 10
            color: Theme.faint
        }
    }
    FilmStrip {
        y: piece.tempoHeight
        width: parent.width
        height: piece.filmHeight
        // Upright strips of each frame's middle: enough to
        // know the picture, and many more of them.
        cellAspect: 0.5
        visible: piece.entry.video
        source: visible ? piece.entry.path : ""
        duration: piece.entry.duration
        from: (piece.x - piece.cx) / piece.view.pps
        pxPerSec: piece.view.pps
        gap: Theme.inset
    }
    WaveStrip {
        id: wave
        y: piece.tempoHeight + piece.filmHeight + 1
        width: parent.width
        height: piece.waveHeight
        // A silent entry has no waveform and no tempo to find.
        source: piece.entry.silent ? "" : piece.entry.path
        from: (piece.x - piece.cx) / piece.view.pps
        pxPerSec: piece.view.pps
        background: Theme.inset
        // What has played of the entry on the screen, dimmed as in KDJ.
        Rectangle {
            visible: piece.playing
            width: Math.max(0, Math.min(parent.width, (piece.position - wave.from) * piece.view.pps))
            height: parent.height
            color: Theme.dark ? "#8c000000" : "#7dffffff"
        }
        Text {
            visible: wave.analysing && !piece.job && piece.width > 120
            anchors.centerIn: parent
            text: "分析波形…"
            font.pixelSize: 11
            color: Theme.faint
        }
        Text {
            visible: !!piece.entry.silent && piece.width > 80
            x: Math.max(6, -piece.cx + 6)
            anchors.verticalCenter: parent.verticalCenter
            text: "无声音"
            font.pixelSize: 11
            color: Theme.faint
        }
    }
    // 自动分析 under way: a pie in the middle of the sound's panel (of what
    // of the entry is in view), filling as the file is read; a bare ring
    // while it waits its turn.
    Item {
        id: pie
        visible: !!piece.job && piece.width > 30
        readonly property real fraction: piece.job ? piece.job.fraction : 0
        readonly property real r: 10
        width: 2 * r + 4
        height: width
        x: (piece.width - width) / 2
        y: wave.y + (wave.height - height) / 2
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Theme.dark ? "#cc0d1117" : "#ccffffff"
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: Theme.faint
                strokeWidth: 1.5
                PathAngleArc {
                    centerX: pie.width / 2
                    centerY: pie.height / 2
                    radiusX: pie.r
                    radiusY: pie.r
                    startAngle: 0
                    sweepAngle: 360
                }
            }
            ShapePath {
                fillColor: Theme.warn
                strokeWidth: -1
                startX: pie.width / 2
                startY: pie.height / 2
                PathAngleArc {
                    centerX: pie.width / 2
                    centerY: pie.height / 2
                    radiusX: pie.r - 2
                    radiusY: pie.r - 2
                    startAngle: -90
                    sweepAngle: 360 * Math.max(0, Math.min(1, pie.fraction))
                    moveToStart: false
                }
                PathLine { x: pie.width / 2; y: pie.height / 2 }
            }
        }
        HoverHandler { id: pieHover }
    }
    // Between the picture and the sound: the panel's tone.
    Rectangle {
        y: piece.tempoHeight + piece.filmHeight
        width: parent.width
        height: 1
        color: Theme.raised
    }
    // Where the tempo changes, down through the frames and the sound.
    Repeater {
        model: wave.tempo.slice(1)
        Rectangle {
            required property var modelData
            x: (modelData.start - wave.from) * piece.view.pps - 1.5
            visible: x > 0 && x < piece.width
            y: piece.tempoHeight
            width: 3
            height: piece.height - y
            color: "#59000000"
            Rectangle {
                x: 1
                width: 1
                height: parent.height
                color: "#d9ffffff"
            }
        }
    }
    // Entries following does not watch are dimmed.
    Rectangle {
        anchors.fill: parent
        visible: (piece.dimOff && piece.entry.enabled === false) || (piece.dimSilent && !!piece.entry.silent)
        color: Theme.raised
        opacity: 0.6
    }
    // Where one entry ends and the next begins: a step of the panel's tone.
    Rectangle {
        visible: piece.cx >= 0 && piece.modelData.start > 0
        width: 3
        height: parent.height
        color: Theme.raised
    }
    Rectangle {
        x: 6
        y: piece.tempoHeight + (piece.small ? 3 : 5)
        readonly property string alike: Engine.alike[piece.entry.id] || ""
        // Analysed (自动分析 done): a green dot after its name.
        readonly property bool analysed: !piece.entry.silent && Engine.analysedRevision >= 0
                                         && Engine.isAnalysed(Engine.fileUrl(piece.entry.path))
        width: Math.min(name.implicitWidth + 12 + (alike ? 16 : 0) + (analysed ? 12 : 0), piece.width - 12)
        height: piece.small ? 16 : 18
        radius: 4
        visible: width > 24
        color: "#99000000"
        // Sounds like another entry on this track: following cannot tell them apart.
        ColorImage {
            id: alikeMark
            visible: parent.alike !== ""
            x: 4
            anchors.verticalCenter: parent.verticalCenter
            source: "icons/circle-alert.svg"
            sourceSize: Qt.size(12, 12)
            color: Theme.warn
            HoverHandler { id: alikeHover }
        }
        Text {
            id: name
            anchors.fill: parent
            anchors.leftMargin: alikeMark.visible ? 19 : 6
            anchors.rightMargin: parent.analysed ? 18 : 6
            verticalAlignment: Text.AlignVCenter
            text: (piece.numbered ? piece.modelData.n + "  " : "") + piece.entry.title
            font.pixelSize: piece.small ? 10 : 11
            font.weight: piece.playing ? Font.DemiBold : Font.Normal
            color: "white"
            elide: Text.ElideRight
        }
        Rectangle {
            visible: parent.analysed
            anchors.right: parent.right
            anchors.rightMargin: 7
            anchors.verticalCenter: parent.verticalCenter
            width: 7
            height: 7
            radius: 3.5
            color: Theme.ok
        }
    }
}
