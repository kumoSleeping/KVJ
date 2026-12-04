import QtCore
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Controls.impl
import QtQuick.Layouts
import KVJ

// The track area across the foot of the window, laid out like a video
// editor's: one track (画面). On top a slim bar
// for the active row (the track row pressed last, its name inked): its
// zoom keys − (Enter plays it from its cursor)
// + (− = too; \ shows it whole) and 缩放同步's link, then how long a jump dissolves. Then the rows
// (TrackRow), each its own play bar (its name at the left; pressed, its
// layer is chosen on the board), its own ruler and view (zoom and scroll
// are a row's own) and its own cursor: a press on a row's timeline only
// places that row's cursor, and only Enter, 跳至, the play key
// or the nudge keys ever move a picture. While smart following leads a
// player the keys its helpers at work own rest. Entries from the drawer (an
// internal drag whose source has `entryIds` and `title`), or files, dropped
// on a track's row replace what is on that track (the host puts that back
// in the library), and the row lights up saying so. The track followed and the cameras are chosen elsewhere (声学追踪,
// the board).
//
//   tracks    [{ key, kind: "track", track, name, entries, player }] in row
//             order. A track's entries are all of them (those that are off
//             are left out unless on the screen); its player is `player` for
//             track 0, a TrackPlayer for track 1. Empty: one main row from
//             `entries`.
//   textures  the window's SourceTextures
//   followTrack  the track following listens to
//   player    the window's player (Main's `app`): the main track's clock,
//             who leads, the keys, the fade
//   setId     keys the rows' kept views and cursors (nothing of it is shown)
//   rowHeight / mainRowHeight  one row's height
//   activeRow / activeTrack  the active row's tracks[] item and its track
//             (-1 while there is none); markClip / canJump: its cursor's
//             clip, and whether a jump would go now
//   pickSource(key), clearTrack(track), takeLive(key) (a
//             row's 投放, the quick cut), bringUp(key) (its 置顶, on the
//             board only): asked of the host
//   dropEntries(ids, track, append), dropFiles(urls, track, append): onto
//             a track, after what is on it (dropped on its right half) or
//             in its place (its left half)
//   removeEntry(id): an entry's 移出轨道 (right click on it)
//   jump(), jumpRow(row), zoomAt(x, factor), zoomStep(factor), fit(), setMark(x): the
//             active row's (Enter, − = \)
Rectangle {
    id: line
    color: Theme.raised
    // At its least: the top line and one row at its least; the host gives
    // it more (the picture's leftover height), which goes to the row's lane.
    readonly property real topLineHeight: 32
    readonly property real leastHeight: 12 + topLineHeight + 4 + minRowHeight
    implicitHeight: leastHeight

    property var entries: []
    property string setId: ""
    property string setName: ""
    property bool running: false
    property string phase: ""
    // The window's player: its clock (transport), who leads and what is shown.
    property var player: null
    property var tracks: []
    property SourceTextures textures: null
    property int followTrack: 0
    readonly property int minRowHeight: 136
    readonly property int rowHeight: Math.max(minRowHeight, Math.floor((height - 12 - topLineHeight - 4 + rowGap) / Math.max(1, rows.length) - rowGap))
    readonly property int mainRowHeight: rowHeight
    readonly property int rowGap: 6
    // 素材: its key at the track's end (addKey) asks the host for its panel;
    // addOut while it is open.
    property bool addOut: false
    signal addMedia(Item key)
    readonly property Item addKey: addSlot

    // Where the host puts the board's keys, at the left of the top line
    // (`keysInset` in from the rows' left edge), so they share it with the
    // timeline's own keys.
    readonly property Item keysHost: keysSlot
    // Where the host puts 声学追踪 (its three keys, ⚙ and what it hears):
    // the middle of the line, as wide as is left.
    readonly property Item followHost: followLine
    // The least width that keeps every key of the line: the window's least.
    readonly property real leastWidth: topLine.implicitWidth + content.anchors.leftMargin + content.anchors.rightMargin
    property real keysInset: 0

    signal pickSource(string key)
    signal clearTrack(int track)
    signal takeLive(string key)
    signal bringUp(string key)
    signal dropEntries(var entryIds, int track, bool append)
    signal dropFiles(var urls, int track, bool append)
    signal removeEntry(string entryId)

    readonly property var rows: tracks.length ? tracks
                                : [{ key: "track:0", kind: "track", track: 0, name: "画面", entries: entries, player: player }]
    readonly property var mainSpec: rows.find(r => r.kind !== "camera" && (r.track || 0) === 0) || null
    readonly property var mainEntries: mainSpec ? (mainSpec.entries || []).filter(e => (e.track || 0) === 0) : []
    readonly property var onAir: Switcher.shownSourcesOf(Switcher.program)
    // The track whose layer is topmost on the air (its sound is 顶层声音):
    // a camera over it, or a sticker, does not count.
    readonly property string onTop: {
        const shown = Switcher.program.slots.filter(s => s.source.startsWith("track:") && Switcher.inPicture(s))
        return shown.length ? shown.reduce((a, b) => b.z >= a.z ? b : a).source : ""
    }
    readonly property var inPreview: Switcher.shownSourcesOf(Switcher.preview)
    // The same on the board (what 置顶 does and shows), ahead of the air in
    // 确认后上屏 until ✓.
    readonly property string onTopBoard: {
        const shown = Switcher.preview.slots.filter(s => s.source.startsWith("track:") && Switcher.inPicture(s))
        return shown.length ? shown.reduce((a, b) => b.z >= a.z ? b : a).source : ""
    }

    readonly property bool manual: !!player && player.manual
    // The speed is the player's (对速 paused), play and seeking are (跳转 paused).
    readonly property bool manualTempo: !!player && player.manualTempo
    readonly property bool manualSeek: !!player && player.manualSeek
    readonly property var transport: player ? player.transport : null
    readonly property var shown: player ? player.shownEntry : null
    readonly property string playingId: shown ? shown.id : ""
    readonly property real position: player ? player.playhead : 0
    readonly property real tempo: player ? player.shownTempo : 1
    // The readout shows a held nudge key's bend; the bar stays on the tempo.
    readonly property real speed: player ? player.shownSpeed : 1
    readonly property int bending: speed > tempo + 1e-6 ? 1 : speed < tempo - 1e-6 ? -1 : 0
    readonly property var match: player && player.aiMain ? player.match : null
    // The entry on the screen stays until the picture has left it.
    readonly property var lanes: mainEntries.filter(e => e.enabled !== false || (!!shown && e.id === shown.id))

    // The main track's entries end to end: { entry, n (its number), start, length } in seconds.
    readonly property var clips: {
        let at = 0
        return lanes.map((e, i) => {
            const clip = { entry: e, n: i + 1, start: at, length: Math.max(1, e.duration) }
            at += clip.length
            return clip
        })
    }
    readonly property real mainTotal: clips.length ? clips[clips.length - 1].start + clips[clips.length - 1].length : 0
    // Every row's entries the same way, { clips, total }, the aux ones on
    // their own players' clocks; a camera has none.
    readonly property var layouts: rows.map(r => {
        if (r.kind === "camera")
            return { clips: [], total: 0 }
        if (r === mainSpec)
            return { clips: clips, total: mainTotal }
        const p = r.player || null
        const on = p ? p.entry : null
        let at = 0
        const list = (r.entries || []).filter(e => e.enabled !== false || (!!on && e.id === on.id)).map((e, i) => {
            const clip = { entry: e, n: i + 1, start: at, length: Math.max(1, e.duration) }
            at += clip.length
            return clip
        })
        return { clips: list, total: at }
    })

    // The row items, the main one and the active one.
    readonly property var rowItems: {
        const out = []
        for (let i = 0; i < rowRepeater.count; ++i)
            out.push(rowRepeater.itemAt(i))
        return out
    }
    // The row Enter and the zoom keys act on: the track row
    // pressed last, else the first track row.
    property string activeKey: ""
    readonly property var activeItem: rowItems.find(r => !!r && !r.camera && r.key === activeKey)
                                      || rowItems.find(r => !!r && !r.camera) || null
    readonly property var activeRow: activeItem ? activeItem.spec : null
    readonly property int activeTrack: activeItem ? activeItem.track : -1
    readonly property var markClip: activeItem ? activeItem.markClip : null
    readonly property bool canJump: !!activeItem && activeItem.canJump
    // A row's preview box is under this point of the window (its top edge,
    // where the host sizes the timeline, gives way to it).
    function coversAt(sx, sy) {
        return rowItems.some(r => !!r && !!r.coversAt && r.coversAt(sx, sy))
    }
    function activate(key) {
        activeKey = key
        states[setId + "|active"] = key
    }
    // Each row's view and cursor, by Set and row (changed in place: nothing binds to it).
    property var states: ({})
    function keep(key, state) {
        states[setId + "|" + key] = state
    }
    function kept(key) {
        return states[setId + "|" + key] || null
    }
    onSetIdChanged: Qt.callLater(() => line.activeKey = line.states[line.setId + "|active"] || "")

    // The keys, on the active row: Enter plays it from its cursor, − = \ zoom it.
    // Enter and a row's 跳至: played from its cursor, its layer floated to
    // the top on the air first (跳转置顶, always).
    readonly property bool jumpRaises: true
    function jumpRow(r) {
        if (r)
            r.jumpArmed = false
        if (!r || !r.canJump)
            return
        activate(r.key)
        if (jumpRaises)
            takeLive(r.key)
        r.jump()
    }
    function jump() {
        jumpRow(activeItem)
    }
    function zoomAt(x, factor) {
        if (activeItem)
            activeItem.zoomAt(x, factor)
    }
    function zoomStep(factor) {
        if (activeItem)
            activeItem.zoomStep(factor)
    }
    function fit() {
        if (activeItem)
            activeItem.fit()
    }
    function setMark(x) {
        if (activeItem)
            activeItem.setMark(x)
    }

    function clock(seconds, tenths) {
        const s = Math.max(0, seconds)
        const m = Math.floor(s / 60)
        const rest = s - m * 60
        const text = tenths ? rest.toFixed(1) : Math.floor(rest).toString()
        return m + ":" + (rest < 10 ? "0" : "") + text
    }
    // A tempo's colour: neighbouring tempi apart, the same tempo alike in every entry.
    function tempoColor(bpm) {
        if (bpm === null || bpm === undefined)
            return Theme.inset
        const hue = (Math.log(bpm) / Math.LN2 * 2.5) % 1
        return Theme.dark ? Qt.hsla(hue, 0.42, 0.30, 1) : Qt.hsla(hue, 0.55, 0.84, 1)
    }
    function signed(rate) {
        const pct = (rate - 1) * 100
        return (pct >= 0 ? "+" : "−") + Math.abs(pct).toFixed(1) + "%"
    }

    // —— Dropping on the rows ——
    readonly property real pitch: rowHeight + rowGap
    // A drag over the rows: where it is and what it carries.
    property bool dragging: false
    property real dragX: 0
    property real dragY: 0
    property real dragWidth: 1
    property string dropTitle: ""
    // Where it would land: { kind: "onto", index, track, append } on a
    // track's row (append: its right half, after what is on it; an empty
    // track takes it either way), or kind "".
    readonly property var noZone: ({ kind: "", index: -1, track: -1, append: false })
    readonly property var dropZone: {
        if (!dragging)
            return noZone
        const i = Math.max(0, Math.min(rows.length - 1, Math.floor(dragY / pitch)))
        if (!rows.length)
            return noZone
        const filled = ((layouts[i] || {}).clips || []).length > 0
        return { kind: "onto", index: i, track: rows[i].track || 0, append: filled && dragX >= dragWidth / 2 }
    }
    // Only videos go onto a track.
    function videosOf(drag) {
        const src = drag.source
        const urls = src && src.fileUrls && src.fileUrls.length ? src.fileUrls : drag.hasUrls ? drag.urls : []
        return Array.prototype.slice.call(urls).map(u => String(u)).filter(u => /\.(mp4|m4v|mkv|mov|webm)$/i.test(u))
    }
    function titleOf(drag) {
        const src = drag.source
        if (src && src.entryIds && src.entryIds.length)
            return src.title || (src.entryIds.length + " 个素材")
        const videos = videosOf(drag)
        if (videos.length) {
            const path = videos[0].replace(/\/+$/, "")
            let name = path.substring(path.lastIndexOf("/") + 1)
            try {
                name = decodeURIComponent(name)
            } catch (e) {}
            return videos.length > 1 ? name + " 等 " + videos.length + " 个" : name
        }
        return ""
    }
    function land(drop) {
        const z = dropZone
        const src = drop.source
        const ids = src && src.entryIds ? Array.prototype.slice.call(src.entryIds) : []
        const urls = !ids.length ? videosOf(drop) : []
        if (!z.kind || (!ids.length && !urls.length))
            return
        if (ids.length)
            dropEntries(ids, z.track, z.append)
        else
            dropFiles(urls, z.track, z.append)
        drop.acceptProposedAction()
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.leftMargin: Theme.gap
        anchors.rightMargin: Theme.gap
        anchors.topMargin: 6
        anchors.bottomMargin: 6
        spacing: 2

        // —— Everything on one line: 声学追踪 (the host's, it takes what width
        // is left); play and the time (Enter, or the cursor's preview, plays
        // from the cursor), towards the middle; the speed; the board's keys (the host's: the cameras, the lock,
        // the sound, the output, ＋; 还原 and ✓ come where a change is let go); 循环 or 单次; 渐变 (播放设置). The keys act on the active row (the one track). ——
        RowLayout {
            id: topLine
            readonly property var row: line.activeItem
            // Space plays a paused track at once. Playing, the first Space only
            // arms the pause key (it glows red) and a second one within 3 s
            // pauses: one stray touch during a show never stops the picture.
            property bool pauseArmed: false
            readonly property bool rowPlaying: !!row && row.playing
            onRowPlayingChanged: pauseArmed = false
            onRowChanged: pauseArmed = false
            Timer {
                id: pauseLapse
                interval: 3000
                onTriggered: topLine.pauseArmed = false
            }
            Shortcut {
                sequence: "Space"
                context: Qt.ApplicationShortcut
                enabled: !!topLine.row && topLine.row.canPlay && !!line.player && line.player.keysLive
                onActivated: {
                    Prefs.flash("play")
                    if (!topLine.row.playing) {
                        topLine.pauseArmed = false
                        topLine.row.togglePlay()
                    } else if (topLine.pauseArmed) {
                        topLine.pauseArmed = false
                        topLine.row.togglePlay()
                    } else {
                        topLine.pauseArmed = true
                        pauseLapse.restart()
                    }
                }
            }
            Layout.fillWidth: true
            Layout.preferredHeight: line.topLineHeight
            spacing: 6
            Item {
                id: followLine
                Layout.fillWidth: true
                // Its three keys and the level, what it hears given up first.
                // AutoSync's key: its light, word and level tell the rest.
                Layout.minimumWidth: 140
                Layout.fillHeight: true
            }
            // Play or pause, and beside it in the same outline (as the
            // sound's key) a small key for 播放设置, in a popover above it.
            Rectangle {
                id: playBox
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: playKey.width + loopMore.width + 1
                implicitHeight: Theme.control
                radius: Theme.radius
                color: "transparent"
                Bezel {
                    anchors.fill: parent
                    z: -1
                }
                TextButton {
                    id: playKey
                    flat: true
                    anchors.left: parent.left
                    height: parent.height
                    leftInset: 2
                    rightInset: 1
                    topInset: 2
                    bottomInset: 2
                    display: AbstractButton.IconOnly
                    icon.width: 16
                    icon.height: 16
                    implicitWidth: Theme.control + 6
                    leftPadding: 0
                    rightPadding: 0
                    iconName: !!topLine.row && topLine.row.playing ? "pause" : "play"
                    enabled: !!topLine.row && topLine.row.canPlay
                    icon.color: topLine.pauseArmed ? Theme.danger : contentColor
                    onClicked: topLine.row.togglePlay()
                    KeyHint {
                        name: "play"
                        text: "Space"
                        held: topLine.pauseArmed
                    }
                    // Armed by Space: a red glow, breathing, until Space again
                    // pauses or it lapses.
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: Theme.radius - 1
                        visible: topLine.pauseArmed
                        color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.16)
                        border.width: 1.5
                        border.color: Theme.danger
                        SequentialAnimation on opacity {
                            running: topLine.pauseArmed
                            loops: Animation.Infinite
                            NumberAnimation { from: 1; to: 0.45; duration: 450; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 0.45; to: 1; duration: 450; easing.type: Easing.InOutSine }
                        }
                    }
                }
                Rectangle {
                    x: playKey.width
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1
                    height: parent.height - 12
                    color: Theme.line
                }
                TextButton {
                    id: loopMore
                    flat: true
                    anchors.right: parent.right
                    height: parent.height
                    leftInset: 1
                    rightInset: 2
                    topInset: 2
                    bottomInset: 2
                    display: AbstractButton.IconOnly
                    icon.width: 12
                    icon.height: 12
                    implicitWidth: 20
                    leftPadding: 0
                    rightPadding: 0
                    iconName: "chevron-up"
                    enabled: !!topLine.row
                    onClicked: playPop.open()
                    // 播放设置, above the key: what comes after the last entry,
                    // 渐变 (上屏, [ / ] and every jump, by hand or by acoustic
                    // tracking, this long; 0 cuts straight) and the window's
                    // frame rate, as the output's popover sets the projection.
                    Popup {
                        id: playPop
                        y: -height - 6
                        x: loopMore.width - width
                        width: 290
                        padding: 14
                        margins: 8
                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                        readonly property int ms: line.player ? line.player.fadeMs : 400
                        function setFade(v) {
                            line.player.fadeMs = Math.max(0, Math.min(5000, Math.round(v / 50) * 50))
                        }
                        background: Rectangle {
                            radius: Theme.radiusLg
                            color: Theme.raised
                            border.width: 1
                            border.color: Theme.line
                        }
                        contentItem: ColumnLayout {
                            spacing: 10
                            Caption { text: "放完最后一个" }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [{ loop: true, label: "从头循环" }, { loop: false, label: "停在最后一帧" }]
                                    TextButton {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        text: modelData.label
                                        primary: !!topLine.row && topLine.row.loop === modelData.loop
                                        outlined: !primary
                                        onClicked: if (topLine.row && topLine.row.loop !== modelData.loop) topLine.row.flipLoop()
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 4
                                Caption {
                                    Layout.fillWidth: true
                                    text: "渐变"
                                }
                                Text {
                                    text: playPop.ms > 0 ? (playPop.ms / 1000).toFixed(2) + " 秒" : "直接切"
                                    font.pixelSize: Theme.sizeXs
                                    font.features: { "tnum": 1 }
                                    color: Theme.muted
                                }
                            }
                            Seek {
                                Layout.fillWidth: true
                                implicitHeight: 24
                                from: 0
                                to: 5000
                                stepSize: 50
                                snapMode: Slider.SnapAlways
                                value: playPop.ms
                                onMoved: playPop.setFade(value)
                            }
                            Caption {
                                Layout.topMargin: 4
                                text: "窗口画面帧率"
                            }
                            Select {
                                Layout.fillWidth: true
                                model: ["原帧率", "低帧率（24 帧）"]
                                currentIndex: line.player && line.player.lowFrameRate ? 1 : 0
                                onActivated: i => line.player.lowFrameRate = i === 1
                            }
                        }
                    }
                }
            }
            // Auto Loop, as a DJ's: the middle turns it on (from where the
            // picture is) or off; ‹ › halve or double how many beats, by the
            // BPM where it is (the tempo found for the entry); looping, the
            // start stays and the end moves. Not while following leads.
            Rectangle {
                id: loopKey
                Layout.alignment: Qt.AlignVCenter
                readonly property var t: line.transport
                readonly property var steps: [0.25, 0.5, 1, 2, 4, 8, 16, 32]
                property int step: 4
                readonly property real beats: steps[step]
                // The BPM at `at` seconds of the entry playing, 0 unknown.
                function bpmAt(at) {
                    const secs = tempoProbe.tempo || []
                    const here = secs.find(x => x.bpm && at >= x.start && at < x.end)
                    const any = here || secs.find(x => !!x.bpm)
                    return any ? any.bpm : 0
                }
                readonly property real bpm: t && t.entry ? bpmAt(t.looping ? t.loopIn : t.position) : 0
                readonly property bool usable: !!t && !!t.entry && bpm > 0 && line.manualSeek
                readonly property bool on: !!t && t.looping
                function seconds() {
                    return beats * 60 / Math.max(1, bpmAt(on ? t.loopIn : t.now()))
                }
                function setStep(n) {
                    step = Math.max(0, Math.min(steps.length - 1, n))
                    if (on)
                        t.setLoopLength(seconds())
                }
                function toggle() {
                    if (on)
                        t.stopLoop()
                    else if (usable)
                        t.startLoop(seconds())
                }
                onUsableChanged: if (!usable && on) t.stopLoop()
                implicitWidth: loopRow.implicitWidth
                implicitHeight: Theme.control
                radius: Theme.radius
                color: "transparent"
                Bezel {
                    anchors.fill: parent
                    z: -1
                }
                // The entry's tempo, read as the timeline's lane reads it.
                WaveStrip {
                    id: tempoProbe
                    visible: false
                    width: 0
                    height: 0
                    source: loopKey.t && loopKey.t.entry && !loopKey.t.entry.silent ? loopKey.t.entry.path : ""
                }
                Row {
                    id: loopRow
                    height: parent.height
                    TextButton {
                        flat: true
                        height: loopKey.height
                        leftInset: 2
                        rightInset: 0
                        topInset: 2
                        bottomInset: 2
                        display: AbstractButton.IconOnly
                        icon.width: 11
                        icon.height: 11
                        implicitWidth: 20
                        leftPadding: 0
                        rightPadding: 0
                        iconName: "chevron-left"
                        enabled: loopKey.step > 0
                        onClicked: loopKey.setStep(loopKey.step - 1)
                    }
                    AbstractButton {
                        id: loopMid
                        implicitWidth: 34
                        implicitHeight: loopKey.height
                        topInset: 2
                        bottomInset: 2
                        hoverEnabled: true
                        enabled: loopKey.usable || loopKey.on
                        onClicked: loopKey.toggle()
                        background: Rectangle {
                            radius: Theme.radius - 2
                            color: loopKey.on ? Theme.text : loopMid.down ? Theme.selected
                                 : loopMid.hovered && loopMid.enabled ? Theme.hover : "transparent"
                            Behavior on color { ColorAnimation { duration: 90 } }
                        }
                        contentItem: Text {
                            text: loopKey.beats >= 1 ? String(loopKey.beats) : "1/" + Math.round(1 / loopKey.beats)
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font.pixelSize: Theme.sizeSm
                            font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                            color: loopKey.on ? Theme.bg : loopMid.enabled ? Theme.text : Theme.faint
                        }
                    }
                    TextButton {
                        flat: true
                        height: loopKey.height
                        leftInset: 0
                        rightInset: 2
                        topInset: 2
                        bottomInset: 2
                        display: AbstractButton.IconOnly
                        icon.width: 11
                        icon.height: 11
                        implicitWidth: 20
                        leftPadding: 0
                        rightPadding: 0
                        iconName: "chevron-right"
                        enabled: loopKey.step < loopKey.steps.length - 1
                        onClicked: loopKey.setStep(loopKey.step + 1)
                    }
                }
            }
            Text {
                Layout.preferredWidth: 84
                readonly property var r: topLine.row
                text: r && r.playClip ? line.clock(r.position, true) + " / " + line.clock(r.playClip.entry.duration, false)
                      : r && r.clips.length ? "—" : ""
                font.pixelSize: Theme.sizeXs
                font.features: { "tnum": 1 }
                color: r && r.canSeek ? Theme.body : Theme.muted
                elide: Text.ElideRight
            }
            Item { implicitWidth: 6 }
            // The speed, a reading: dragged sideways or wheeled to change it
            // (a percent a notch), double-clicked back to the entry's own,
            // pressed for its bar.
            // A nudge held, as ← / → hold it: 0.7× back, 1.5× ahead while
            // pressed (paused, a step of a second).
            NudgeKey {
                direction: -1
                label: "0.7×"
                key: "←"
            }
            ValueKey {
                id: speedKey
                readonly property var r: topLine.row
                enabled: !!r && r.canTempo
                ink: !!r && r.bending ? Theme.warn : !!r && r.shown ? Theme.text : Theme.faint
                text: r ? "×" + r.speed.toFixed(3) + "  " + line.signed(r.speed) : "×1.000"
                tip: "速度：左右拖动或滚轮调（每格 1%），双击回原速，点一下出滑块"
                onDragged: d => {
                    r.setSpeedTo(base + d * 0.0005)
                    Prefs.flash("speed")
                }
                onPressedDown: base = r ? r.setting : 1
                onStepped: n => {
                    r.nudgeSpeed(n * 0.01)
                    Prefs.flash("speed")
                }
                KeyHint {
                    name: "speed"
                    text: "↑ ↓"
                }
                onReset: r.resetSpeed()
                onTapped: speedPop.open()
                property real base: 1
                Popup {
                    id: speedPop
                    y: -height - 6
                    width: 260
                    padding: 10
                    margins: 8
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                    background: Rectangle {
                        radius: Theme.radiusLg
                        color: Theme.raised
                        border.width: 1
                        border.color: Theme.line
                    }
                    contentItem: RowLayout {
                        spacing: 4
                        IconButton {
                            implicitWidth: 24
                            implicitHeight: 24
                            iconSize: 12
                            iconName: "minus"
                            tip: "慢 1%"
                            autoRepeat: true
                            enabled: speedKey.enabled
                            onClicked: speedKey.r.nudgeSpeed(-0.01)
                        }
                        Seek {
                            Layout.fillWidth: true
                            implicitHeight: 24
                            readonly property var r: speedKey.r
                            from: r ? (r.minSpeed - 1) * 100 : -50
                            to: r ? (r.maxSpeed - 1) * 100 : 50
                            value: r ? (r.setting - 1) * 100 : 0
                            enabled: speedKey.enabled
                            onMoved: r.setSpeedTo(1 + value / 100)
                        }
                        IconButton {
                            implicitWidth: 24
                            implicitHeight: 24
                            iconSize: 12
                            iconName: "plus"
                            tip: "快 1%"
                            autoRepeat: true
                            enabled: speedKey.enabled
                            onClicked: speedKey.r.nudgeSpeed(0.01)
                        }
                        TextButton {
                            flat: true
                            implicitHeight: 24
                            leftPadding: 6
                            rightPadding: 6
                            font.pixelSize: Theme.sizeXs
                            text: "复原"
                            enabled: speedKey.enabled && !!speedKey.r && Math.abs(speedKey.r.setting - 1) > 1e-6
                            onClicked: speedKey.r.resetSpeed()
                        }
                    }
                }
            }
            NudgeKey {
                id: nudgeUp
                direction: 1
                label: "1.5×"
                key: "→"
            }
            // The board's keys (the host's).
            Item {
                id: keysSlot
                readonly property Item keys: children.length ? children[0] : null
                Layout.fillHeight: true
                Layout.preferredWidth: keys ? keys.implicitWidth : 0
                implicitHeight: keys ? keys.implicitHeight : 0
            }
            // The track's zoom, − + in one frame (− and = on the keyboard; \\ or a
            // double-click on the ruler shows it whole).
            Rectangle {
                id: zoomBox
                readonly property var r: topLine.row
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: zoomRow.implicitWidth + 4
                implicitHeight: Theme.control
                radius: Theme.radius
                color: "transparent"
                Bezel {
                    anchors.fill: parent
                    z: -1
                }
                Row {
                    id: zoomRow
                    anchors.centerIn: parent
                    Repeater {
                        model: [{ label: "−", key: "−", name: "zoomOut", tip: "缩小轨道", step: 1 / 1.3 },
                                { label: "+", key: "=", name: "zoomIn", tip: "放大轨道", step: 1.3 }]
                        AbstractButton {
                            id: zk
                            required property var modelData
                            required property int index
                            readonly property var r: zoomBox.r
                            implicitWidth: zkText.implicitWidth + 18
                            implicitHeight: Theme.control - 4
                            autoRepeat: true
                            hoverEnabled: true
                            enabled: !!r && (index === 1 ? r.total > 0 && r.pps < r.maxScale - 1e-6 : r.zoomed)
                            onClicked: {
                                Prefs.flash(modelData.name)
                                r.zoomStep(modelData.step)
                            }
                            background: Rectangle {
                                radius: Theme.radius - 2
                                color: zk.down ? Theme.selected : zk.hovered && zk.enabled ? Theme.hover : "transparent"
                            }
                            contentItem: Text {
                                id: zkText
                                text: zk.modelData.label
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                font.pixelSize: Theme.sizeLg
                                color: zk.enabled ? (zk.hovered ? Theme.text : Theme.body) : Theme.faint
                            }
                            KeyHint {
                                name: zk.modelData.name
                                text: zk.modelData.key
                                pressed: zk.down
                            }
                        }
                    }
                }
            }
        }

        // —— The rows, one or two (单轨) ——
        Item {
            id: rowsBox
            Layout.fillWidth: true
            Layout.preferredHeight: line.rows.length * line.pitch - line.rowGap
            Layout.topMargin: 2

            Column {
                id: rowColumn
                // Over 声学追踪's line, for the previews that stand over the bar.
                z: 21
                width: parent.width - addSlot.width - 6
                spacing: line.rowGap
                // By place: the host makes its rows afresh whenever a Set changes.
                Repeater {
                    id: rowRepeater
                    model: line.rows.length
                    TrackRow {
                        required property int index
                        width: rowColumn.width
                        height: line.rowHeight
                        view: line
                        rowIndex: index
                        spec: line.rows[index] || ({})
                        layout: line.layouts[index] || ({ clips: [], total: 0 })
                    }
                }
            }

            // 素材, at the track's end: a narrow key as tall as the rows; the
            // host's panel opens above it.
            Rectangle {
                id: addSlot
                anchors.right: parent.right
                width: 26
                height: parent.height
                radius: Theme.radius
                color: addArea.pressed ? Theme.selected : addArea.containsMouse || line.addOut ? Theme.hover : Theme.inset
                Behavior on color { ColorAnimation { duration: 90 } }
                ColorImage {
                    anchors.centerIn: parent
                    source: "icons/plus.svg"
                    sourceSize: Qt.size(16, 16)
                    color: addArea.containsMouse || line.addOut ? Theme.text : Theme.muted
                }
                MouseArea {
                    id: addArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: line.addMedia(addSlot)
                }
                KeyHint {
                    name: "add"
                    text: Qt.platform.os === "osx" ? "⌘B" : "Ctrl+B"
                    dropY: 12
                }
            }

            // Entries from the drawer and files from the desktop, onto a track.
            DropArea {
                anchors.fill: parent
                keys: ["kvj-entry", "text/uri-list"]
                onEntered: drag => {
                    line.dropTitle = line.titleOf(drag)
                    // Pictures do not go onto a track.
                    if (!line.dropTitle) {
                        drag.accepted = false
                        return
                    }
                    line.dragX = drag.x
                    line.dragY = drag.y
                    line.dragWidth = width
                    line.dragging = true
                }
                onPositionChanged: drag => {
                    line.dragX = drag.x
                    line.dragY = drag.y
                }
                onExited: line.dragging = false
                onDropped: drop => {
                    line.land(drop)
                    line.dragging = false
                }
            }
        }
    }

    // A reading that is set in place: dragged sideways (dragged(pixels)
    // since pressedDown()), wheeled (stepped(notches)), double-clicked
    // (reset()), or pressed once (tapped(), for its bar).
    // A nudge key beside the speed: held, the picture bends as its arrow key
    // bends it; its key hung on it while held, by the mouse or the key.
    component NudgeKey: AbstractButton {
        id: nk
        property int direction: 1
        property string label: ""
        property string key: ""
        readonly property var p: line.player
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: nkText.implicitWidth + 12
        implicitHeight: Theme.control - 4
        hoverEnabled: true
        enabled: !!p && line.manualTempo && line.manualSeek && !!topLine.row && topLine.row.canTempo
        onPressed: p.nudge(direction)
        onReleased: p.letGo(direction)
        onCanceled: p.letGo(direction)
        readonly property bool bent: line.bending === direction
        background: Bezel {
            opacity: nk.enabled ? 1 : 0.45
            down: nk.bent || nk.down
            hovered: nk.hovered && nk.enabled
        }
        contentItem: Text {
            id: nkText
            text: nk.label
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.sizeXs
            font.features: { "tnum": 1 }
            color: !nk.enabled ? Theme.faint : nk.bent ? Theme.warn : Theme.body
        }
        KeyHint {
            name: "nudge" + nk.direction
            text: nk.key
            held: nk.bent || nk.down
        }
    }
    component ValueKey: Item {
        id: vk
        property string text
        property string tip
        property string iconName: ""
        property color ink: Theme.text
        signal pressedDown()
        signal dragged(real d)
        signal stepped(int n)
        signal reset()
        signal tapped()
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: vkRow.implicitWidth + 14
        implicitHeight: 26
        Rectangle {
            anchors.fill: parent
            radius: Theme.radius - 2
            color: vkArea.pressed ? Theme.selected : vkArea.containsMouse && vk.enabled ? Theme.hover : "transparent"
        }
        Row {
            id: vkRow
            anchors.centerIn: parent
            spacing: 5
            IconImage {
                visible: vk.iconName !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: 14
                height: 14
                source: vk.iconName ? "icons/" + vk.iconName + ".svg" : ""
                sourceSize: Qt.size(14, 14)
                color: vk.enabled ? vk.ink : Theme.faint
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: vk.text
                font.pixelSize: Theme.sizeSm
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
                color: vk.enabled ? vk.ink : Theme.faint
            }
        }
        MouseArea {
            id: vkArea
            anchors.fill: parent
            enabled: vk.enabled
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeHorCursor
            property real pressX: 0
            property bool moved: false
            property bool doubled: false
            property real spun: 0
            onPressed: m => {
                pressX = m.x
                moved = false
                vk.pressedDown()
            }
            onPositionChanged: m => {
                if (!pressed)
                    return
                if (Math.abs(m.x - pressX) > 3)
                    moved = true
                if (moved)
                    vk.dragged(m.x - pressX)
            }
            onReleased: {
                if (!moved && !doubled)
                    tapLater.restart()
                doubled = false
            }
            onDoubleClicked: {
                tapLater.stop()
                doubled = true
                vk.reset()
            }
            onWheel: w => {
                spun += w.angleDelta.y !== 0 ? w.angleDelta.y : w.angleDelta.x
                const n = spun > 0 ? Math.floor(spun / 120) : Math.ceil(spun / 120)
                if (n !== 0) {
                    spun -= n * 120
                    vk.stepped(n)
                }
            }
        }
        // A single press, once it is clear it is not the first of two.
        Timer {
            id: tapLater
            interval: 260
            onTriggered: vk.tapped()
        }
    }

    // —— AutoSync drives: while following leads, the keys it moves (play,
    // the entry, the time, the speed) sit in one green frame, a light
    // running along it, AutoSync's tag on its corner. It opens from the
    // AutoSync key's side when following starts and folds back when it
    // stops. Nothing in it moves; presses go through. ——
    Item {
        id: autoBand
        readonly property bool on: !!line.player && !!line.player.aiLeads
        // The keys' span, in the timeline's coordinates (re-read as they move).
        readonly property rect span: {
            topLine.width; topLine.x; topLine.y; playBox.x; nudgeUp.x; nudgeUp.width; line.width
            const a = line.mapFromItem(playBox, 0, 0)
            const b = line.mapFromItem(nudgeUp, nudgeUp.width, nudgeUp.height)
            return Qt.rect(a.x - 6, a.y - 4, b.x - a.x + 12, b.y - a.y + 8)
        }
        x: span.x
        y: span.y
        width: span.width
        height: span.height
        z: 50
        property real reveal: on ? 1 : 0
        Behavior on reveal { NumberAnimation { duration: autoBand.on ? 520 : 260; easing.type: Easing.OutCubic } }
        visible: reveal > 0.01
        // The tint and the frame, opening from the left.
        Rectangle {
            id: autoFrame
            width: Math.max(radius * 2, parent.width * autoBand.reveal)
            height: parent.height
            radius: Theme.radius + 3
            clip: true
            color: Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.07)
            border.width: 1.5
            border.color: Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.75)
            // A light running along it, again and again.
            Rectangle {
                id: sheen
                width: 90
                height: parent.height - 3
                y: 1.5
                opacity: 0.6
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 0.5; color: Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.22) }
                    GradientStop { position: 1; color: "transparent" }
                }
                NumberAnimation on x {
                    running: autoBand.on && autoBand.visible
                    loops: Animation.Infinite
                    from: -sheen.width
                    to: autoBand.width
                    duration: 2600
                    easing.type: Easing.InOutSine
                }
            }
        }
        // The tag riding the frame's top edge, at its left.
        Rectangle {
            x: 10
            y: -height / 2
            opacity: autoBand.reveal
            width: autoTag.implicitWidth + 10
            height: 13
            radius: 3
            color: Theme.ok
            Text {
                id: autoTag
                anchors.centerIn: parent
                text: "AUTO"
                font.pixelSize: 8
                font.weight: Font.Bold
                font.letterSpacing: 0.8
                color: Theme.bg
            }
        }
    }
}
