pragma Singleton
import QtCore
import QtQuick

// KDJ's design tokens (src/design.css): neutral ink on quiet surfaces, dark
// (GitHub's dark look) unless the operator chooses light with the key at the
// top right. The window is one plain ground (`bg`, the same tone as what
// floats over it, `raised`): no boxes of another tone, the keys drawn
// straight on it, a hairline (`line`) or space keeping regions apart; the
// controls' own plates (`inset`) are barely off it. Red only for what is about to cut the projected picture.
QtObject {
    id: theme

    // "dark" or "light"; "" (never chosen) is dark.
    property string scheme: ""
    // `--look light|dark` at start shows that look without keeping it (for
    // snapshots).
    readonly property string forced: {
        const args = Qt.application.arguments
        const at = args.indexOf("--look")
        return at >= 0 && at + 1 < args.length ? args[at + 1] : ""
    }
    readonly property bool dark: forced ? forced === "dark" : scheme !== "light"
    function toggle() {
        scheme = dark ? "light" : "dark"
    }
    property Settings store: Settings {
        category: "look"
        property alias scheme: theme.scheme
    }

    // Dark: GitHub's dark default (canvas #0d1117, subtle #161b22, borders
    // #30363d, fg #e6edf3 / muted #8b949e, its green, red and amber).
    readonly property color bg: dark ? "#0d1117" : "#ffffff"
    readonly property color raised: dark ? "#0d1117" : "#ffffff"
    readonly property color inset: dark ? "#161b22" : "#f6f6f8"
    readonly property color text: dark ? "#e6edf3" : "#1c1c1e"
    readonly property color body: dark ? "#c9d1d9" : "#3a3a3c"
    readonly property color muted: dark ? "#8b949e" : "#6e6e73"
    readonly property color faint: dark ? "#6e7681" : "#a1a1a6"
    readonly property color line: dark ? "#30363d" : "#e6e6ea"
    readonly property color hover: dark ? "#1c2128" : "#efeff2"
    // A chosen row: a touch deeper than hover.
    readonly property color selected: dark ? "#262c36" : "#e8e8ed"
    readonly property color warn: dark ? "#d29922" : "#f59e0b"
    // Done, ready (a status light, a video analysed ahead).
    readonly property color ok: dark ? "#3fb950" : "#30a46c"
    readonly property color danger: dark ? "#f85149" : "#e5484d"
    // Under what floats over the canvas (the Sets drawer, popups).
    readonly property color shadow: dark ? "#8c010409" : "#24000000"

    readonly property int size: 14
    readonly property int sizeSm: 13
    readonly property int sizeXs: 12
    readonly property int sizeLg: 15
    readonly property int row: 34
    readonly property int control: 30
    readonly property int radius: 7
    readonly property int radiusLg: 12
    readonly property int gap: 12
    readonly property int pad: 14
    // Motion: a press or hover answers at once, a panel moves in a breath.
    readonly property int quick: 160
    readonly property int calm: 360
}
