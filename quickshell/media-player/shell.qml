// Media popup (started by toggle.sh). Quits on close, Esc or click outside.
import Quickshell
import Quickshell.Hyprland
import QtQuick

ShellRoot {
    id: root

    Theme { id: theme }

    // Scale down external screens below 1440p only on laptops (internal eDP/LVDS/DSI
    // panel present); desktops, laptop panels & 1440p+ stay 1.0. QUICKSHELL_UI_SCALE overrides.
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

    HyprlandFocusGrab {
        windows: popupVariants.instances
        active: true
        onCleared: Qt.quit()
    }

    Variants {
        id: popupVariants
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            readonly property real uiScale: root.scaleFor(modelData ? modelData.name : "")
            function px(v) { return Math.round(v * uiScale); }

            anchors { top: true; left: true; right: true }
            margins { top: px(64) }

            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            aboveWindows: true
            focusable: true
            color: "transparent"
            implicitHeight: px(130)

            mask: Region { item: card }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_Escape) { e.accepted = true; Qt.quit(); }
                }
                MediaCard {
                    id: card
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    accent: theme.accent
                    accentFg: theme.accentFg
                    uiScale: win.uiScale
                }
            }
        }
    }
}
