import QtQuick
import QtQuick.Controls.Basic

// A compact icon key: muted ink, full ink when hovered or `active`, faint when
// not available; a soft plate under the pointer.
ToolButton {
    id: control
    property string iconName
    property string tip
    property bool active: false
    // A Bezel round it (a key standing alone on a line of framed keys).
    property bool framed: false
    property int iconSize: 16
    implicitWidth: Theme.control
    implicitHeight: Theme.control
    padding: 0
    icon.source: iconName ? "icons/" + iconName + ".svg" : ""
    icon.width: iconSize
    icon.height: iconSize
    icon.color: enabled ? (hovered || active ? Theme.text : Theme.muted) : Theme.faint
    background: Item {
        Rectangle {
            anchors.fill: parent
            visible: !control.framed
            radius: Theme.radius
            color: control.down ? Theme.selected : control.hovered || control.active ? Theme.hover : "transparent"
            Behavior on color { ColorAnimation { duration: 90 } }
        }
        Bezel {
            anchors.fill: parent
            visible: control.framed
            opacity: control.enabled ? 1 : 0.45
            down: control.down || control.active
            hovered: control.hovered
        }
    }
}
