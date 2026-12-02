import QtQuick

// A key's name on a small plate, the key that does what is shown beside it
// (Enter by an armed cursor, Tab by the board's ✓).
Rectangle {
    id: tag
    property string text: ""
    property color tint: Theme.text
    property int size: 10
    property color ink: "white"
    implicitWidth: label.implicitWidth + 8
    implicitHeight: 16
    width: implicitWidth
    height: implicitHeight
    radius: 4
    color: Qt.rgba(tint.r, tint.g, tint.b, 0.9)
    Text {
        id: label
        anchors.centerIn: parent
        text: tag.text
        font.pixelSize: tag.size
        font.weight: Font.DemiBold
        color: tag.ink
    }
}
