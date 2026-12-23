pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

ShellRoot {
    id: root

    // Keep these tables in sync with apply.sh (it rejects out-of-range indexes).
    property var themes: ["syn-beige","syn-Broadcast","syn-mellow","syn-Ocean","IC_Orange_PPL","Gruvbox","syn-rose-pine","syn-Tango","Tomorrow","syn-green","traffic","syn-mellow-darkmode"]
    property var themeNames: ["Beige","Dark","Purple","Blue","Orange","Gruvbox","Kirby","Moondrop","Winter","Green","Destiny 2","Purple(darkmode)"]
    property var wallpapers: ["Flowers.png","darkPlants.jpg","pinkRose.jpg","bluesky.jpg","TrainPath.png","Arch_retro.png","kirby.jpg","Moondrop_white.jpg","winter.jpg","leaves.jpg","thats_it.jpg","black_oled.jpg"]
    property var accentColors: ["#d8c8b3","#888888","#f0a0c0","#a1cdf3","#fed79d","#d8c8b3","#fdcbe6","#FB443C","#FDE094","#8c9180","#C0884B","#f0a0c1"]

    property int selectedIdx: -1
    property int currentIdx: -1
    property string statusMsg: ""
    property bool isApplying: false
    property int applyingIdx: -1

    readonly property string fontFam: "Inter"
    readonly property int gridCols: 4

    property string accentColor: {
        let idx = root.selectedIdx >= 0 ? root.selectedIdx : root.currentIdx;
        if (idx >= 0 && idx < root.accentColors.length) return root.accentColors[idx];
        return "#fed79d";
    }
    property string accentFg: {
        let c = root.accentColor;
        if (!c || c.length < 7) return "white";
        let r = parseInt(c.slice(1, 3), 16) / 255;
        let g = parseInt(c.slice(3, 5), 16) / 255;
        let b = parseInt(c.slice(5, 7), 16) / 255;
        let l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        return l > 0.58 ? "#171717" : "#ffffff";
    }

    function contrastFg(hex) {
        if (!hex || hex.length < 7) return "#ffffff";
        let r = parseInt(hex.slice(1, 3), 16) / 255;
        let g = parseInt(hex.slice(3, 5), 16) / 255;
        let b = parseInt(hex.slice(5, 7), 16) / 255;
        let l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        return l > 0.58 ? "#171717" : "#ffffff";
    }

    // Per-output scaling matching media-player
    function scaleFor(screenName) {
        const v = parseFloat(Quickshell.env("QUICKSHELL_UI_SCALE") || "");
        if (!isNaN(v) && v > 0.4 && v < 2.0) return v;
        if (!screenName) return 1.0;
        if (/^(eDP|LVDS|DSI)/i.test(String(screenName))) return 1.0;
        let hasInternal = false;
        let targetScreen = null;
        for (let i = 0; i < Quickshell.screens.length; ++i) {
            const s = Quickshell.screens[i];
            if (/^(eDP|LVDS|DSI)/i.test(String(s.name || ""))) hasInternal = true;
            if (s.name === screenName) targetScreen = s;
        }
        if (!hasInternal) return 1.0;
        if (targetScreen && (targetScreen.width >= 2560 || targetScreen.height >= 1440)) return 1.0;
        return 0.75;
    }
    readonly property string activeScreenName: (win.screen && win.screen.name) || (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "")
    readonly property real uiScale: scaleFor(activeScreenName)
    function px(v) { return Math.round(v * uiScale); }

    readonly property string xdgConfig: {
        let xdg = Quickshell.env("XDG_CONFIG_HOME");
        if (!xdg || xdg === "null" || xdg === "") xdg = (Quickshell.env("HOME") || "") + "/.config";
        return xdg;
    }
    property string wallpaperDir: Quickshell.shellPath("../../hypr/Wallpapers")
    property string wallpaperFallbackDir: xdgConfig + "/hypr/Wallpapers"
    property string applyScript: Quickshell.shellPath("apply.sh")
    property string ghosttyConfig: xdgConfig + "/ghostty/config"

    function shellQuote(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }

    Process {
        id: detectProc
        command: ["bash", "-c", "grep -E '^[[:space:]]*theme[[:space:]]*=' " + root.shellQuote(root.ghosttyConfig) + " | tail -n1 | cut -d= -f2- | xargs"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                let cur = text.trim();
                for (let i = 0; i < root.themes.length; i++) {
                    if (root.themes[i] === cur) {
                        root.currentIdx = i;
                        root.selectedIdx = i;
                        root.statusMsg = root.themeNames[i];
                        return;
                    }
                }
                if (cur !== "") root.statusMsg = cur;
            }
        }
    }

    property string applyError: ""
    Process {
        id: applyProc
        stdout: StdioCollector { onStreamFinished: { if (text.trim() !== "") root.statusMsg = text.trim(); } }
        stderr: StdioCollector { onStreamFinished: { if (text.trim() !== "") root.applyError = text.trim(); } }
        onExited: code => {
            root.isApplying = false;
            if (code === 0) {
                root.currentIdx = root.applyingIdx;
                root.statusMsg = "✓ Applied " + root.themeNames[root.applyingIdx];
            } else {
                root.statusMsg = root.applyError !== "" ? "✗ " + root.applyError : "✗ Failed (" + code + ")";
            }
        }
    }

    function applyTheme(idx) {
        if (idx < 0 || idx >= root.themes.length || root.isApplying) return;
        root.applyingIdx = idx;
        root.applyError = "";
        root.isApplying = true;
        root.statusMsg = "Applying " + root.themeNames[idx] + "…";
        applyProc.command = ["bash", root.applyScript, String(idx)];
        applyProc.running = true;
    }

    function moveSelection(delta) {
        const count = root.themes.length;
        if (count === 0) return;
        if (root.selectedIdx < 0) {
            root.selectedIdx = root.currentIdx >= 0 ? root.currentIdx : 0;
            return;
        }
        let next = root.selectedIdx + delta;
        if (next < 0) next = 0;
        if (next >= count) next = count - 1;
        root.selectedIdx = next;
    }

    function quitApp() { Qt.quit(); }

    FloatingWindow {
        id: win
        title: "Theme Selector"
        implicitWidth: root.px(880)
        implicitHeight: root.px(560)
        color: "transparent"
        minimumSize: Qt.size(root.px(700), root.px(440))

        HyprlandFocusGrab {
            id: grab
            windows: [win]
            active: true
            onCleared: root.quitApp()
        }

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Escape) {
                    root.quitApp();
                    e.accepted = true;
                } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                    if (root.selectedIdx >= 0) root.applyTheme(root.selectedIdx);
                    e.accepted = true;
                } else if (e.key === Qt.Key_Left) {
                    root.moveSelection(-1);
                    e.accepted = true;
                } else if (e.key === Qt.Key_Right) {
                    root.moveSelection(1);
                    e.accepted = true;
                } else if (e.key === Qt.Key_Up) {
                    root.moveSelection(-root.gridCols);
                    e.accepted = true;
                } else if (e.key === Qt.Key_Down) {
                    root.moveSelection(root.gridCols);
                    e.accepted = true;
                }
            }
        }

        // Main card matching MediaCard.qml aesthetic
        Rectangle {
            anchors.fill: parent
            radius: root.px(16)
            color: Qt.rgba(0.09, 0.09, 0.09, 0.88)
            border.color: root.accentColor
            border.width: Math.max(1, root.px(2))
            Behavior on border.color { ColorAnimation { duration: 250; easing.type: Easing.OutCubic } }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: root.px(16)
                spacing: root.px(12)

                // Minimal header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.px(10)

                    Rectangle {
                        width: root.px(10)
                        height: root.px(10)
                        radius: root.px(5)
                        color: root.accentColor
                        Behavior on color { ColorAnimation { duration: 250 } }
                    }

                    Text {
                        text: "Themes"
                        font.family: root.fontFam
                        font.pixelSize: root.px(15)
                        font.weight: Font.DemiBold
                        color: "#ffffff"
                    }

                    Text {
                        text: root.statusMsg !== "" ? "\u{2022}  " + root.statusMsg : ""
                        font.family: root.fontFam
                        font.pixelSize: root.px(12)
                        color: root.statusMsg.startsWith("✓") ? "#98c379"
                             : root.statusMsg.startsWith("✗") ? "#e06c75"
                             : "#a0a0a0"
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    // Circular close button matching MediaCard.qml
                    Rectangle {
                        width: root.px(26)
                        height: root.px(26)
                        radius: root.px(13)
                        color: closeArea.containsMouse ? Qt.alpha("#e06c75", 0.25) : "transparent"
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Text {
                            anchors.centerIn: parent
                            text: "\u{2715}"
                            font.family: root.fontFam
                            font.pixelSize: root.px(12)
                            color: closeArea.containsMouse ? "#e06c75" : "#a0a0a0"
                        }
                        MouseArea {
                            id: closeArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.quitApp()
                        }
                    }
                }

                // Minimalist rounded wallpaper grid
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: root.gridCols
                    rowSpacing: root.px(10)
                    columnSpacing: root.px(10)

                    Repeater {
                        model: root.themes.length
                        delegate: Item {
                            id: cardItem
                            required property int index
                            readonly property bool isSelected: root.selectedIdx === index
                            readonly property bool isCurrent: root.currentIdx === index
                            readonly property bool isHovered: cardMa.containsMouse
                            readonly property string cardAccent: root.accentColors[index]

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredHeight: root.px(130)

                            ClippingRectangle {
                                id: tileClip
                                anchors.fill: parent
                                radius: root.px(12)
                                color: Qt.rgba(1, 1, 1, 0.05)

                                Image {
                                    id: wpImg
                                    anchors.fill: parent
                                    source: "file://" + encodeURI(root.wallpaperDir + "/" + root.wallpapers[cardItem.index])
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    smooth: true
                                    scale: cardItem.isHovered ? 1.04 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                    onStatusChanged: {
                                        if (status !== Image.Error) return;
                                        let fb = "file://" + encodeURI(root.wallpaperFallbackDir + "/" + root.wallpapers[cardItem.index]);
                                        if (source.toString() !== fb) source = fb;
                                    }
                                }

                                Text {
                                    visible: wpImg.status === Image.Error
                                    anchors.centerIn: parent
                                    text: root.wallpapers[cardItem.index]
                                    color: "#7a7a82"
                                    font.family: root.fontFam
                                    font.pixelSize: root.px(10)
                                }

                                // Soft bottom scrim for crisp title legibility
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: parent.height * 0.52
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
                                        GradientStop { position: 1.0; color: Qt.rgba(0.05, 0.05, 0.06, 0.82) }
                                    }
                                }

                                // Subtle dark tint when unselected and not hovered
                                Rectangle {
                                    anchors.fill: parent
                                    color: Qt.rgba(0, 0, 0, cardItem.isSelected || cardItem.isHovered ? 0.0 : 0.14)
                                    Behavior on color { ColorAnimation { duration: 180 } }
                                }

                                // Top-right badges: "Active" pill & selection check
                                Row {
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: root.px(8)
                                    spacing: root.px(6)

                                    Rectangle {
                                        visible: cardItem.isCurrent
                                        height: root.px(20)
                                        width: activeLabel.implicitWidth + root.px(14)
                                        radius: root.px(10)
                                        color: Qt.rgba(0.09, 0.09, 0.09, 0.78)
                                        border.color: Qt.rgba(1, 1, 1, 0.18)
                                        border.width: 1
                                        Text {
                                            id: activeLabel
                                            anchors.centerIn: parent
                                            text: "Active"
                                            color: "#ffffff"
                                            font.family: root.fontFam
                                            font.pixelSize: root.px(10)
                                            font.weight: Font.Medium
                                        }
                                    }

                                    Rectangle {
                                        visible: cardItem.isSelected
                                        width: root.px(20)
                                        height: root.px(20)
                                        radius: root.px(10)
                                        color: cardItem.cardAccent
                                        Text {
                                            anchors.centerIn: parent
                                            text: "\u{2713}"
                                            color: root.contrastFg(cardItem.cardAccent)
                                            font.family: root.fontFam
                                            font.pixelSize: root.px(11)
                                            font.bold: true
                                        }
                                    }
                                }

                                // Bottom overlay: accent dot + theme name
                                RowLayout {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: root.px(10)
                                    spacing: root.px(7)

                                    Rectangle {
                                        Layout.preferredWidth: root.px(9)
                                        Layout.preferredHeight: root.px(9)
                                        radius: root.px(5)
                                        color: cardItem.cardAccent
                                        border.color: Qt.rgba(0, 0, 0, 0.4)
                                        border.width: 1
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: root.themeNames[cardItem.index]
                                        color: "#ffffff"
                                        font.family: root.fontFam
                                        font.pixelSize: root.px(12)
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                }
                            }

                            // Crisp rounded border overlay
                            Rectangle {
                                anchors.fill: parent
                                radius: root.px(12)
                                color: "transparent"
                                border.color: cardItem.isSelected
                                    ? cardItem.cardAccent
                                    : (cardItem.isHovered ? Qt.rgba(1, 1, 1, 0.35) : Qt.rgba(1, 1, 1, 0.08))
                                border.width: cardItem.isSelected ? Math.max(2, root.px(2)) : 1
                                Behavior on border.color { ColorAnimation { duration: 180 } }
                            }

                            MouseArea {
                                id: cardMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectedIdx = cardItem.index
                                onDoubleClicked: root.applyTheme(cardItem.index)
                            }
                        }
                    }
                }

                // Minimal footer row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.px(10)

                    Text {
                        Layout.fillWidth: true
                        text: root.selectedIdx >= 0
                            ? "Selected: " + root.themeNames[root.selectedIdx] + "  \u{2022}  Double-click or Enter to apply"
                            : "Arrows to browse  \u{2022}  Double-click or Enter to apply"
                        font.family: root.fontFam
                        font.pixelSize: root.px(11)
                        color: "#7a7a82"
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        height: root.px(32)
                        width: applyRow.implicitWidth + root.px(28)
                        radius: root.px(16)
                        color: {
                            if (root.selectedIdx < 0 || root.isApplying) return Qt.rgba(1, 1, 1, 0.10);
                            return applyArea.containsMouse ? Qt.lighter(root.accentColor, 1.14) : root.accentColor;
                        }
                        opacity: root.selectedIdx < 0 || root.isApplying ? 0.55 : 1.0
                        Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        Row {
                            id: applyRow
                            anchors.centerIn: parent
                            spacing: root.px(6)
                            Text {
                                text: root.isApplying ? "Applying…" : "Apply"
                                font.family: root.fontFam
                                font.pixelSize: root.px(12)
                                font.weight: Font.DemiBold
                                color: root.selectedIdx < 0 || root.isApplying ? "#a0a0a0" : root.accentFg
                            }
                        }

                        MouseArea {
                            id: applyArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: root.selectedIdx >= 0 && !root.isApplying
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.applyTheme(root.selectedIdx)
                        }
                    }
                }
            }
        }
    }
}
