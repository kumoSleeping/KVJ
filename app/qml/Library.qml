import QtCore
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Controls.impl
import QtQuick.Layouts
import KVJ

// The column at the window's left, as wide as the one at its right: the
// folders on this computer (added with the folder key, or dropped on it),
// with their videos and pictures, each folder opened and closed by its row
// and all of them closed at once by the key at the top. Nothing is kept here
// of its own: a picture goes straight onto the board (dragged there, or a
// double-click puts it in the middle), as one pasted (⌘V) or dragged in from
// elsewhere does; videos only onto a track: its left half replaces what is
// on it, its right half adds after it (Timeline). Rows are chosen as in a
// file manager (⌘-click, Ctrl elsewhere, adds one; ⇧-click a run in one
// folder); a drag that starts on a chosen row takes all the chosen ones.
//
//   composer  the board (Composer): where a picture is posted
//   app       the window (Main): placing on tracks, the drag's stand-in
Item {
    id: lib

    property var composer
    property var app

    readonly property var filters: ["*.mp4", "*.m4v", "*.mkv", "*.mov", "*.webm",
                                    "*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.svg", "*.bmp"]
    function isVideo(url) {
        return /\.(mp4|m4v|mkv|mov|webm)$/i.test(url)
    }
    function isImage(url) {
        return /\.(png|jpe?g|gif|webp|svg|bmp)$/i.test(url)
    }

    // The folders added (file URLs), and those opened or closed by hand.
    property var roots: []
    property var opened: ({})
    Settings {
        id: store
        category: "library"
        property string roots: "[]"
        property string opened: "{}"
    }
    function saveRoots(list) {
        roots = list
        store.roots = JSON.stringify(list)
    }
    Component.onCompleted: {
        try {
            roots = JSON.parse(store.roots)
            opened = JSON.parse(store.opened)
        } catch (e) {
            roots = []
            opened = {}
        }
        // The first time: the folders the videos already in KVJ are in.
        if (!roots.length && app)
            saveRoots(app.libraryFolders())
    }
    // Every folder closed (one open), or else every root folder opened.
    readonly property bool anyOpen: roots.some(r => isOpen(r, true))
    function foldAll() {
        const next = {}
        if (!anyOpen)
            for (const r of roots)
                next[r] = true
        else
            for (const r of roots)
                next[r] = false
        opened = next
        store.opened = JSON.stringify(next)
    }
    function isOpen(url, root) {
        return opened[url] !== undefined ? opened[url] : root
    }
    function setOpen(url, on) {
        const next = Object.assign({}, opened)
        next[url] = on
        opened = next
        store.opened = JSON.stringify(next)
    }
    function placedTracks(url) {
        return app ? app.placedTracksOf(url) : []
    }
    // What this file's entries share with another on their track ("": nothing).
    function alikeOf(url) {
        const said = []
        for (const e of (app ? app.entriesByUrl[url] || [] : []))
            if (Engine.alike[e.id] && said.indexOf(Engine.alike[e.id]) < 0)
                said.push(Engine.alike[e.id])
        return said.join("\n")
    }

    // —— Choosing and dragging rows ——
    // The chosen files, URL to true, in the order chosen.
    property var selected: ({})
    property var anchor: null
    readonly property var chosen: Object.keys(selected)
    function choose(url, model, index, modifiers) {
        const add = (modifiers & Qt.ControlModifier) || (modifiers & Qt.MetaModifier)
        if ((modifiers & Qt.ShiftModifier) && anchor && anchor.model === model) {
            const next = {}
            const lo = Math.min(anchor.index, index), hi = Math.max(anchor.index, index)
            for (let i = lo; i <= hi; ++i)
                if (!model.get(i, "fileIsDir"))
                    next[String(model.get(i, "fileUrl"))] = true
            selected = next
            return
        }
        if (add) {
            const next = Object.assign({}, selected)
            if (next[url])
                delete next[url]
            else
                next[url] = true
            selected = next
        } else {
            selected = { [url]: true }
        }
        anchor = { model: model, index: index }
    }
    function beginDrag(url, at) {
        const urls = selected[url] ? chosen : [url]
        if (!selected[url])
            choose(url, null, -1, 0)
        const name = decodeURIComponent(url.substring(url.lastIndexOf("/") + 1))
        app.fileDragBegin(urls, urls.length > 1 ? name + " 等 " + urls.length + " 个" : name, at)
    }
    // A double-click: a video onto the first empty track (else after the
    // first's), a picture onto the board, in the middle.
    function use(url) {
        const urls = selected[url] ? chosen : [url]
        const pictures = urls.filter(isImage)
        if (pictures.length)
            composer.postImages(pictures)
        const videos = urls.filter(isVideo)
        if (videos.length)
            app.filesAnywhere(videos)
    }
    Shortcut {
        sequence: "Esc"
        enabled: lib.chosen.length > 0 && lib.visible
        onActivated: lib.selected = {}
    }

    // —— 提前分析 ——
    // Videos' sound analysed ahead, into the caches on disk (Engine.analyse):
    // placed on a track while following, one so done is followed within
    // seconds, and nothing of it is held in memory meanwhile. A green dot
    // before a row says it is done, an amber one that it is under way.
    readonly property var analysis: Engine.analysis
    readonly property bool analysing: !!analysis.running
    readonly property string analysingUrl: analysis.currentUrl || ""
    function analyse(urls) {
        const videos = urls.filter(isVideo)
        if (videos.length)
            Engine.analyse(videos)
    }

    function folderMenu(url, root, item, x, y) {
        menu.url = url
        menu.root = root
        menu.popup(item, x, y)
    }
    PopMenu {
        id: menu
        property string url: ""
        property bool root: false
        PopAction {
            text: "提前分析这个文件夹里的视频"
            onTriggered: Engine.analyse([menu.url])
        }
        PopAction {
            enabled: menu.root
            text: "从列表移除这个文件夹（文件不动）"
            onTriggered: lib.saveRoots(lib.roots.filter(r => r !== menu.url))
        }
    }
    function fileMenu(url, item, x, y) {
        fileMenuBox.urls = selected[url] ? chosen : [url]
        fileMenuBox.popup(item, x, y)
    }
    PopMenu {
        id: fileMenuBox
        property var urls: []
        readonly property int videos: urls.filter(lib.isVideo).length
        PopAction {
            enabled: fileMenuBox.videos > 0
            text: fileMenuBox.videos > 1 ? "提前分析选中的 " + fileMenuBox.videos + " 个视频" : "提前分析这个视频"
            onTriggered: lib.analyse(fileMenuBox.urls)
        }
    }
    FolderDialog {
        id: folderDialog
        title: "添加文件夹"
        onAccepted: {
            const url = String(selectedFolder)
            if (lib.roots.indexOf(url) < 0)
                lib.saveRoots(lib.roots.concat([url]))
        }
    }

    implicitWidth: 228

    // —— 媒体库: the folders on this computer ——
    Item {
        anchors.fill: parent

        RowLayout {
            id: filesHead
            width: parent.width
            height: 26
            Heading {
                Layout.fillWidth: true
                text: "媒体库"
            }
            IconButton {
                implicitWidth: 26
                implicitHeight: 26
                iconName: lib.anyOpen ? "chevrons-down-up" : "chevrons-up-down"
                enabled: lib.roots.length > 0
                tip: lib.anyOpen ? "全部收起" : "全部展开"
                onClicked: lib.foldAll()
            }
            IconButton {
                implicitWidth: 26
                implicitHeight: 26
                iconName: "sparkles"
                enabled: lib.roots.length > 0
                tip: "提前分析：把媒体库里全部视频的声音（跟随用的特征、波形、BPM）先算好存到硬盘，"
                     + "演出时放上轨道几秒就能跟随，也不占内存。已分析的前面亮绿点；也可以右键文件夹或视频单独分析"
                onClicked: Engine.analyse(lib.roots)
            }
            IconButton {
                implicitWidth: 26
                implicitHeight: 26
                iconName: "folder-plus"
                tip: "添加一个文件夹（里面的视频和图片都列在这里，不会复制）"
                onClicked: folderDialog.open()
            }
        }
        // While analysing: which file, how many are left, and a key to stop.
        RowLayout {
            id: analysisRow
            y: filesHead.height + 2
            width: parent.width
            height: visible ? 28 : 0
            visible: lib.analysing || (lib.analysis.failed || 0) > 0
            spacing: 4
            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 6
                width: 6
                height: 6
                radius: 3
                color: lib.analysing ? Theme.warn : Theme.danger
            }
            Text {
                Layout.fillWidth: true
                readonly property string name: {
                    const c = lib.analysis.current || ""
                    return c.substring(Math.max(c.lastIndexOf("/"), c.lastIndexOf("\\")) + 1)
                }
                readonly property int gone: (lib.analysis.done || 0) + (lib.analysis.failed || 0)
                text: lib.analysing ? "提前分析 " + (gone + 1) + "/" + (gone + (lib.analysis.waiting || 0) + 1)
                                      + (name ? " · " + name : "")
                                    : lib.analysis.failed + " 个没能分析"
                font.pixelSize: Theme.sizeXs
                color: Theme.muted
                elide: Text.ElideMiddle
                HoverHandler { id: analysisHover }
                ToolTip.visible: analysisHover.hovered && !!lib.analysis.error
                ToolTip.delay: 300
                ToolTip.text: lib.analysis.error || ""
            }
            TextButton {
                visible: lib.analysing
                text: "停止"
                onClicked: Engine.stopAnalysis()
            }
        }
        Flickable {
            y: filesHead.height + 4 + analysisRow.height
            width: parent.width
            height: parent.height - y
            contentHeight: tree.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            Column {
                id: tree
                // (Inside a folder `lib` is its own property.)
                readonly property Item owner: lib
                width: parent.width
                Repeater {
                    model: lib.roots
                    LibraryFolder {
                        required property string modelData
                        lib: tree.owner
                        url: modelData
                        name: {
                            const p = decodeURIComponent(modelData.replace(/\/+$/, ""))
                            return p.substring(p.lastIndexOf("/") + 1)
                        }
                        root: true
                    }
                }
            }
            Text {
                visible: lib.roots.length === 0
                y: 8
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "点右上角的文件夹键，或把文件夹拖到这里，放视频和图片的文件夹就列在这里（不会复制）"
                font.pixelSize: Theme.sizeXs
                color: Theme.faint
            }
        }
    }

    // Folders dropped here from elsewhere are added (files dropped are not:
    // a picture goes onto the board, a video onto a track).
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: drop => {
            if (drop.source || !drop.hasUrls)
                return
            const add = Array.prototype.slice.call(drop.urls).map(u => String(u))
                .filter(u => u.startsWith("file:") && !lib.isVideo(u) && !lib.isImage(u) && Engine.isFolder(u))
                .map(u => u.replace(/\/+$/, ""))
                .filter(u => lib.roots.indexOf(u) < 0)
            if (add.length) {
                lib.saveRoots(lib.roots.concat(add))
                drop.acceptProposedAction()
            }
        }
    }
}
