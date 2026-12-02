import QtQuick

// A key's name hung outside the top right corner of what it does, the one
// way every key hint is shown: a moment when Prefs.flash(name) is called
// (the shortcut used, or the thing done another way), while `pressed`
// and a moment after, or all the while `held`. Off with Prefs.keyHints.
KeyTag {
    id: hint
    property string name: ""
    property bool held: false
    property bool pressed: false
    // Its right edge this far past the corner's, its foot this far down
    // over the top edge: it stays over what it names, not its neighbour.
    property real outX: 4
    property real dropY: 7
    // Or beside it at its right, foot to foot, this far off (a thin thing:
    // the cursor's head).
    property bool beside: false
    property real gapX: 3
    property bool lit: false
    x: parent ? (beside ? parent.width + gapX : parent.width - width + outX) : 0
    y: parent ? (beside ? parent.height - height : dropY - height) : 0
    z: 60
    implicitHeight: 14
    size: 9
    tint: Theme.text
    ink: Theme.bg
    readonly property bool shown: Prefs.keyHints && (held || pressed || lit)
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: hint.shown ? 60 : 260 } }
    function flash() {
        lit = true
        linger.restart()
    }
    onPressedChanged: if (!pressed) flash()
    Timer {
        id: linger
        interval: 1200
        onTriggered: hint.lit = false
    }
    Connections {
        target: Prefs
        enabled: hint.name !== ""
        function onFlashed(n) {
            if (n === hint.name)
                hint.flash()
        }
    }
}
