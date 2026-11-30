import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import KVJ

// The reactions as a row under the effects', left to right, as in Google
// Meet, the first ten with their key (Q to P) in a corner: the pointer on one
// plays it, a press sends one (the key bounces), held it sends a stream from
// along the foot of the screen, and swept along the row the stream changes
// to the one under the pointer. Swept off the row (onto the effects, say) it
// keeps the last one: it never reaches past its own keys. The row scrolls
// sideways where it does not fit. The ⋯ key at its end orders them (dragging
// the keys while it is on).
Item {
    id: rail

    // Dragging the keys changes their order while this is on.
    property bool editing: false

    readonly property int count: Live.reactions.length
    property int gap: 3
    // One size always, as the effects'; a row longer than its room scrolls
    // sideways.
    property int key: 36
    property real scroll: 0
    readonly property real maxScroll: Math.max(0, keys.width - view.width)
    onMaxScrollChanged: scroll = Math.min(scroll, maxScroll)

    implicitWidth: keys.implicitWidth + 6 + menuKey.implicitWidth + 2 * (18 + 2)
    implicitHeight: key

    Connections {
        target: Live
        function onReactionPressed(index) {
            const k = faces.itemAt(index)
            if (k)
                k.pop()
        }
    }

    Item {
        id: view
        // Between ‹ and ›, ending at a key's edge, never through one.
        x: backKey.width + 2
        readonly property real room: parent.width - menuKey.width - 6 - 2 * (backKey.width + 2)
        width: Math.max(rail.key, Math.floor((room + rail.gap) / (rail.key + rail.gap)) * (rail.key + rail.gap) - rail.gap)
        height: rail.key
        clip: true
        Row {
            id: keys
            x: -rail.scroll
            height: parent.height
            spacing: rail.gap
            Repeater {
                id: faces
                model: Live.reactions
                Item {
                    id: face
                    required property var modelData
                    required property int index
                    readonly property bool hot: sweep.hot === index
                    width: rail.key
                    height: rail.key
                    // Sent: a quick squeeze and a ring going out.
                    function pop() {
                        bounce.restart()
                        ring.restart()
                    }
                    Rectangle {
                        id: plate
                        anchors.fill: parent
                        radius: Theme.radius
                        color: face.hot && sweep.pressed ? Theme.selected : face.hot ? Theme.hover : "transparent"
                        border.width: rail.editing ? 1 : 0
                        border.color: Theme.line
                        Behavior on color { ColorAnimation { duration: 90 } }
                        SequentialAnimation on scale {
                            id: bounce
                            running: false
                            NumberAnimation { to: 0.82; duration: 60; easing.type: Easing.OutQuad }
                            NumberAnimation { to: 1; duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 }
                        }
                    }
                    Rectangle {
                        id: ringShape
                        anchors.centerIn: parent
                        width: parent.width
                        height: parent.height
                        radius: Theme.radius + 2
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.text
                        opacity: 0
                        ParallelAnimation {
                            id: ring
                            NumberAnimation { target: ringShape; property: "scale"; from: 0.9; to: 1.35; duration: 320; easing.type: Easing.OutCubic }
                            NumberAnimation { target: ringShape; property: "opacity"; from: 0.5; to: 0; duration: 320; easing.type: Easing.OutCubic }
                        }
                    }
                    AnimatedImage {
                        anchors.centerIn: parent
                        width: Math.round(rail.key * 0.7)
                        height: width
                        source: "emoji/" + face.modelData.file + ".webp"
                        cache: false
                        paused: !face.hot
                        scale: plate.scale * (face.hot && sweep.pressed ? 1.1 : face.hot ? 1.2 : 1)
                        Behavior on scale { enabled: !bounce.running; NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                        // At rest it shows the frame that stands for it. WebP
                        // frames are reached only one after another from the start.
                        function rest() {
                            currentFrame = 0
                            for (let i = 1; i <= (face.modelData.still || 0); ++i)
                                currentFrame = i
                        }
                        onPausedChanged: if (paused) rest()
                        onFrameCountChanged: if (paused) rest()
                    }
                    // Its key, for the first ten.
                    Text {
                        x: 3
                        y: 1
                        visible: false
                        text: Live.reactionKeys[face.index] || ""
                        font.pixelSize: rail.key < 30 ? 7 : 8
                        color: Theme.muted
                    }
                }
            }
        }

        MouseArea {
            id: sweep
            x: keys.x
            width: keys.width
            height: parent.height
            hoverEnabled: true
            preventStealing: true
            cursorShape: rail.editing ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.PointingHandCursor
            // The key under the pointer (-1 between and beyond them); held, the
            // one under it while it is over the row, else the last one.
            property int held: -1
            readonly property int hot: {
                const step = rail.key + rail.gap
                const at = Math.floor(mouseX / step)
                const over = mouseY >= 0 && mouseY < height
                if (pressed)
                    return over ? Math.max(0, Math.min(rail.count - 1, at)) : held
                if (!containsMouse || mouseX - at * step > rail.key)
                    return -1
                return at < rail.count ? at : -1
            }
            // A press may move `hot` before onPressed: one send for it either way.
            // While ordering, the one held moves to where the pointer is.
            onHotChanged: {
                if (!pressed || hot < 0 || hot === held)
                    return
                if (rail.editing)
                    Live.moveReaction(held, hot)
                else
                    send()
                held = hot
            }
            function send() {
                if (hot < 0 || rail.editing)
                    return
                Live.react(Live.reactions[hot].glyph)
                const k = faces.itemAt(hot)
                if (k)
                    k.pop()
            }
            onPressed: {
                if (held !== hot) {
                    held = hot
                    send()
                }
            }
            onReleased: held = -1
            onCanceled: held = -1
            Timer {
                interval: 160
                repeat: true
                running: sweep.pressed && !rail.editing
                onTriggered: sweep.send()
            }
            onWheel: wheel => {
                const dy = wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y : wheel.angleDelta.y / 120 * 36
                const dx = wheel.pixelDelta.x !== 0 ? wheel.pixelDelta.x : wheel.angleDelta.x / 120 * 36
                const d = Math.abs(dx) > Math.abs(dy) ? dx : dy
                rail.scroll = Math.max(0, Math.min(rail.maxScroll, rail.scroll - d))
            }
        }
    }

    // ‹ and ›: a page back or on, the keys sliding over; faint at an end.
    function page(dir) {
        const step = Math.max(rail.key + rail.gap, view.width + rail.gap)
        paging.to = Math.max(0, Math.min(rail.maxScroll, rail.scroll + dir * step))
        paging.restart()
    }
    NumberAnimation {
        id: paging
        target: rail
        property: "scroll"
        duration: 220
        easing.type: Easing.OutCubic
    }
    IconButton {
        id: backKey
        x: 0
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: 18
        implicitHeight: rail.key
        iconSize: 12
        iconName: "chevron-left"
        enabled: rail.scroll > 0.5
        tip: "上一页"
        onClicked: rail.page(-1)
    }
    IconButton {
        id: onKey
        x: view.x + view.width + 2
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: 18
        implicitHeight: rail.key
        iconSize: 12
        iconName: "chevron-right"
        enabled: rail.scroll < rail.maxScroll - 0.5
        tip: "下一页"
        onClicked: rail.page(1)
    }

    // ⋯: the order.
    IconButton {
        id: menuKey
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: 22
        implicitHeight: rail.key
        iconName: rail.editing ? "check" : "ellipsis"
        active: rail.editing || reactMenu.visible
        tip: rail.editing ? "完成排序" : "表情：排序"
        onClicked: rail.editing ? rail.editing = false : reactMenu.popup(menuKey, menuKey.width - reactMenu.implicitWidth, -reactMenu.implicitHeight - 4)
    }
    PopMenu {
        id: reactMenu
        implicitWidth: 200
        PopAction {
            text: "调整顺序（拖动）"
            onTriggered: rail.editing = true
        }
        PopAction {
            text: "恢复默认顺序"
            enabled: Live.reactionOrder.length > 0
            onTriggered: Live.resetReactions()
        }
    }
}
