import QtCore
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Controls.impl
import QtQuick.Layouts
import KVJ

// 声学追踪, in the middle of the timeline's one line (it fills `barHost`):
// 关闭 | 监听 | 跟随, one key of three (Modes): 监听 and 跟随 open a popover
// that asks again, with what they start with (the input with its channels, a
// device with more than two listing each pair; 现场模式; 刷新; 画面偏移,
// dragged or wheeled; for 跟随 its two helpers, 对速 and 跳转); 跳至此处
// (the crosshair); then the input's level, what it found (the title, or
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

        // 关闭 | 监听 | 跟随, one key of three: off; listening only (where
        // the music is shows over the timeline, the picture stays the
        // player's); following (the picture goes with the music).
        Modes {
            Layout.preferredWidth: 186
            Layout.alignment: Qt.AlignVCenter
            mode: !root.following ? 0 : root.app && root.app.aiLeads ? 2 : 1
            canStart: root.canStart
            // 关闭 at once; 监听 and 跟随 only after their popover's 开始.
            onChosen: m => {
                if (m === 0)
                    Engine.stop()
                else
                    confirm.ask(m)
            }
        }
        IconButton {
            implicitWidth: 26
            implicitHeight: 26
            iconName: "crosshair"
            iconSize: 14
            tip: "跳至此处：播放器跳到声学追踪判断的位置（也可点时间线上的监听预览）"
            enabled: !!root.match && !!root.app && root.app.manualSeek
            onClicked: root.app.jumpToMatch()
        }
        // The input's level, of the chosen channels, while listening (its
        // room kept, so nothing moves).
        Rectangle {
            Layout.preferredWidth: 32
            Layout.preferredHeight: 3
            Layout.alignment: Qt.AlignVCenter
            radius: 1.5
            color: Theme.line
            opacity: root.following ? 1 : 0
            Rectangle {
                readonly property real db: root.following && root.view.input && root.view.input.rms_dbfs !== null ? root.view.input.rms_dbfs : -70
                width: parent.width * Math.max(0, Math.min(1, (db + 70) / 70))
                height: parent.height
                radius: 1.5
                color: Theme.text
                Behavior on width { NumberAnimation { duration: 120 } }
            }
        }
        Text {
            id: status
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            readonly property bool warn: Engine.error.length > 0
            text: Engine.error.length > 0 ? Engine.error
                  : root.quiet ? "没有声音"
                  : root.match ? root.match.entry.title
                  : root.following ? root.app.phaseText(root.app.phase) : ""
            font.pixelSize: Theme.sizeXs
            font.weight: Font.DemiBold
            color: warn ? Theme.warn : root.match ? Theme.text : Theme.muted
            elide: Text.ElideRight
            MouseArea {
                id: statusArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: status.warn ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (Engine.error.length > 0) Engine.clearError()
            }
            ToolTip.visible: statusArea.containsMouse && status.text.length > 0
            ToolTip.delay: 600
            ToolTip.text: Engine.error.length > 0 ? Engine.error + "\n（点一下清除）"
                          : root.match ? (root.app.followPaused ? "只监听" : "跟随中") + " · " + root.match.entry.title + " · "
                                         + root.app.clock(root.match.position, true)
                          : status.text
        }
        Text {
            visible: !!root.match
            text: root.match ? "×" + root.match.rate.toFixed(3) : ""
            font.pixelSize: Theme.sizeXs
            font.features: { "tnum": 1 }
            color: Theme.muted
        }
    }

    // 监听 or 跟随 asked again, with what it starts with: the input with its
    // channels, 现场模式 and 刷新 (chosen before it listens), 画面偏移, and for
    // 跟随 its two helpers, 对速 and 跳转 (both on unless one is turned off
    // here). Nothing changes until 开始.
    Popup {
        id: confirm
        property int mode: 1
        property bool tempoOn: true
        property bool jumpOn: true
        function ask(m) {
            mode = m
            tempoOn = !root.following || !root.app.aiLeads || !root.app.tempoPaused
            jumpOn = !root.following || !root.app.aiLeads || !root.app.jumpPaused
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
                root.app.tempoPaused = !tempoOn
                root.app.jumpPaused = !jumpOn
            }
            close()
        }
        parent: root
        y: -height - 8
        width: 360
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
                text: confirm.mode === 1 ? "开始监听" : "开始跟随"
                font.pixelSize: Theme.size
                font.weight: Font.DemiBold
                color: Theme.text
            }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: confirm.mode === 1 ? "识别音乐在时间线上的位置并标出，画面由播放器控制。点击标记跳转至该位置。"
                                         : "画面按识别结果与音乐同步：速度随音乐调整，音乐跳段时画面跳转至对应位置。"
                font.pixelSize: Theme.sizeSm
                color: Theme.body
            }
            Sketch {
                Layout.fillWidth: true
                follow: confirm.mode === 2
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
                    ToolTip.visible: hovered && !down
                    ToolTip.delay: 600
                    ToolTip.text: root.running ? "正在听：先关闭才能换输入" : "声音输入" + (root.input ? "：" + root.input.label : "") + "\n多于两个声道的设备，每对声道单列一项"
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
            RowLayout {
                visible: confirm.mode === 2
                Layout.fillWidth: true
                spacing: 6
                Chip {
                    text: "对速"
                    on: confirm.tempoOn
                    tip: "对速：画面速度跟着音乐走（关掉则速度归播放器）"
                    onClicked: confirm.tempoOn = !confirm.tempoOn
                }
                Chip {
                    text: "跳转"
                    on: confirm.jumpOn
                    tip: "跳转：偏离超过 2.5 秒或换了素材时，画面移到音乐所在的位置（关掉则播放和跳转归播放器）"
                    onClicked: confirm.jumpOn = !confirm.jumpOn
                }
                Item { Layout.fillWidth: true }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 6
                Item { Layout.fillWidth: true }
                TextButton {
                    flat: true
                    text: "取消"
                    onClicked: confirm.close()
                }
                TextButton {
                    primary: true
                    text: confirm.mode === 1 ? "开始监听" : "开始跟随"
                    enabled: (root.following || root.canStart) && (confirm.mode === 1 || confirm.tempoOn || confirm.jumpOn)
                    onClicked: confirm.go()
                }
            }
        }
    }

    // What 监听 and 跟随 do, drawn: a track with its entries and the
    // playhead; the place the music is heard at, framed in red. 监听: the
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
        Rectangle {
            visible: sketch.follow
            x: sketch.width * sketch.playAt + 4
            y: sketch.trackY + 6
            width: sketch.width * (sketch.heardAt - sketch.playAt) - 10
            height: 2
            color: Theme.muted
        }
        Text {
            visible: sketch.follow
            x: sketch.width * sketch.heardAt - 10
            y: sketch.trackY - 1
            text: "›"
            font.pixelSize: 14
            font.weight: Font.Bold
            color: Theme.muted
        }
        // 监听: the small picture of where it is heard, over the track.
        Rectangle {
            visible: !sketch.follow
            x: sketch.width * sketch.heardAt - width / 2
            y: 8
            width: 56
            height: 32
            radius: 4
            color: "black"
            border.width: 1.5
            border.color: Theme.dark ? "#f0883e" : "#e8590c"
        }
        // 跟随: the playhead, there now.
        Rectangle {
            visible: sketch.follow
            x: sketch.width * sketch.heardAt - 1.5
            y: sketch.trackY - 8
            width: 3
            height: 30
            radius: 1.5
            color: Theme.text
        }
        // The red frame: what the music was matched to.
        Rectangle {
            x: sketch.width * sketch.heardAt - width / 2
            y: sketch.follow ? sketch.trackY - 12 : 3
            width: sketch.follow ? 34 : 68
            height: sketch.follow ? 38 : sketch.trackY + 20 - 3
            radius: 5
            color: "transparent"
            border.width: 2
            border.color: Theme.danger
        }
        Text {
            x: sketch.width * sketch.heardAt + (sketch.follow ? 22 : 40)
            y: sketch.follow ? sketch.trackY - 10 : 6
            text: sketch.follow ? "画面跳转位置" : "识别位置"
            font.pixelSize: Theme.sizeXs
            font.weight: Font.DemiBold
            color: Theme.danger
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
            ToolTip.visible: containsMouse && !pressed
            ToolTip.delay: 600
            ToolTip.text: "画面偏移：跟随的画面比音乐早（−）或晚（+）多少\n左右拖动或滚轮调，每格 10 ms；双击归零"
        }
    }

    // 关闭 | 监听 | 跟随: three keys on one plate, the one in force inked.
    // Listening or following can start only when the track has something
    // to follow; 关闭 is there while it listens.
    component Modes: Rectangle {
        id: modes
        property int mode: 0
        property bool canStart: false
        signal chosen(int mode)
        readonly property var keys: [
            { label: "关闭", icon: "x" },
            { label: "监听", icon: "ear" },
            { label: "跟随", icon: "music" }
        ]
        implicitHeight: 28
        radius: Theme.radius
        color: Theme.inset
        RowLayout {
            anchors.fill: parent
            anchors.margins: 2
            spacing: 2
            Repeater {
                model: modes.keys
                AbstractButton {
                    id: modeKey
                    required property var modelData
                    required property int index
                    readonly property bool on: modes.mode === index
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    hoverEnabled: true
                    enabled: on || index === 0 || modes.mode > 0 || modes.canStart
                    onClicked: if (!on) modes.chosen(index)
                    background: Rectangle {
                        radius: Theme.radius - 2
                        color: modeKey.on ? Theme.text : modeKey.down ? Theme.selected
                             : modeKey.hovered && modeKey.enabled ? Theme.hover : "transparent"
                        Behavior on color { ColorAnimation { duration: 90 } }
                    }
                    contentItem: Item {
                        Row {
                            anchors.centerIn: parent
                            spacing: 4
                            IconImage {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 13
                                height: 13
                                source: "icons/" + modeKey.modelData.icon + ".svg"
                                sourceSize: Qt.size(13, 13)
                                color: label.color
                            }
                            Text {
                                id: label
                                anchors.verticalCenter: parent.verticalCenter
                                text: modeKey.modelData.label
                                font.pixelSize: Theme.sizeXs
                                font.weight: modeKey.on ? Font.DemiBold : Font.Normal
                                color: modeKey.on ? Theme.bg : !modeKey.enabled ? Theme.faint
                                     : modeKey.hovered ? Theme.text : Theme.muted
                            }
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
        ToolTip.visible: hovered && tip.length > 0
        ToolTip.delay: 600
        ToolTip.text: tip
    }
}
