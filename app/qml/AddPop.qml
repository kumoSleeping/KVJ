import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Controls.impl
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Shapes
import KVJ

// 素材: the panel the key at the track's end opens, above it. At the top 视频
// or 贴图, and 文件 and 文件夹 (the system's pickers; a folder brings what is
// in it and the folders in it); at the left, large, what was
// used, newest first, in groups by when (今天, 昨天, 这周, 这个月, 更早), a
// frame of each and its name, a dot after the name (green: a video analysed,
// its sound ready for following; amber: being analysed). A click chooses one
// (⌘ or Ctrl: one more; ⇧: a run), a group's 全选 chooses all of it, and a
// group's 移除 takes all of it off the list. Dragged, a tile (or all those
// chosen, when it is one of them) goes onto the track or the picture, as
// from the Finder; a double-click does the first thing it can. At the right,
// narrow, what to do with those chosen: 追加 (after what is on the track),
// 替换 (in place of all of it), 贴图 (onto the picture, in the middle), 从列表
// 移除, then 相机 and 文字, which need no choosing.
//
//   app       the window (Main): recentItems, entries, noteRecent(),
//             forgetRecent(), dropFilesOn(), fileDragBegin/Move/End
//   composer  the board (Composer): postImages(), openCameras(), openWords()
Popup {
    id: pop
    property var app: null
    property var composer: null

    width: 720
    // As wide as six tiles of about 190 a row, the actions and the margins:
    // the host sizes it by the window up to this.
    readonly property real widest: 6 * 190 + 76 + 12 + 1 + 18 + 12
    // As tall whatever is listed: the groups scroll inside.
    height: 480
    padding: 0
    margins: 8
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
    background: Rectangle {
        radius: Theme.radiusLg
        color: Theme.raised
        border.width: 1
        border.color: Theme.line
    }
    // While a tile is dragged out it stays (it holds the press) but unseen.
    property bool carrying: false
    opacity: carrying ? 0 : 1

    // "video" or "image": what the tiles are.
    property string kind: "video"
    // The URLs chosen, in the order chosen, and the last one clicked (for ⇧).
    property var chosen: []
    property string anchorUrl: ""
    onOpened: {
        chosen = []
        carrying = false
    }
    onKindChanged: chosen = []

    function isVideo(url) {
        return /\.(mp4|m4v|mkv|mov|webm)$/i.test(url)
    }
    function isImage(url) {
        return /\.(png|jpe?g|gif|webp|svg|bmp)$/i.test(url)
    }
    function nameOf(url) {
        return decodeURIComponent(url.substring(url.lastIndexOf("/") + 1))
    }
    function ofKind(u) {
        return kind === "video" ? isVideo(u) : isImage(u)
    }
    readonly property var items: app ? app.recentItems.filter(r => ofKind(r.url)) : []
    readonly property var list: items.map(r => r.url)
    readonly property int videoCount: app ? app.recentItems.filter(r => isVideo(r.url)).length : 0
    readonly property int imageCount: app ? app.recentItems.filter(r => isImage(r.url)).length : 0
    // The groups by when, each { name, urls }, the empty left out.
    readonly property var groups: {
        const day = new Date()
        day.setHours(0, 0, 0, 0)
        const today = day.getTime()
        const bounds = [
            { name: "今天", from: today },
            { name: "昨天", from: today - 86400000 },
            { name: "这周", from: today - 6 * 86400000 },
            { name: "这个月", from: today - 29 * 86400000 },
            { name: "更早", from: -Infinity }
        ]
        const out = bounds.map(b => ({ name: b.name, urls: [] }))
        for (const r of items) {
            const at = r.at || 0
            const i = at > 0 ? bounds.findIndex(b => at >= b.from) : bounds.length - 1
            out[i].urls.push(r.url)
        }
        return out.filter(g => g.urls.length > 0)
    }
    // Each library entry by its file's URL (a video's length and path).
    readonly property var entryAt: {
        const out = {}
        for (const e of (app ? app.entries : []))
            out[String(Engine.fileUrl(e.path))] = e
        return out
    }
    // The file under way and those waiting, by URL.
    readonly property var analysing: {
        const a = Engine.analysis || {}
        const out = {}
        for (const f of (a.files || []))
            out[String(Engine.fileUrl(f.path))] = true
        for (const p of (a.queued || []))
            out[String(Engine.fileUrl(p))] = true
        return out
    }

    function choose(url, modifiers) {
        const at = chosen.indexOf(url)
        if (modifiers & Qt.ShiftModifier && anchorUrl) {
            const a = list.indexOf(anchorUrl), b = list.indexOf(url)
            if (a >= 0 && b >= 0) {
                const run = list.slice(Math.min(a, b), Math.max(a, b) + 1)
                chosen = chosen.concat(run.filter(u => chosen.indexOf(u) < 0))
                return
            }
        }
        anchorUrl = url
        if (modifiers & (Qt.ControlModifier | Qt.MetaModifier))
            chosen = at >= 0 ? chosen.filter(u => u !== url) : chosen.concat([url])
        else
            chosen = at >= 0 && chosen.length === 1 ? [] : [url]
    }
    function chooseAll(urls) {
        const all = urls.every(u => chosen.indexOf(u) >= 0)
        chosen = all ? chosen.filter(u => urls.indexOf(u) < 0) : chosen.concat(urls.filter(u => chosen.indexOf(u) < 0))
    }
    // What the right column does, with `urls` (the chosen by default).
    function append(urls) {
        const videos = (urls || chosen).filter(isVideo)
        if (!videos.length)
            return
        app.dropFilesOn(videos, 0, true)
        close()
    }
    function replace(urls) {
        const videos = (urls || chosen).filter(isVideo)
        if (!videos.length)
            return
        app.dropFilesOn(videos, 0, false)
        close()
    }
    function post(urls) {
        const pictures = (urls || chosen).filter(isImage)
        if (!pictures.length)
            return
        composer.postImages(pictures)
        app.noteRecent(pictures)
        close()
    }
    function forget(urls) {
        urls = urls || chosen
        if (!urls.length)
            return
        app.forgetRecent(urls)
        chosen = chosen.filter(u => urls.indexOf(u) < 0)
    }
    // A tile dragged out: it, or all those chosen when it is one of them.
    function dragOut(url, at) {
        const urls = chosen.indexOf(url) >= 0 ? chosen.slice() : [url]
        carrying = true
        app.fileDragBegin(urls, urls.length > 1 ? nameOf(urls[0]) + " 等 " + urls.length + " 个" : nameOf(url), at)
    }
    function dragOn(at) {
        app.entryDragMove(at)
    }
    function dragEnd() {
        const urls = chosen
        app.entryDragEnd(true)
        carrying = false
        close()
    }
    // Files from the system's picker: listed first, chosen, on the tab of
    // their kind.
    function took(urls) {
        urls = Array.prototype.slice.call(urls || []).map(u => String(u)).filter(u => isVideo(u) || isImage(u))
        if (!urls.length)
            return
        app.noteRecent(urls)
        kind = urls.some(isVideo) ? "video" : "image"
        chosen = urls.filter(u => ofKind(u))
        open()
    }

    // Files or folders dragged in from elsewhere while it is open: onto the
    // list and chosen, never through it onto the picture or the track.
    function tookDropped(urls) {
        urls = Array.prototype.slice.call(urls || []).map(u => String(u))
        const folders = urls.filter(u => Engine.isFolder(u))
        took(urls.filter(u => folders.indexOf(u) < 0).concat(Engine.mediaIn(folders).map(u => String(u))))
    }

    contentItem: Item {
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // —— The tiles, by when ——
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: 10
            Layout.rightMargin: 8
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                // 视频 | 贴图
                Rectangle {
                    implicitWidth: tabs.implicitWidth + 4
                    implicitHeight: 30
                    radius: Theme.radius
                    color: Theme.inset
                    Row {
                        id: tabs
                        anchors.centerIn: parent
                        spacing: 2
                        Repeater {
                            model: [
                                { kind: "video", label: "视频", icon: "film" },
                                { kind: "image", label: "贴图", icon: "image" }
                            ]
                            AbstractButton {
                                id: tab
                                required property var modelData
                                readonly property bool on: pop.kind === modelData.kind
                                readonly property int count: modelData.kind === "video" ? pop.videoCount : pop.imageCount
                                implicitWidth: tabRow.implicitWidth + 24
                                implicitHeight: 26
                                hoverEnabled: true
                                onClicked: pop.kind = modelData.kind
                                background: Rectangle {
                                    radius: Theme.radius - 2
                                    color: tab.on ? Theme.text : tab.hovered ? Theme.hover : "transparent"
                                    Behavior on color { ColorAnimation { duration: 90 } }
                                }
                                contentItem: Item {
                                    Row {
                                        id: tabRow
                                        anchors.centerIn: parent
                                        spacing: 5
                                        ColorImage {
                                            anchors.verticalCenter: parent.verticalCenter
                                            source: "icons/" + tab.modelData.icon + ".svg"
                                            sourceSize: Qt.size(13, 13)
                                            color: tabText.color
                                        }
                                        Text {
                                            id: tabText
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: tab.modelData.label + (tab.count ? "  " + tab.count : "")
                                            font.pixelSize: Theme.sizeXs
                                            font.weight: tab.on ? Font.DemiBold : Font.Normal
                                            font.features: { "tnum": 1 }
                                            color: tab.on ? Theme.bg : tab.hovered ? Theme.text : Theme.muted
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                // How many are chosen, while some are.
                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    text: pop.chosen.length ? "已选 " + pop.chosen.length : ""
                    font.pixelSize: Theme.sizeXs
                    font.features: { "tnum": 1 }
                    color: Theme.text
                }
                TextButton {
                    iconName: "file-plus"
                    text: "文件"
                    onClicked: picker.open()
                }
                TextButton {
                    iconName: "folder-open"
                    text: "文件夹"
                    onClicked: folderPicker.open()
                }
            }

            // —— The analysis, always on a line of its own: what is under way
            // (its share done, how many wait), else how many of the list's
            // videos are analysed; and 自动分析 (every video on the list, after
            // those on the timeline, which always are), off at first ——
            Rectangle {
                id: analysisLine
                Layout.fillWidth: true
                implicitHeight: 30
                radius: Theme.radius
                color: Theme.inset
                readonly property var a: Engine.analysis || {}
                readonly property var now: (a.files || [])[0] || null
                readonly property int waiting: (a.queued || []).length + Math.max(0, (a.files || []).length - 1)
                readonly property var videos: pop.app ? pop.app.recentItems.map(r => r.url).filter(pop.isVideo) : []
                readonly property int analysedCount: {
                    Engine.analysedRevision
                    return videos.filter(u => Engine.isAnalysed(u)).length
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 4
                    spacing: 8
                    // Under way: a pie of the file read so far; else a dot,
                    // green once every one is analysed.
                    Item {
                        implicitWidth: 14
                        implicitHeight: 14
                        Shape {
                            visible: !!analysisLine.now
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            readonly property real f: analysisLine.now ? analysisLine.now.fraction || 0 : 0
                            ShapePath {
                                fillColor: "transparent"
                                strokeColor: Theme.faint
                                strokeWidth: 1.5
                                PathAngleArc { centerX: 7; centerY: 7; radiusX: 6; radiusY: 6; startAngle: 0; sweepAngle: 360 }
                            }
                            ShapePath {
                                fillColor: Theme.warn
                                strokeWidth: -1
                                startX: 7
                                startY: 7
                                PathAngleArc {
                                    centerX: 7; centerY: 7; radiusX: 4.5; radiusY: 4.5
                                    startAngle: -90
                                    sweepAngle: 360 * Math.max(0, Math.min(1, analysisLine.now ? analysisLine.now.fraction || 0 : 0))
                                    moveToStart: false
                                }
                                PathLine { x: 7; y: 7 }
                            }
                        }
                        Rectangle {
                            visible: !analysisLine.now
                            anchors.centerIn: parent
                            width: 7
                            height: 7
                            radius: 3.5
                            readonly property var line: analysisLine
                            color: line.videos.length > 0 && line.analysedCount === line.videos.length ? Theme.ok : Theme.faint
                        }
                    }
                    Text {
                        readonly property var line: analysisLine
                        Layout.fillWidth: true
                        text: line.now ? "正在分析 " + pop.nameOf(String(Engine.fileUrl(line.now.path))) + "  "
                                         + Math.round((line.now.fraction || 0) * 100) + "%"
                                         + (line.waiting > 0 ? "  · 还有 " + line.waiting + " 个" : "")
                            : line.videos.length === 0 ? "没有视频"
                            : line.analysedCount === line.videos.length ? "列表里的视频都分析好了"
                            : "已分析 " + line.analysedCount + " / " + line.videos.length
                        font.pixelSize: Theme.sizeXs
                        font.features: { "tnum": 1 }
                        color: line.now ? Theme.text : Theme.muted
                        elide: Text.ElideMiddle
                    }
                    Small {
                        text: pop.app && pop.app.autoAnalysisOn ? "自动分析：开" : "自动分析：关"
                        on: !!pop.app && pop.app.autoAnalysisOn
                        onClicked: pop.app.autoAnalysisOn = !pop.app.autoAnalysisOn
                    }
                }
            }

            ListView {
                id: groupList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 12
                boundsBehavior: Flickable.StopAtBounds
                model: pop.groups
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                // Two to six a row.
                readonly property int across: Math.max(2, Math.min(6, Math.floor(width / 150)))
                readonly property real tileW: Math.floor(width / across)
                readonly property real tileH: Math.round((tileW - 18) * 9 / 16) + 34
                delegate: Column {
                    id: group
                    required property var modelData
                    readonly property bool allChosen: modelData.urls.every(u => pop.chosen.indexOf(u) >= 0)
                    width: groupList.width
                    spacing: 4
                    // Its name and count, 全选 and 移除.
                    RowLayout {
                        width: parent.width
                        spacing: 4
                        Text {
                            text: group.modelData.name
                            font.pixelSize: Theme.sizeXs
                            font.weight: Font.DemiBold
                            color: Theme.body
                        }
                        Text {
                            Layout.fillWidth: true
                            text: group.modelData.urls.length
                            font.pixelSize: Theme.sizeXs
                            font.features: { "tnum": 1 }
                            color: Theme.faint
                        }
                        Small {
                            text: group.allChosen ? "取消全选" : "全选"
                            onClicked: pop.chooseAll(group.modelData.urls)
                        }
                        Small {
                            text: "移除这组"
                            risky: true
                            onClicked: pop.forget(group.modelData.urls)
                        }
                    }
                    Flow {
                        width: parent.width
                        Repeater {
                            model: group.modelData.urls
                            Tile {}
                        }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: groupList.count === 0
                    width: parent.width - 40
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: pop.kind === "video" ? "还没有用过的视频。点「文件」或「文件夹」，或把视频拖到时间线上"
                                               : "还没有用过的图片。点「文件」或「文件夹」，或把图片拖到画面上"
                    font.pixelSize: Theme.sizeSm
                    color: Theme.muted
                }
            }
        }

        Rectangle {
            Layout.fillHeight: true
            Layout.topMargin: 10
            Layout.bottomMargin: 10
            implicitWidth: 1
            color: Theme.line
        }

        // —— What to do: narrow ——
        ColumnLayout {
            // Its own width, not a share of what is left (a layout fills).
            Layout.fillWidth: false
            Layout.preferredWidth: 76
            Layout.fillHeight: true
            Layout.margins: 6
            Layout.topMargin: 10
            spacing: 2
            Act {
                iconName: "arrow-right-to-line"
                title: "追加"
                enabled: pop.kind === "video" && pop.chosen.length > 0
                onClicked: pop.append()
            }
            Act {
                iconName: "refresh"
                title: "替换"
                enabled: pop.kind === "video" && pop.chosen.length > 0
                onClicked: pop.replace()
            }
            Act {
                iconName: "image"
                title: "贴图"
                enabled: pop.kind === "image" && pop.chosen.length > 0
                onClicked: pop.post()
            }
            Act {
                iconName: "trash"
                title: "移除"
                risky: true
                enabled: pop.chosen.length > 0
                onClicked: pop.forget()
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 6
                Layout.bottomMargin: 6
                implicitHeight: 1
                color: Theme.line
            }
            Act {
                iconName: "camera"
                title: "相机"
                onClicked: {
                    const at = pop.parent
                    pop.close()
                    pop.composer.openCameras(at)
                }
            }
            Act {
                iconName: "message-square"
                title: "文字"
                onClicked: {
                    const at = pop.parent
                    pop.close()
                    pop.composer.openWords(at)
                }
            }
            Item { Layout.fillHeight: true }
        }
    }
        DropArea {
            anchors.fill: parent
            z: 10
            keys: ["text/uri-list"]
            onEntered: drag => {
                // Its own tiles carried out are not taken back.
                if (pop.carrying || !drag.hasUrls) {
                    drag.accepted = false
                    return
                }
                drag.accept(Qt.CopyAction)
            }
            onDropped: drop => {
                pop.tookDropped(drop.urls)
                drop.accept(Qt.CopyAction)
            }
        }
    }

    // One video or picture: a frame of it (a picture whole), its name and
    // after it its dot; chosen, outlined and numbered in the order chosen.
    component Tile: Item {
        id: cell
        required property var modelData
        readonly property string url: String(modelData)
        readonly property bool video: pop.isVideo(url)
        readonly property var entry: pop.entryAt[url] || null
        readonly property bool analysed: video && Engine.analysedRevision >= 0 && Engine.isAnalysed(url)
        readonly property bool under: video && !!pop.analysing[url]
        readonly property bool picked: pop.chosen.indexOf(url) >= 0
        width: groupList.tileW
        height: groupList.tileH
        Rectangle {
            anchors.fill: parent
            anchors.margins: 3
            radius: Theme.radius + 2
            color: cell.picked ? Theme.selected : press.containsMouse ? Theme.hover : "transparent"
            border.width: cell.picked ? 1.5 : 0
            border.color: Theme.text
            Behavior on color { ColorAnimation { duration: 90 } }
            Rectangle {
                id: thumb
                x: 6
                y: 6
                width: parent.width - 12
                height: Math.round(width * 9 / 16)
                radius: Theme.radius
                color: "#000000"
                clip: true
                // A video's poster: a frame with something in it (Poster.cpp).
                Image {
                    id: poster
                    visible: cell.video
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize: Qt.size(Math.round(thumb.width * 2), Math.round(thumb.height * 2))
                    source: cell.video ? "image://poster/" + encodeURIComponent(cell.url) : ""
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                }
                ColorImage {
                    visible: cell.video && poster.status !== Image.Ready
                    anchors.centerIn: parent
                    source: "icons/film.svg"
                    sourceSize: Qt.size(22, 22)
                    color: Theme.faint
                }
                Image {
                    visible: !cell.video
                    anchors.fill: parent
                    anchors.margins: 4
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    sourceSize: Qt.size(320, 180)
                    source: cell.video ? "" : cell.url
                }
                Rectangle {
                    visible: cell.picked
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 5
                    width: 18
                    height: 18
                    radius: 9
                    color: Theme.text
                    Text {
                        anchors.centerIn: parent
                        text: pop.chosen.indexOf(cell.url) + 1
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: Theme.bg
                    }
                }
            }
            Row {
                anchors.left: thumb.left
                anchors.top: thumb.bottom
                anchors.topMargin: 5
                spacing: 5
                Text {
                    id: cellName
                    width: Math.min(implicitWidth, thumb.width - (dot.visible ? 12 : 0))
                    text: pop.nameOf(cell.url)
                    font.pixelSize: Theme.sizeXs
                    color: cell.picked ? Theme.text : Theme.body
                    elide: Text.ElideMiddle
                }
                Rectangle {
                    id: dot
                    visible: cell.analysed || cell.under
                    anchors.verticalCenter: cellName.verticalCenter
                    width: 7
                    height: 7
                    radius: 3.5
                    color: cell.analysed ? Theme.ok : Theme.warn
                }
            }
        }
        // A click chooses, a double-click does, a drag carries it out.
        MouseArea {
            id: press
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: pop.carrying ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            property point from
            property bool moved: false
            onPressed: mouse => {
                from = Qt.point(mouse.x, mouse.y)
                moved = false
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return
                const at = mapToItem(null, mouse.x, mouse.y)
                if (!moved && Math.hypot(mouse.x - from.x, mouse.y - from.y) > 6) {
                    moved = true
                    pop.dragOut(cell.url, at)
                } else if (moved) {
                    pop.dragOn(at)
                }
            }
            onReleased: mouse => {
                if (moved)
                    pop.dragEnd()
                else
                    pop.choose(cell.url, mouse.modifiers)
                moved = false
            }
            onCanceled: {
                if (moved) {
                    pop.app.entryDragEnd(false)
                    pop.carrying = false
                }
                moved = false
            }
            onDoubleClicked: cell.video ? pop.append([cell.url]) : pop.post([cell.url])
        }
    }

    // A small word key on a group's line.
    component Small: AbstractButton {
        id: small
        property bool risky: false
        property bool on: false
        implicitWidth: smallText.implicitWidth + 14
        implicitHeight: 22
        hoverEnabled: true
        background: Rectangle {
            radius: Theme.radius - 2
            color: small.down ? Theme.selected : small.hovered ? Theme.hover : small.on ? Theme.selected : "transparent"
        }
        contentItem: Text {
            id: smallText
            text: small.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.sizeXs
            color: small.risky && small.hovered ? Theme.danger : small.on || small.hovered ? Theme.text : Theme.muted
        }
    }

    // One thing to do: its sign and its name, small.
    component Act: AbstractButton {
        id: act
        property string iconName
        property string title
        property bool risky: false
        Layout.fillWidth: true
        implicitHeight: 32
        hoverEnabled: true
        background: Rectangle {
            radius: Theme.radius
            color: act.down ? Theme.selected : act.hovered && act.enabled ? Theme.hover : "transparent"
            Behavior on color { ColorAnimation { duration: 90 } }
        }
        contentItem: RowLayout {
            spacing: 8
            ColorImage {
                Layout.leftMargin: 6
                source: "icons/" + act.iconName + ".svg"
                sourceSize: Qt.size(15, 15)
                color: !act.enabled ? Theme.faint : act.risky && act.hovered ? Theme.danger : Theme.text
            }
            Text {
                Layout.fillWidth: true
                text: act.title
                font.pixelSize: Theme.sizeSm
                color: !act.enabled ? Theme.faint : act.risky && act.hovered ? Theme.danger : Theme.text
                elide: Text.ElideRight
            }
        }
    }

    FileDialog {
        id: picker
        title: "加视频或图片"
        fileMode: FileDialog.OpenFiles
        nameFilters: ["视频和图片 (*.mp4 *.m4v *.mkv *.mov *.webm *.png *.jpg *.jpeg *.gif *.webp *.svg *.bmp)",
                      "视频 (*.mp4 *.m4v *.mkv *.mov *.webm)",
                      "图片 (*.png *.jpg *.jpeg *.gif *.webp *.svg *.bmp)"]
        onAccepted: pop.took(selectedFiles)
    }
    FolderDialog {
        id: folderPicker
        title: "加一个文件夹里的视频和图片"
        onAccepted: pop.took(Engine.mediaIn([selectedFolder]))
    }
}
