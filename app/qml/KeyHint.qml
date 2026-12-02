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
    // How far it hangs past the corner (negative: over it).
    property real hangX: -10
    property real hangY: -7
    property bool lit: false
    anchors.left: parent ? parent.right : undefined
    anchors.leftMargin: hangX
    anchors.bottom: parent ? parent.top : undefined
    anchors.bottomMargin: hangY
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
