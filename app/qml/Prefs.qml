pragma Singleton
import QtCore
import QtQuick

// The window's own preferences (顶栏 settings key), kept between runs, and
// the key hints' one voice: a key used by its shortcut, its mouse twin, or a
// drag that does what the key does, calls flash(name) and the KeyHint of
// that name shows the key a moment.
QtObject {
    id: prefs
    // The keys' names, hung a moment at what they do (KeyHint).
    property bool keyHints: true
    // The top bar stays out (else it comes out when the pointer reaches its row).
    property bool topBarPinned: false

    signal flashed(string name)
    function flash(name) {
        if (keyHints)
            flashed(name)
    }

    property Settings store: Settings {
        category: "prefs"
        property alias keyHints: prefs.keyHints
        property alias topBarPinned: prefs.topBarPinned
    }
}
