import QtQuick
import KVJ

// The gap between two blocks of the window, dragged to size them: `value`
// is the size it changes (the side's width, the timeline's height), `sign`
// which way a drag grows it. moved(value) while dragging; a double-click
// asks for reset() (the size given back to the window). A short grip shows
// in it under the pointer.
Item {
    id: split

    property bool vertical: true
    property real value: 0
    property real sign: 1
    signal moved(real value)
    signal reset()

    Rectangle {
        anchors.centerIn: parent
        width: split.vertical ? 4 : 48
        height: split.vertical ? 48 : 4
        radius: 2
        color: area.pressed ? Theme.text : Theme.muted
        opacity: area.containsMouse || area.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.quick } }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: split.vertical ? Qt.SplitHCursor : Qt.SplitVCursor
        property real base: 0
        property real from: 0
        function along(m) {
            const p = mapToItem(null, m.x, m.y)
            return split.vertical ? p.x : p.y
        }
        onPressed: m => {
            base = split.value
            from = along(m)
        }
        onPositionChanged: m => {
            if (pressed)
                split.moved(base + split.sign * (along(m) - from))
        }
        onDoubleClicked: split.reset()
    }
}
