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
// 全览 + (− = \ too) and 缩放同步's link, then how long a jump dissolves. Then the rows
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
    // The library and the effects, out over the picture or not; their keys
    // are at the line's two ends.
    property bool libraryOut: false
    property bool effectsOut: false
    signal toggleLibrary()
    signal toggleEffects()
    readonly property int mainRowHeight: rowHeight
    readonly property int rowGap: 6

    // Where the host puts the board's keys, at the left of the top line
    // (`keysInset` in from the rows' left edge), so they share it with the
    // timeline's own keys.
    readonly property Item keysHost: keysSlot
    // Where the host puts 声学追踪 (its three keys, ⚙ and what it hears):
    // the middle of the line, as wide as is left.
    readonly property Item followHost: followLine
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

        // —— Everything on one line: the library's key; play, 跳至 and the
        // time; 声学追踪 (the host's, it takes what width is left); the
        // speed; 置顶; the board's keys (the host's: the cameras, the lock,
        // 撤回 and ✓, the sound, the output, ＋); 循环 or 单次; 渐变; the
        // effects' key. The keys act on the active row (the one track). ——
        RowLayout {
            id: topLine
            readonly property var row: line.activeItem
            Layout.fillWidth: true
            Layout.preferredHeight: line.topLineHeight
            spacing: 6
            IconButton {
                implicitWidth: 30
                implicitHeight: 28
                iconName: "panel-left"
                active: line.libraryOut
                tip: (line.libraryOut ? "收起媒体库" : "媒体库") + "（" + (Qt.platform.os === "osx" ? "⌘B" : "Ctrl+B") + "）"
                onClicked: line.toggleLibrary()
            }
            Item { implicitWidth: 2 }
            PlayKey {
                iconName: !!topLine.row && topLine.row.playing ? "pause" : "play"
                lit: !!topLine.row && topLine.row.playing
                enabled: !!topLine.row && topLine.row.canPlay
                tip: !!topLine.row && topLine.row.playing ? "暂停" : "播放"
                onClicked: topLine.row.togglePlay()
            }
            PlayKey {
                iconName: "play-from"
                enabled: line.canJump
                tip: "跳至：从光标处播放，并把画面升到最上层（回车）"
                onClicked: line.jump()
            }
            Text {
                Layout.preferredWidth: 104
                readonly property var r: topLine.row
                text: r && r.playClip ? (r.clips.length > 1 ? r.playClip.n + " · " : "")
                                        + line.clock(r.position, true) + " / " + line.clock(r.playClip.entry.duration, false)
                      : r && r.clips.length ? "—" : ""
                font.pixelSize: Theme.sizeXs
                font.features: { "tnum": 1 }
                color: r && r.canSeek ? Theme.body : Theme.muted
                elide: Text.ElideRight
            }
            Item {
                id: followLine
                Layout.fillWidth: true
                Layout.minimumWidth: 260
                Layout.fillHeight: true
            }
            // The speed, a reading: dragged sideways or wheeled to change it
            // (a percent a notch), double-clicked back to the entry's own,
            // pressed for its bar.
            ValueKey {
                id: speedKey
                readonly property var r: topLine.row
                enabled: !!r && r.canTempo
                ink: !!r && r.bending ? Theme.warn : !!r && r.shown ? Theme.text : Theme.faint
                text: r ? "×" + r.speed.toFixed(3) + "  " + line.signed(r.speed) : "×1.000"
                tip: "速度：左右拖动或滚轮调（每格 1%），双击回原速，点一下出滑块"
                onDragged: d => r.setSpeedTo(base + d * 0.0005)
                onPressedDown: base = r ? r.setting : 1
                onStepped: n => r.nudgeSpeed(n * 0.01)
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
            // The track's layer floated to the top on the board and chosen
            // there; ink while it is on top there.
            TextButton {
                readonly property bool on: !!topLine.row && topLine.row.onTopBoard
                implicitHeight: 26
                leftPadding: 8
                rightPadding: 10
                outlined: !on
                primary: on
                font.pixelSize: Theme.sizeXs
                iconName: "arrow-up-to-line"
                text: "置顶"
                enabled: !!topLine.row
                onClicked: line.bringUp(topLine.row.key)
                ToolTip.visible: hovered
                ToolTip.delay: 600
                ToolTip.text: "画面在画板上浮到最上层并选中，好调整大小和位置（在画外时铺满画面）；实时模式下观众立刻看到，确认后上屏时按 ✓ 才上屏（直接上屏也可按 [）"
            }
            // The board's keys (the host's).
            Item {
                id: keysSlot
                readonly property Item keys: children.length ? children[0] : null
                Layout.fillHeight: true
                Layout.preferredWidth: keys ? keys.implicitWidth : 0
                implicitHeight: keys ? keys.implicitHeight : 0
            }
            // What happens after the last entry: an icon.
            IconButton {
                implicitWidth: 28
                implicitHeight: 28
                iconSize: 14
                iconName: !!topLine.row && topLine.row.loop ? "refresh" : "arrow-right-to-line"
                enabled: !!topLine.row
                tip: !!topLine.row && topLine.row.loop ? "循环播放：放完最后一个素材后从第一个重来（点一下改为单次）"
                                                      : "单次：放完最后一个素材后停在最后一帧（点一下改为循环播放）"
                onClicked: topLine.row.flipLoop()
            }
            // 渐变, the one dissolve: 上屏, [ and every jump, by hand or by
            // acoustic tracking, this long; 0 cuts straight. A reading like
            // the speed: dragged or wheeled (50 ms a notch), double-clicked
            // to 0, pressed for its bar.
            ValueKey {
                id: fadeKey
                iconName: "blend"
                enabled: !!line.player
                readonly property int ms: line.player ? line.player.fadeMs : 400
                ink: ms > 0 ? Theme.body : Theme.faint
                text: (ms / 1000).toFixed(2) + " s"
                tip: "渐变：上屏（空格）、[ / ] 直接上屏，以及手动和声学追踪的跳转都用这个时长；左右拖动或滚轮调，双击归零，点一下出滑块"
                property real base: 400
                function set(v) {
                    line.player.fadeMs = Math.max(0, Math.min(5000, Math.round(v / 50) * 50))
                }
                onPressedDown: base = ms
                onDragged: d => set(base + d * 10)
                onStepped: n => set(ms + n * 50)
                onReset: set(0)
                onTapped: fadePop.open()
                Popup {
                    id: fadePop
                    y: -height - 6
                    x: fadeKey.width - width
                    width: 220
                    padding: 10
                    margins: 8
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                    background: Rectangle {
                        radius: Theme.radiusLg
                        color: Theme.raised
                        border.width: 1
                        border.color: Theme.line
                    }
                    contentItem: Seek {
                        implicitHeight: 24
                        from: 0
                        to: 5000
                        stepSize: 50
                        snapMode: Slider.SnapAlways
                        value: fadeKey.ms
                        onMoved: fadeKey.set(value)
                    }
                }
            }
            IconButton {
                implicitWidth: 30
                implicitHeight: 28
                iconName: "sparkles"
                active: line.effectsOut
                tip: line.effectsOut ? "收起效果和表情" : "效果和表情"
                onClicked: line.toggleEffects()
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
                width: parent.width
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

    // A play key: a rounded plate, ink while `lit`.
    component PlayKey: IconButton {
        property bool lit: false
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 32
        implicitHeight: 26
        iconSize: 14
        icon.color: !enabled ? Theme.faint : lit ? Theme.bg : Theme.text
        background: Rectangle {
            radius: Theme.radius
            color: parent.lit ? (parent.hovered ? Theme.body : Theme.text)
                 : parent.down ? Theme.selected : parent.hovered && parent.enabled ? Theme.hover : Theme.inset
            Behavior on color { ColorAnimation { duration: 90 } }
        }
    }

    // A reading that is set in place: dragged sideways (dragged(pixels)
    // since pressedDown()), wheeled (stepped(notches)), double-clicked
    // (reset()), or pressed once (tapped(), for its bar).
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
            ToolTip.visible: containsMouse && !pressed && vk.tip.length > 0
            ToolTip.delay: 600
            ToolTip.text: vk.tip
        }
        // A single press, once it is clear it is not the first of two.
        Timer {
            id: tapLater
            interval: 260
            onTriggered: vk.tapped()
        }
    }
}
