import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Controls.impl

// Text action with an optional icon, on the control tone. `primary` is the one
// ink-filled key per region; `outlined` draws its edge instead of a fill, for a
// key that must read as one at a glance; `flat` has no plate until hovered.
Button {
    id: control
    property string iconName
    property bool primary: false
    property bool outlined: false
    // The widest text this key ever shows: it keeps that width whatever it
    // says now, so the keys beside it never move.
    property string widest: ""
    readonly property color contentColor: !enabled ? Theme.faint : primary ? Theme.bg : Theme.text
    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset,
                            Math.max(implicitContentWidth, widest ? (iconName ? icon.width + spacing : 0) + Math.ceil(wideText.advanceWidth) + 1 : 0)
                            + leftPadding + rightPadding)
    TextMetrics {
        id: wideText
        font: control.font
        text: control.widest
    }
    implicitHeight: Theme.control
    leftPadding: iconName ? 10 : 12
    rightPadding: 12
    spacing: 6
    font.pixelSize: Theme.sizeSm
    font.weight: primary ? Font.DemiBold : Font.Medium
    icon.source: iconName ? "icons/" + iconName + ".svg" : ""
    icon.width: 14
    icon.height: 14
    icon.color: contentColor
    contentItem: IconLabel {
        spacing: control.spacing
        display: control.display
        icon: control.icon
        text: control.text
        font: control.font
        color: control.contentColor
    }
    // Flat: a plate under the pointer only. Else a Bezel, inked when primary.
    background: Item {
        implicitWidth: 56
        Rectangle {
            anchors.fill: parent
            visible: control.flat && !control.primary
            radius: Theme.radius
            color: control.down ? Theme.selected : control.hovered && control.enabled ? Theme.hover : "transparent"
            Behavior on color { ColorAnimation { duration: 90 } }
        }
        Bezel {
            anchors.fill: parent
            visible: !control.flat || control.primary
            opacity: control.enabled ? 1 : 0.45
            on: control.primary
            down: control.down
            hovered: control.hovered && control.enabled
        }
    }
}
