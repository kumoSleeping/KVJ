import QtCore
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Controls.impl
import QtQuick.Layouts
import QtQuick.Shapes
import KVJ

// 声学追踪, in the middle of the timeline's one line (it fills `barHost`):
// AutoSync (one key, its light and level inside): it opens a popover where
// 监听 or 跟随 is chosen and asked again (停止 there too), with what they start with (the input with its channels, a
// device with more than two listing each pair; 现场模式; 刷新; 画面偏移,
// dragged or wheeled; for 跟随 its two helpers, 对速 and 跳转); then the input's level, what it found (the title, or
// the phase) and how fast it hears the music. It has no picture: where the music is heard is a preview over
// the timeline (TrackRow); the one picture is the board's.
//
// API
//   app            the window (Main.qml's `app`): read following, match,
//                  followPaused, aiLeads, manualSeek, tempoPaused,
//                  jumpPaused, musicAway, shownTempo, view, phase, running,
//                  devices, entries, phaseText(), clock(); called listen(),
//                  follow(), jumpToMatch(), resetTempo(); tempoPaused /
//                  jumpPaused set. Engine: stop(), refreshDevices(), clearError().
//   barHost        where it goes on the timeline
//   entries        the Set's entries (default app.entries): whether the
//                  track has sound to follow
//   device         the chosen input (devices[deviceIndex]), deviceIndex
//   channel        the first channel of the chosen pair (0, 2, …)
//   roomMode       现场模式: on for a microphone, either way by hand
//   offsetMs       画面偏移 (kept under "output/offset")
//   canStart       the track has an entry that is on and has sound
// The host's listen() / follow() start the engine with device, channel,
// roomMode from here, and offsets the picture by offsetMs.
Item {
    id: root

    property var app: null
    property var entries: app ? app.entries : []
    readonly property var devices: app ? app.devices : []
    // What the input key offers: each device once, or, with more than two
    // channels, once for each pair of them: { device (its index), channel
    // (the pair's first), label }.
    readonly property var inputs: {
        const list = []
        devices.forEach((d, i) => {
            const n = Math.max(1, d.channels || 2)
            const away = d.error ? "（不可用）" : ""
            if (n <= 2) {
                list.push({ device: i, channel: 0, label: d.label + away })
                return
            }
            for (let c = 0; c < n; c += 2)
                list.push({ device: i, channel: c, label: d.label + " · CH " + (c + 1) + (c + 1 < n ? "/" + (c + 2) : "") + away })
        })
        return list
    }
    readonly property var input: inputs.length ? inputs[Math.max(0, Math.min(deviceBox.currentIndex, inputs.length - 1))] : null
    readonly property int deviceIndex: input ? input.device : 0
    readonly property var device: input ? devices[input.device] || null : null
    readonly property int channel: input ? input.channel : 0
    readonly property bool microphone: !!device && device.kind === "input"
    property bool roomMode: microphone
    onMicrophoneChanged: roomMode = microphone
    property real offsetMs: 0

    readonly property bool running: !!app && app.running
    readonly property bool following: !!app && app.following
    readonly property var match: app ? app.match : null
    readonly property bool canStart: !running && !Engine.importing
                                     && (entries || []).some(e => (e.track || 0) === 0 && e.enabled !== false && !e.silent)
    // Following hears nothing yet.
    readonly property var view: app ? app.view : ({})
    readonly property string inputState: view.input ? view.input.state : ""
    readonly property bool quiet: following && ["quiet", "stalled", "waiting"].indexOf(inputState) >= 0

    function setOffset(ms) {
        offsetMs = Math.max(-400, Math.min(400, Math.round(ms / 10) * 10))
    }

    property Item barHost: null
    parent: barHost
    anchors.fill: parent
    visible: !!parent

    Settings {
        category: "follow"
    }
    Settings {
        category: "output"
        property alias offset: root.offsetMs
    }

    RowLayout {
        anchors.fill: parent
        spacing: 6

        // AutoSync: one key; its popover chooses 监听 or 跟随, starts and
        // stops. Inside it, while it runs, how it goes and what it hears.
        AutoSyncKey {
            Layout.alignment: Qt.AlignVCenter
            onClicked: confirm.ask(root.following && !(root.app && root.app.aiLeads) ? 1 : 2)
        }
        Item { Layout.fillWidth: true }
    }

    // 监听 or 跟随 asked again, with what it starts with: the input with its
    // channels, 现场模式 and 刷新 (chosen before it listens), 画面偏移, and for
    // 跟随 with both its helpers, 对速 and 跳转, on. Nothing changes until 开始.
    Popup {
        id: confirm
        property int mode: 1
        // What runs now: 0 nothing, 1 监听, 2 跟随.
        readonly property int runningMode: !root.following ? 0 : root.app && root.app.aiLeads ? 2 : 1
        function ask(m) {
            mode = m
            open()
        }
        function go() {
            if (mode === 1) {
                if (!root.following)
                    root.app.listen()
                else
                    root.app.tempoPaused = root.app.jumpPaused = true
            } else {
                root.app.follow()
                root.app.tempoPaused = root.app.jumpPaused = false
            }
            close()
        }
        parent: root
        y: -height - 8
        width: 340
        padding: 14
        margins: 8
        modal: false
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            radius: Theme.radiusLg
            color: Theme.raised
            border.width: 1
            border.color: Theme.line
        }
        contentItem: ColumnLayout {
            spacing: 10
            Text {
                text: "AutoSync"
                font.pixelSize: Theme.size
                font.weight: Font.DemiBold
                color: Theme.text
            }
            // What the pointed key does: the same three lines for each (a
            // word, what it does, the sketch).
            Sketch {
                Layout.fillWidth: true
                follow: confirm.mode === 2
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 1
                    implicitWidth: modeWord.implicitWidth + 10
                    implicitHeight: 18
                    radius: 4
                    color: confirm.mode === 2 ? Theme.ok : Theme.inset
                    Text {
                        id: modeWord
                        anchors.centerIn: parent
                        text: confirm.mode === 2 ? "跟随" : "监听"
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: confirm.mode === 2 ? Theme.bg : Theme.text
                    }
                }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: confirm.mode === 1 ? "在时间线上标出听到的位置，画面仍由你控制；点标记可跳过去。"
                                             : "画面自动跟着音乐走：速度随音乐变，音乐跳段时画面跟着跳。"
                    font.pixelSize: Theme.sizeXs
                    lineHeight: 1.15
                    color: Theme.body
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Select {
                    id: deviceBox
                    Layout.fillWidth: true
                    implicitHeight: 26
                    font.pixelSize: Theme.sizeXs
                    enabled: !root.running
                    model: root.inputs.map(o => o.label)
                }
                Chip {
                    text: "现场"
                    on: root.roomMode
                    enabled: !root.running
                    tip: "现场模式：麦克风听现场，在混响里也能跟上。选麦克风时自动打开；电脑内录时关闭"
                    onClicked: root.roomMode = !root.roomMode
                }
                IconButton {
                    implicitWidth: 24
                    implicitHeight: 24
                    iconName: "refresh"
                    iconSize: 13
                    tip: "刷新设备"
                    enabled: !root.running && !Engine.busy
                    onClicked: Engine.refreshDevices()
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Caption {
                    Layout.fillWidth: true
                    text: "画面偏移"
                }
                OffsetKey { owner: root }
            }
            // Start (or stop) at a click: two small keys at the foot; the
            // one pointed at is described above.
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 6
                Item { Layout.fillWidth: true }
                Repeater {
                    model: [{ mode: 1, word: "监听" }, { mode: 2, word: "跟随" }]
                    TextButton {
                        required property var modelData
                        readonly property bool runs: confirm.runningMode === modelData.mode
                        implicitHeight: 26
                        leftPadding: 12
                        rightPadding: 12
                        font.pixelSize: Theme.sizeXs
                        text: (runs ? "停止" : "开始") + modelData.word
                        primary: modelData.mode === 2 && !runs
                        enabled: runs || root.following || root.canStart
                        onHoveredChanged: if (hovered) confirm.mode = modelData.mode
                        onClicked: {
                            if (runs) {
                                Engine.stop()
                                confirm.close()
                            } else {
                                confirm.mode = modelData.mode
                                confirm.go()
                            }
                        }
                    }
                }
            }
        }
    }

    // What 监听 and 跟随 do, drawn: a track with its entries and the
    // playhead; the place the music is heard at, a thin green line. 监听: the
    // place stands out as a small picture over the track, the playhead stays.
    // 跟随: the playhead goes there.
    component Sketch: Item {
        id: sketch
        property bool follow: false
        implicitHeight: 84
        readonly property real heardAt: 0.66
        readonly property real playAt: 0.24
        readonly property real trackY: 60
        // The track: four entries.
        Repeater {
            model: [[0, 0.3], [0.31, 0.55], [0.56, 0.8], [0.81, 1]]
            Rectangle {
                required property var modelData
                x: sketch.width * modelData[0]
                y: sketch.trackY
                width: sketch.width * (modelData[1] - modelData[0])
                height: 14
                radius: 3
                color: Theme.dark ? "#21262d" : "#e9e9ee"
            }
        }
        // Where the picture was, and (跟随) the way it goes.
        Rectangle {
            x: sketch.width * sketch.playAt - 1
            y: sketch.trackY - 6
            width: 2
            height: 26
            radius: 1
            color: Theme.muted
            opacity: sketch.follow ? 0.45 : 1
        }
        // The way it goes: a thin line and its head, short of the playhead.
        Shape {
            id: arrow
            visible: sketch.follow
            readonly property real x0: sketch.width * sketch.playAt + 6
            readonly property real x1: sketch.width * sketch.heardAt - 7
            readonly property real yy: sketch.trackY + 7
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Theme.muted
                strokeWidth: 1.5
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                startX: arrow.x0; startY: arrow.yy
                PathLine { x: arrow.x1; y: arrow.yy }
                PathMove { x: arrow.x1 - 4; y: arrow.yy - 4 }
                PathLine { x: arrow.x1; y: arrow.yy }
                PathLine { x: arrow.x1 - 4; y: arrow.yy + 4 }
            }
        }
        // Where the music was heard: a thin green line through the track,
        // a dot on its top (AutoSync's light, held), the word beside it.
        Rectangle {
            visible: !sketch.follow
            x: sketch.width * sketch.heardAt - 0.75
            y: 44
            width: 1.5
            height: sketch.trackY + 20 - y
            color: Theme.ok
            opacity: 0.8
        }
        Rectangle {
            x: sketch.width * sketch.heardAt - 3.5
            y: (sketch.follow ? sketch.trackY - 9 : 44) - 3.5
            width: 7
            height: 7
            radius: 3.5
            color: Theme.ok
        }
        Text {
            x: sketch.width * sketch.heardAt + 8
            y: (sketch.follow ? sketch.trackY - 9 : 44) - 8
            text: sketch.follow ? "画面跳到这里" : "听到的位置"
            font.pixelSize: Theme.sizeXs
            color: Theme.muted
        }
        // 监听: the small picture of where it is heard, over the track.
        Rectangle {
            visible: !sketch.follow
            x: sketch.width * sketch.heardAt - width / 2
            y: 2
            width: 52
            height: 30
            radius: 4
            color: Theme.dark ? "#05070a" : "#2a2a2e"
            border.width: 1
            border.color: Theme.line
        }
        // 跟随: the playhead, there now.
        Rectangle {
            visible: sketch.follow
            x: sketch.width * sketch.heardAt - 1.5
            y: sketch.trackY - 4
            width: 3
            height: 22
            radius: 1.5
            color: Theme.text
        }
    }

    function percent(r) {
        const p = (r - 1) * 100
        return (p > 0.05 ? "+" : p < -0.05 ? "−" : "±") + Math.abs(p).toFixed(1) + "%"
    }

    // 画面偏移: dragged sideways or wheeled in 10 ms steps,
    // double-clicked back to 0.
    component OffsetKey: Item {
        id: offsetKey
        // (An inline component does not see this file's ids.)
        property var owner
        implicitWidth: offsetRow.implicitWidth + 8
        implicitHeight: 24
        Rectangle {
            anchors.fill: parent
            radius: Theme.radius - 2
            color: offsetArea.pressed ? Theme.selected : offsetArea.containsMouse ? Theme.hover : "transparent"
        }
        Row {
            id: offsetRow
            anchors.centerIn: parent
            spacing: 3
            Text {
                text: "偏移"
                font.pixelSize: 11
                color: Theme.faint
            }
            Text {
                text: (offsetKey.owner.offsetMs > 0 ? "+" : offsetKey.owner.offsetMs < 0 ? "−" : "±") + Math.abs(offsetKey.owner.offsetMs).toFixed(0) + "ms"
                font.pixelSize: 11
                font.features: { "tnum": 1 }
                color: offsetKey.owner.offsetMs === 0 ? Theme.muted : Theme.text
            }
        }
        MouseArea {
            id: offsetArea
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeHorCursor
            property real pressX: 0
            property real pressValue: 0
            property real spun: 0
            onPressed: mouse => {
                pressX = mouse.x
                pressValue = offsetKey.owner.offsetMs
            }
            onPositionChanged: mouse => {
                if (pressed)
                    offsetKey.owner.setOffset(pressValue + Math.round((mouse.x - pressX) / 3) * 10)
            }
            onDoubleClicked: offsetKey.owner.offsetMs = 0
            onWheel: wheel => {
                spun += wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
                const steps = spun > 0 ? Math.floor(spun / 120) : Math.ceil(spun / 120)
                if (steps !== 0) {
                    spun -= steps * 120
                    offsetKey.owner.setOffset(offsetKey.owner.offsetMs + steps * 10)
                }
            }
        }
    }

    // AutoSync, one framed key: a light, the word (and 监听 or 跟随 while it
    // runs), a level of five bars.
    //   light: a hollow ring at rest; looking for the music (indexing,
    //   listening, searching) a ping goes out from it again and again; found
    //   and held, green, breathing; no sound, amber; an error, red.
    //   level: the input's, five thin bars a little apart in height so it
    //   lives; amber near the top. At rest, five faint dots.
    component AutoSyncKey: AbstractButton {
        id: ask
        readonly property bool running: root.following
        readonly property string phase: root.app ? root.app.phase : ""
        readonly property bool held: running && !!root.match && phase === "matched"
        readonly property bool looking: running && !held && !root.quiet
        readonly property bool failed: Engine.error.length > 0 || phase === "failed"
        readonly property color lightColor: failed ? Theme.danger : root.quiet ? Theme.warn : held ? Theme.ok : Theme.text
        readonly property real level: {
            const db = running && root.view.input && root.view.input.rms_dbfs !== null && root.view.input.rms_dbfs !== undefined
                ? root.view.input.rms_dbfs : -70
            return Math.max(0, Math.min(1, (db + 60) / 60))
        }
        enabled: running || root.canStart
        hoverEnabled: true
        implicitHeight: 28
        // As wide whatever it shows.
        implicitWidth: 132
        ToolTip.visible: hovered && ToolTip.text !== ""
        ToolTip.delay: 400
        // What it is doing, the song it holds, or what is wrong: in its tip,
        // never beside it (the line keeps its width).
        readonly property string note: Engine.error.length > 0 ? Engine.error
                                       : root.quiet ? "没有声音：检查输入设备和音量" : ""
        ToolTip.text: note !== "" ? note
                      : !running ? "AutoSync：监听或跟随正在播放的音乐"
                      : (root.app && root.app.aiLeads ? "跟随 · " : "监听 · ")
                        + (root.match ? root.match.entry.title + "  ×" + root.match.rate.toFixed(3)
                                      : root.app ? root.app.phaseText(root.app.phase) : "")
        background: Bezel {
            opacity: ask.enabled ? 1 : 0.45
            down: ask.down
            hovered: ask.hovered && ask.enabled
            // Something to say (no sound, an error): a small ! on its corner.
            Rectangle {
                visible: ask.note !== ""
                x: parent.width - width + 4
                y: -5
                width: 14
                height: 14
                radius: 7
                color: ask.failed ? Theme.danger : Theme.warn
                border.width: 1.5
                border.color: Theme.bg
                Text {
                    anchors.centerIn: parent
                    text: "!"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Theme.bg
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -3
                    cursorShape: Engine.error.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (Engine.error.length > 0) Engine.clearError()
                }
            }
        }
        contentItem: Item {
            Row {
                id: askRow
                anchors.verticalCenter: parent.verticalCenter
                x: 10
                width: parent.width - 20
                spacing: 7
                // The light.
                Item {
                    width: 12
                    height: 12
                    anchors.verticalCenter: parent.verticalCenter
                    // A ping going out, while it looks.
                    Rectangle {
                        id: ping
                        anchors.centerIn: parent
                        width: 4
                        height: width
                        radius: width / 2
                        color: "transparent"
                        border.width: 1
                        border.color: ask.lightColor
                        visible: ask.looking
                        SequentialAnimation {
                            running: ask.looking
                            loops: Animation.Infinite
                            ParallelAnimation {
                                NumberAnimation { target: ping; property: "width"; from: 4; to: 13; duration: 1100; easing.type: Easing.OutCubic }
                                NumberAnimation { target: ping; property: "opacity"; from: 0.9; to: 0; duration: 1100; easing.type: Easing.OutCubic }
                            }
                            PauseAnimation { duration: 250 }
                        }
                    }
                    // Its middle: a ring at rest, a dot while it runs.
                    Rectangle {
                        id: dot
                        anchors.centerIn: parent
                        width: ask.running ? 6 : 8
                        height: width
                        radius: width / 2
                        color: ask.running ? ask.lightColor : "transparent"
                        border.width: ask.running ? 0 : 1.5
                        border.color: ask.enabled ? Theme.muted : Theme.faint
                        Behavior on width { NumberAnimation { duration: 160 } }
                        Behavior on color { ColorAnimation { duration: 200 } }
                        SequentialAnimation on opacity {
                            running: ask.held
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.55; duration: 900; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                            onStopped: dot.opacity = 1
                        }
                    }
                    // Held: a soft glow round the green.
                    Rectangle {
                        anchors.centerIn: parent
                        width: 12
                        height: 12
                        radius: 6
                        color: ask.lightColor
                        opacity: ask.held ? dot.opacity * 0.22 : 0
                        Behavior on opacity { NumberAnimation { duration: 200 } }
                    }
                }
                Text {
                    id: askWord
                    anchors.verticalCenter: parent.verticalCenter
                    text: "AutoSync"
                    font.pixelSize: Theme.sizeXs
                    font.weight: Font.DemiBold
                    color: !ask.enabled ? Theme.faint : ask.running || ask.hovered ? Theme.text : Theme.body
                }
                // Between the word and the level.
                Item {
                    width: Math.max(0, askRow.width - 12 - askWord.implicitWidth - meter.width - 3 * askRow.spacing)
                    height: 1
                }
                // The level.
                Item {
                    id: meter
                    width: 5 * 2 + 4 * 1.5
                    height: 12
                    anchors.verticalCenter: parent.verticalCenter
                    property real t: 0
                    Timer {
                        interval: 60
                        repeat: true
                        running: ask.running
                        onTriggered: meter.t += 0.06
                    }
                    Repeater {
                        model: 5
                        Rectangle {
                            required property int index
                            // Each bar a little apart from the level, slowly.
                            readonly property real share: ask.running
                                ? Math.max(0.12, Math.min(1, ask.level * (0.7 + 0.3 * Math.sin(meter.t * (2.1 + index * 0.9) + index * 1.7))
                                                          * [0.75, 1, 0.9, 0.8, 0.6][index]))
                                : 0
                            x: index * 3.5
                            width: 2
                            height: ask.running ? Math.max(2, Math.round(share * meter.height)) : 2
                            y: (meter.height - height) / 2
                            radius: 1
                            color: !ask.running ? Theme.line : share > 0.85 ? Theme.warn : ask.held ? Theme.ok : Theme.text
                            Behavior on height { NumberAnimation { duration: 90 } }
                        }
                    }
                }
            }
        }
    }

    // A small text key: ink while `on`, an outline while not.
    component Chip: AbstractButton {
        id: chip
        property bool on: false
        property string tip
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: implicitContentWidth + leftPadding + rightPadding
        implicitHeight: 22
        leftPadding: 6
        rightPadding: 6
        hoverEnabled: true
        background: Rectangle {
            radius: Theme.radius - 2
            color: chip.on ? (chip.enabled ? Theme.text : Theme.faint)
                           : chip.down ? Theme.selected : chip.hovered && chip.enabled ? Theme.hover : Theme.inset
            Behavior on color { ColorAnimation { duration: 90 } }
        }
        contentItem: Text {
            text: chip.text
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: chip.on ? Theme.raised : chip.enabled ? Theme.body : Theme.faint
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
}
