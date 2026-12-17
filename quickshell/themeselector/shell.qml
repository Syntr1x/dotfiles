pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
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
    property string statusMsg: "Select a theme"
    property bool isApplying: false
    // Reported on completion; may differ from selectedIdx if it moved mid-apply.
    property int applyingIdx: -1
    property string accentColor: {
        let idx = root.selectedIdx >= 0 ? root.selectedIdx : root.currentIdx;
        if (idx >= 0 && idx < root.accentColors.length) return root.accentColors[idx];
        return "#7aa2f7";
    }
    property string accentFg: {
        let c = root.accentColor;
        if (!c || c.length < 7) return "white";
        let r = parseInt(c.slice(1,3),16)/255, g = parseInt(c.slice(3,5),16)/255, b = parseInt(c.slice(5,7),16)/255;
        let l = 0.2126*r + 0.7152*g + 0.0722*b; // relative luminance
        return l > 0.58 ? "#121214" : "white";
    }

    // Per-output: only external screens below 1440p on a laptop (internal eDP/LVDS/DSI
    // panel present) shrink to 0.75; desktops, laptop panels & 1440p+ stay 1.0,
    // env forces global. Follows win.screen, so unplug/replug picks the
    // right size live.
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

    property color windowBg: Qt.tint("#1a1a1e", Qt.alpha(root.accentColor, 0.30))
    property color cardBg: Qt.tint("#23232a", Qt.alpha(root.accentColor, 0.18))
    property color cardSelectedBg: Qt.tint("#2e2a36", Qt.alpha(root.accentColor, 0.32))
    property color footerBg: Qt.tint("#24242a", Qt.alpha(root.accentColor, 0.20))
    property color closeBtnBg: Qt.tint("#23232a", Qt.alpha(root.accentColor, 0.14))
    property color closeBtnBgHover: Qt.tint("#2e2e36", Qt.alpha(root.accentColor, 0.26))
    property color subtleBorder: Qt.tint("#2e2e36", Qt.alpha(root.accentColor, 0.28))
    property color toggleOffBg: Qt.tint("#3a3a42", Qt.alpha(root.accentColor, 0.12))
    property color toggleOffBorder: Qt.tint("#4a4a52", Qt.alpha(root.accentColor, 0.18))
    property color mediaPlaceholderBg: Qt.tint("#121214", Qt.alpha(root.accentColor, 0.14))
    property string wallpaperDir: Quickshell.shellPath("../../hypr/Wallpapers")
    property string wallpaperFallbackDir: {
        let xdg = Quickshell.env("XDG_CONFIG_HOME");
        if (!xdg || xdg === "null" || xdg === "") xdg = (Quickshell.env("HOME") || "") + "/.config";
        return xdg + "/hypr/Wallpapers";
    }
    property string applyScript: Quickshell.shellPath("apply.sh")
    property string ghosttyConfig: {
        let xdg = Quickshell.env("XDG_CONFIG_HOME");
        return (xdg || (Quickshell.env("HOME") || "") + "/.config") + "/ghostty/config";
    }

    // Quote the path: spaces in $HOME/XDG must not split it.
    function shellQuote(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    Process {
        id: detectProc
        command: ["bash","-c","grep -E '^[[:space:]]*theme[[:space:]]*=' " + root.shellQuote(root.ghosttyConfig) + " | tail -n1 | cut -d= -f2- | xargs"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                let cur = text.trim()
                for (let i=0;i<root.themes.length;i++) if (root.themes[i]===cur){ root.currentIdx=i; root.selectedIdx=i; root.statusMsg = "Current: " + root.themeNames[i] + " ("+cur+")"; break }
                if (root.currentIdx==-1 && cur!=="") root.statusMsg = "Current: " + cur + " (custom)"
            }
        }
    }

    property string applyError: ""
    Process {
        id: applyProc
        stdout: StdioCollector { onStreamFinished: { if (text.trim() !== "") root.statusMsg = text.trim() } }
        stderr: StdioCollector { onStreamFinished: { if (text.trim() !== "") root.applyError = text.trim() } }
        onExited: code => {
            root.isApplying = false
            if (code === 0) {
                root.currentIdx = root.applyingIdx
                root.statusMsg = "✓ Applied " + root.themeNames[root.applyingIdx]
            } else {
                root.statusMsg = root.applyError !== "" ? "✗ " + root.applyError : "✗ Failed (code " + code + ")"
            }
        }
    }

    function applyTheme(idx) {
        if (idx < 0 || idx >= root.themes.length || root.isApplying) return
        root.applyingIdx = idx
        root.applyError = ""
        root.isApplying = true
        root.statusMsg = "Applying " + root.themeNames[idx] + "…"
        applyProc.command = ["bash", root.applyScript, String(idx)]
        applyProc.running = true
    }

    function quitApp() {
        Qt.quit()
    }

    FloatingWindow {
        id: win
        title: "Theme Selector"
        implicitWidth: root.px(1080)
        implicitHeight: root.px(760)
        color: "transparent"
        minimumSize: Qt.size(root.px(900), root.px(600))

        HyprlandFocusGrab {
            id: grab
            windows: [win]
            active: true
            onCleared: quitApp()
        }

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: (e) => {
                if (e.key===Qt.Key_Escape) { quitApp(); e.accepted=true }
                else if (e.key===Qt.Key_Return || e.key===Qt.Key_Enter) { if(root.selectedIdx>=0) applyTheme(root.selectedIdx); e.accepted=true }
            }
        }

        Rectangle {
            anchors.fill: parent
            color: root.windowBg
            radius: root.px(16)
            border.color: Qt.alpha(root.accentColor, 0.55)
            border.width: 1
            Behavior on color { ColorAnimation { duration: 350; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 300 } }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: root.px(18)
                spacing: root.px(14)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.px(12)
                    ColumnLayout {
                        spacing: root.px(4)
                        Text { text: "THEME SELECTOR"; color: root.accentColor; font.pixelSize: root.px(18); font.bold: true; font.family: "Inter"
                            Behavior on color { ColorAnimation { duration: 250 } } }
                        Text { text: root.statusMsg; color: root.statusMsg.startsWith("✓") ? "#98c379" : root.statusMsg.startsWith("✗") ? "#e06c75" : "#a0a0a8"; font.pixelSize: root.px(12); font.family: "Inter"; elide: Text.ElideRight; Layout.maximumWidth: root.px(760) }
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        width: root.px(36); height: root.px(36); radius: root.px(10); color: closeMa.containsMouse ? root.closeBtnBgHover : root.closeBtnBg; border.color: root.subtleBorder; border.width: 1
                        Behavior on color { ColorAnimation { duration: 200 } }
                        Behavior on border.color { ColorAnimation { duration: 250 } }
                        Text { anchors.centerIn: parent; text: "✕"; color: "#a0a0a8"; font.pixelSize: root.px(14) }
                        MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled:true; cursorShape: Qt.PointingHandCursor; onClicked: quitApp() }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: root.currentIdx>=0 ? "Current: " + root.themeNames[root.currentIdx] : "Current: —"; color: root.accentColor; font.pixelSize: root.px(11); font.family: "Inter"
                        Behavior on color { ColorAnimation { duration: 250 } } }
                    Item { Layout.fillWidth: true }
                    Text { text: root.selectedIdx>=0 ? "Selected: " + root.themeNames[root.selectedIdx] : "Click a card to select"; color: root.selectedIdx>=0 ? "#c0c0c8" : "#6a6a70"; font.pixelSize: root.px(11); font.family: "Inter" }
                }

                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 4
                    rowSpacing: root.px(12)
                    columnSpacing: root.px(12)

                    Repeater {
                        model: root.themes.length
                        delegate: Rectangle {
                            required property int index
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredHeight: root.px(148)
                            radius: root.px(14)
                            color: root.selectedIdx===index ? root.cardSelectedBg : root.cardBg
                            border.color: root.selectedIdx===index ? root.accentColors[index] : (root.currentIdx===index ? Qt.alpha(root.accentColor, 0.52) : root.subtleBorder)
                            border.width: root.selectedIdx===index ? 2 : 1
                            Behavior on color { ColorAnimation { duration: 300; easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: 250 } }

                            Rectangle {
                                anchors.fill: parent; radius: root.px(14); color: "transparent"
                                border.color: root.currentIdx===index && root.selectedIdx!==index ? Qt.alpha(root.accentColor, 0.24) : "transparent"
                                border.width: 1; visible: root.currentIdx===index && root.selectedIdx!==index
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: root.px(8)
                                spacing: root.px(6)

                                Rectangle {
                                    Layout.fillWidth: true; Layout.fillHeight: true
                                    radius: root.px(10); color: root.mediaPlaceholderBg; clip: true
                                    Behavior on color { ColorAnimation { duration: 300 } }
                                    Image {
                                        id: wpImg
                                        anchors.fill: parent
                                        source: "file://" + encodeURI(root.wallpaperDir + "/" + root.wallpapers[index])
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: true
                                        // wallpaperDir is config-relative; retry once via the XDG fallback.
                                        onStatusChanged: {
                                            if (status !== Image.Error) return
                                            let fb = "file://" + encodeURI(root.wallpaperFallbackDir + "/" + root.wallpapers[index]);
                                            if (source.toString() !== fb) source = fb;
                                            else console.log("Wallpaper missing: " + root.wallpapers[index] + " tried " + root.wallpaperDir + " and " + root.wallpaperFallbackDir);
                                        }
                                    }
                                    Text {
                                        visible: wpImg.status === Image.Error
                                        anchors.centerIn: parent
                                        text: "\u{1f5bc} " + root.wallpapers[index]
                                        color: "#5a5a66"
                                        font.pixelSize: root.px(9)
                                        font.family: "Inter"
                                    }
                                    RowLayout {
                                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                        anchors.margins: root.px(6); spacing: root.px(6)
                                        Rectangle {
                                            Layout.preferredWidth: root.px(22); Layout.preferredHeight: root.px(22); radius: root.px(11); color: root.accentColors[index]; border.color: "#00000044"; border.width: 1
                                            Text { anchors.centerIn: parent; text: String(index+1); color: "#121214"; font.pixelSize: root.px(11); font.bold:true }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            visible: root.currentIdx===index
                                            width: root.px(44); height: root.px(20); radius: root.px(10); color: root.accentColor
                                            Text { anchors.centerIn: parent; text: "now"; color: root.accentFg; font.pixelSize: root.px(9); font.bold:true; font.family: "Inter" }
                                        }
                                        Rectangle {
                                            visible: root.selectedIdx===index
                                            width: root.px(20); height: root.px(20); radius: root.px(10); color: root.accentColors[index]
                                            Text { anchors.centerIn: parent; text: "✓"; color: "#121214"; font.pixelSize: root.px(11); font.bold:true }
                                        }
                                    }
                                }

                                Text { text: root.themeNames[index]; color: root.selectedIdx===index ? "white" : "#e8e8eb"; font.pixelSize: root.px(13); font.bold: true; font.family: "Inter"; elide: Text.ElideRight; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter }
                                Text { text: root.themes[index] + "  •  " + root.wallpapers[index]; color: "#7a7a82"; font.pixelSize: root.px(9); font.family: "Inter"; elide: Text.ElideRight; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter }
                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter; spacing: root.px(6)
                                    Rectangle { width: root.px(10); height: root.px(10); radius: root.px(5); color: root.accentColors[index]; border.color:"#00000066"; border.width:1 }
                                    Text { text: root.accentColors[index]; color:"#6a6a70"; font.pixelSize: root.px(9); font.family: "Inter" }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent; hoverEnabled:true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectedIdx = index
                                onDoubleClicked: applyTheme(index)
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true; spacing: root.px(10)
                    Rectangle {
                        Layout.fillWidth: true; height: root.px(42); radius: root.px(10); color: root.footerBg; border.color: root.subtleBorder; border.width: 1
                        Behavior on color { ColorAnimation { duration: 300 } }
                        Behavior on border.color { ColorAnimation { duration: 300 } }
                        RowLayout { anchors.fill: parent; anchors.leftMargin: root.px(12); anchors.rightMargin: root.px(12); spacing: root.px(8)
                            Text { text: "↩ Esc to close  •  ⏎ to apply  •  Double-click card to apply"; color:"#6a6a70"; font.pixelSize: root.px(10); font.family: "Inter"; elide: Text.ElideRight; Layout.fillWidth:true }
                        }
                    }
                    // Close stays enabled during apply so a slow apply.sh cannot trap the window.
                    Rectangle {
                        width: root.px(140); height: root.px(42); radius: root.px(10); color: close2Ma.containsMouse ? root.closeBtnBgHover : root.closeBtnBg; border.color: root.subtleBorder; border.width:1
                        Behavior on color { ColorAnimation { duration: 200 } }
                        Text { anchors.centerIn: parent; text: "Close"; color:"#a0a0a8"; font.pixelSize: root.px(13); font.family: "Inter"; font.bold:true }
                        MouseArea { id: close2Ma; anchors.fill: parent; hoverEnabled:true; cursorShape: Qt.PointingHandCursor; onClicked: quitApp() }
                    }
                    Rectangle {
                        width: root.px(180); height: root.px(42); radius: root.px(10); color: root.selectedIdx<0 || root.isApplying ? root.toggleOffBg : root.accentColor
                        border.color: root.selectedIdx<0 ? root.toggleOffBorder : root.accentColor; border.width:1
                        opacity: root.selectedIdx<0 || root.isApplying ? 0.6 : 1
                        Behavior on color { ColorAnimation { duration: 250; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 250 } }
                        RowLayout { anchors.centerIn: parent; spacing: root.px(6)
                            Text { text: root.isApplying ? "◌" : "✓"; color: root.selectedIdx<0 ? "#6a6a70" : root.accentFg; font.pixelSize: root.px(13); font.bold:true }
                            Text { text: root.isApplying ? "Working…" : "Apply Full Theme"; color: root.selectedIdx<0 ? "#6a6a70" : root.accentFg; font.pixelSize: root.px(13); font.family: "Inter"; font.bold:true }
                        }
                        MouseArea {
                            anchors.fill: parent; hoverEnabled:true; cursorShape: root.selectedIdx<0 ? Qt.ArrowCursor : Qt.PointingHandCursor; enabled: root.selectedIdx>=0 && !root.isApplying
                            onClicked: applyTheme(root.selectedIdx)
                        }
                    }
                }
            }
        }
    }
}
