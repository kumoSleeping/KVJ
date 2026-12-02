import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import KVJ

// The window's top bar: on macOS it is the title bar itself, beside the
// window's own keys (`inset` leaves them room) and it moves the window; where
// the system keeps its title bar it sits under it. What is going on at
// the left; at the right the light or
// dark look. (No name: the window is KVJ.)
Rectangle {
    id: top
    // Dark blue, so it is told from the picture it floats over.
    color: Theme.dark ? "#0b2447" : "#cfe0f5"

    // Room the window's keys take at the left, and the system title bar's
    // height, when the bar stands in for it.
    property real inset: 0
    property real titleHeight: 0
    readonly property bool unified: titleHeight > 0
    // What is going on, in a word or two, and whether it is live.
    property string status: ""
    property bool live: false

    // Something of it is open (关于, the report): it stays out meanwhile.
    readonly property bool holding: about.visible || report.visible || prefsPop.visible
    // Where the board puts its view size, beside 关于 and the look key.
    readonly property alias zoomSlot: zoomSlot

    implicitHeight: unified ? Math.max(32, titleHeight) : 36

    // The bare bar moves the window and zooms it on a double-click, as a title bar does.
    MouseArea {
        anchors.fill: parent
        enabled: top.unified
        onPressed: top.Window.window.startSystemMove()
        onDoubleClicked: {
            const w = top.Window.window
            w.visibility = w.visibility === Window.Maximized ? Window.Windowed : Window.Maximized
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: top.unified && top.inset > 0 ? top.inset + 14 : 16
        anchors.rightMargin: 8
        spacing: 10

        // What is going on: listening, following, projecting.
        Rectangle {
            visible: top.status.length > 0
            implicitWidth: statusText.implicitWidth + 22
            implicitHeight: 20
            radius: 10
            color: Theme.inset
            Rectangle {
                id: dot
                x: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 6
                height: 6
                radius: 3
                color: top.live ? Theme.danger : Theme.muted
                SequentialAnimation on opacity {
                    running: top.live && top.visible
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.35; duration: 700; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                    onStopped: dot.opacity = 1
                }
            }
            Text {
                id: statusText
                x: 18
                anchors.verticalCenter: parent.verticalCenter
                text: top.status
                font.pixelSize: Theme.sizeXs
                font.weight: Font.Medium
                color: Theme.body
            }
        }
        Item { Layout.fillWidth: true }

        // The board's view size (Composer puts its − bar + here).
        Item {
            id: zoomSlot
            implicitWidth: childrenRect.width
            implicitHeight: 26
        }
        // Version, updates and logs; a dot when a newer release is out or one
        // is downloaded and waits for the restart.
        IconButton {
            id: aboutKey
            implicitWidth: 28
            implicitHeight: 26
            iconName: about.newer || about.ready ? "circle-arrow-up" : "info"
            tip: about.ready ? "新版本 v" + about.job.version + " 已就绪，重启即可更新"
                : about.fetching ? "正在下载新版本 v" + about.job.version
                : about.newer ? "有新版本 v" + Engine.update.latest + " 待下载" : "关于 · 更新 · 日志"
            active: about.visible
            onClicked: about.visible ? about.close() : about.open()
            Rectangle {
                visible: about.newer || about.ready
                x: parent.width - 9
                y: 3
                width: 7
                height: 7
                radius: 3.5
                color: Theme.text
                border.width: 1.5
                border.color: Theme.raised
            }
            About {
                id: about
                x: aboutKey.width - width
                y: aboutKey.height + 6
                onReport: report.open()
            }
        }
        // 设置: the top bar out all the while or only at the pointer, the
        // keys' hints on or off.
        IconButton {
            id: prefsKey
            implicitWidth: 28
            implicitHeight: 26
            iconName: "sliders"
            tip: "设置"
            active: prefsPop.visible
            onClicked: prefsPop.visible ? prefsPop.close() : prefsPop.open()
            Popup {
                id: prefsPop
                x: prefsKey.width - width
                y: prefsKey.height + 6
                width: 260
                padding: 14
                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                background: Rectangle {
                    radius: Theme.radiusLg
                    color: Theme.raised
                    border.width: 1
                    border.color: Theme.line
                }
                contentItem: ColumnLayout {
                    spacing: 10
                    Caption { text: "顶栏" }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [{ on: false, label: "自动隐藏" }, { on: true, label: "常驻" }]
                            TextButton {
                                required property var modelData
                                Layout.fillWidth: true
                                text: modelData.label
                                primary: Prefs.topBarPinned === modelData.on
                                outlined: !primary
                                onClicked: Prefs.topBarPinned = modelData.on
                            }
                        }
                    }
                    Caption {
                        Layout.topMargin: 4
                        text: "快捷键角标"
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [{ on: true, label: "显示" }, { on: false, label: "关闭" }]
                            TextButton {
                                required property var modelData
                                Layout.fillWidth: true
                                text: modelData.label
                                primary: Prefs.keyHints === modelData.on
                                outlined: !primary
                                onClicked: Prefs.keyHints = modelData.on
                            }
                        }
                    }
                }
            }
        }
        IconButton {
            implicitWidth: 28
            implicitHeight: 26
            iconName: Theme.dark ? "sun" : "moon"
            tip: Theme.dark ? "切换到浅色" : "切换到深色"
            onClicked: Theme.toggle()
        }
    }

    ReportDialog {
        id: report
        parent: top.Window.window ? top.Window.window.contentItem : top
    }
}
