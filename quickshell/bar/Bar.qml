// Top bar (theme button, workspaces, media, stats, tray, power).
// Polled state lives on the Scope: one poll per subsystem, not one per screen.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.SystemTray
import Quickshell.Services.Pipewire
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

Scope {
    id: barScope

    // Injected by shell.qml (untyped: directory imports carry no type info).
    property var theme
    // Custom name: "visible" would read like the base type's non-existent
    // property of the same name.
    property bool barVisible: true

    // Per-output scale: only external screens below 1440p on a laptop (internal
    // eDP/LVDS/DSI panel present) shrink to 0.75; desktops & 1440p+ stay at 1.0.
    // Env QUICKSHELL_UI_SCALE forces a global value. Variants rebuild on
    // plug/unplug so each PanelWindow picks up its own screen automatically.
    function scaleFor(screenName) {
        const v = parseFloat(Quickshell.env("QUICKSHELL_UI_SCALE") || "");
        if (!isNaN(v) && v > 0.4 && v < 2.0) return v;
        if (barScope.theme && barScope.theme.scaleFor !== undefined) return barScope.theme.scaleFor(screenName);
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
    function pxFor(screenName, v) { return Math.round(v * barScope.scaleFor(screenName)); }
    readonly property real uiScale: barScope.scaleFor("")
    function px(v) { return Math.round(v * barScope.uiScale); }
    readonly property string terminal: "ghostty"

    readonly property string configDir: {
        const xdg = Quickshell.env("XDG_CONFIG_HOME");
        return (xdg || (Quickshell.env("HOME") || "") + "/.config") + "/quickshell";
    }
    readonly property string themeSelectorShell: barScope.configDir + "/themeselector/shell.qml"
    readonly property string mediaToggleScript: barScope.configDir + "/media-player/toggle.sh"

    // Nerd Font glyphs as escapes so tooling cannot mangle the private-use codepoints.
    readonly property string icoTheme: "\u{f03d8}"
    readonly property string icoTerm: "\u{f120}"
    readonly property string icoBrowser: "\u{f0ac}"
    readonly property string icoFiles: "\u{f07c}"
    readonly property string icoPlay: "\u{f04b}"
    readonly property string icoPause: "\u{f04c}"
    readonly property string icoVol: "\u{f028}"
    readonly property string icoMute: "\u{f026}"
    readonly property string icoBt: "\u{f294}"
    readonly property string icoWifi: "\u{f1eb}"
    readonly property string icoEth: "\u{f0200}"
    readonly property string icoOffline: "\u{f05aa}"
    readonly property string icoCpu: "\u{f4bc}"
    readonly property string icoMem: "\u{e266}"
    readonly property string icoPower: "\u{f011}"
    readonly property string icoDate: "\u{f073}"
    readonly property string icoClock: "\u{f017}"
    readonly property string icoBatCharge: "\u{f0084}"
    readonly property var icoBat: ["\u{f007a}", "\u{f007b}", "\u{f007c}", "\u{f007d}", "\u{f007e}",
        "\u{f007f}", "\u{f0080}", "\u{f0081}", "\u{f0082}", "\u{f0240}"]

    readonly property var quicklinks: [
        { icon: barScope.icoTerm, cmd: [barScope.terminal] },
        { icon: barScope.icoBrowser, cmd: ["sh", "-c", "$HOME/zen-browser/zen/zen || $HOME/zen/zen || zen-browser"] },
        { icon: barScope.icoFiles, cmd: ["dolphin"] }
    ]

    // Bind the default sink or its audio object never arrives.
    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink]
    }

    function _sinkAudio() {
        const sink = Pipewire.defaultAudioSink;
        if (!sink || !sink.ready) return null;
        return sink.audio || null;
    }

    property int volPollPct: -1   // -1 = unknown yet
    property bool volPollMuted: false
    readonly property int volPct: {
        const audio = barScope._sinkAudio();
        return audio === null ? barScope.volPollPct : Math.round(audio.volume * 100);
    }
    readonly property bool volMuted: {
        const audio = barScope._sinkAudio();
        return audio === null ? barScope.volPollMuted : audio.muted;
    }
    readonly property string volTxt: barScope.volPct < 0 ? "--%" : barScope.volPct + "%"
    readonly property bool volBluetooth: {
        const sink = Pipewire.defaultAudioSink;
        if (!sink || !sink.ready) return false;
        const props = sink.properties || {};
        return props["device.api"] === "bluez5" || (sink.name || "").indexOf("bluez_") === 0;
    }

    function _wpctl(args) {
        Quickshell.execDetached(["wpctl"].concat(args));
    }
    function toggleMute() {
        const audio = barScope._sinkAudio();
        if (audio === null) barScope._wpctl(["set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
        else audio.muted = !audio.muted;
    }
    function bumpVolume(delta) {
        const audio = barScope._sinkAudio();
        if (audio === null) {
            barScope._wpctl(["set-volume", "@DEFAULT_AUDIO_SINK@", delta > 0 ? "5%+" : "5%-"]);
            return;
        }
        audio.volume = Math.max(0, Math.min(1, audio.volume + delta));
        if (audio.muted && delta > 0) audio.muted = false;
    }
    // Ids come from the hyprctl poll: Hyprland.workspaces is an empty model here,
    // so the IPC path yields nothing. 1-5 stay pinned to keep the row stable.
    function workspaceIds(pollIds) {
        const ids = { 1: true, 2: true, 3: true, 4: true, 5: true };
        for (let i = 0; i < pollIds.length; ++i) ids[pollIds[i]] = true;
        return Object.keys(ids).map(Number).sort(function (a, b) { return a - b; });
    }
    // focusedWorkspace starts null and workspace 0 is falsy: check the id explicitly.
    function isFocusedWs(id, pollActive) {
        const focused = Hyprland.focusedWorkspace;
        if (focused && focused.id !== undefined) return focused.id === id;
        return pollActive === id;
    }
    // The Lua provider (default since 0.55) rejects the legacy "workspace N" syntax.
    function dispatchWorkspace(id) {
        if (Hyprland.usingLua) Hyprland.dispatch('hl.dsp.focus({ workspace = "' + id + '" })');
        else Hyprland.dispatch("workspace " + id);
    }

    // Live first, poll as fallback: activeToplevel starts null until the first focus event.
    readonly property string liveTitle: {
        const title = (Hyprland.activeToplevel && Hyprland.activeToplevel.title) || "";
        return title.slice(0, 60);
    }
    property string pollTitle: ""
    property var pollWsIds: []
    property int pollActiveWs: -1
    readonly property string winTitle: barScope.liveTitle !== "" ? barScope.liveTitle : barScope.pollTitle

    function _autoPlayer() {
        const players = Mpris.players.values;
        if (!players || players.length === 0) return null;
        for (let i = 0; i < players.length; ++i) {
            if (players[i].isPlaying) return players[i];
        }
        return players[0];
    }
    readonly property var mediaPlayer: barScope._autoPlayer()

    property int cpuPct: -1
    property int memPct: -1
    property string netTxt: ""
    property bool netDown: false
    property int batPct: -1
    property string batState: ""
    readonly property bool batLow: barScope.batPct >= 0 && barScope.batPct <= 15
        && barScope.batState !== "Charging"
    // ceil(n/10)-1 so the bucket matches the number shown; charging wins over fill level.
    readonly property string batIcon: barScope.batState === "Charging"
        ? barScope.icoBatCharge
        : barScope.icoBat[Math.max(0, Math.min(9, Math.ceil(barScope.batPct / 10) - 1))]

    // One process per subsystem so a slow tool (nmcli) never holds up the fast ones.
    Process {
        id: hyprProc
        // Single JSON line so "|" or newlines in titles round-trip.
        command: ["bash", "-c", "python3 -c '\nimport json, subprocess\ndef j(*a):\n    try:\n        return json.loads(subprocess.check_output(a, text=True, timeout=2))\n    except Exception:\n        return {}\nprint(json.dumps({\"ws\": sorted(w[\"id\"] for w in j(\"hyprctl\", \"workspaces\", \"-j\") if \"id\" in w), \"active\": j(\"hyprctl\", \"activeworkspace\", \"-j\").get(\"id\", -1), \"title\": (j(\"hyprctl\", \"activewindow\", \"-j\").get(\"title\") or \"\")[:60]}))\n' 2>/dev/null"]
        stdout: StdioCollector { onStreamFinished: barScope._hyprSample(text.trim()) }
    }
    Process {
        id: statProc
        // jiffies are diffed here, so the two reads must be a poll apart.
        // busy = user+nice+system; the total also counts steal (VMs/containers).
        command: ["bash", "-c", "awk '/^cpu /{u=$2+$3+$4; t=$2+$3+$4+$5+$6+$7+$8+$9} /^MemTotal:/{mt=$2} /^MemAvailable:/{ma=$2} END{printf \"%d %d %d\\n\", u, t, (mt?int((mt-ma)*100/mt):0)}' /proc/stat /proc/meminfo"]
        stdout: StdioCollector { onStreamFinished: barScope._statSample(text.trim()) }
    }
    Process {
        id: hwProc
        // Line 1: active nmcli connection. Line 2: "capacity:status".
        // System batteries only (scope=System): peripheral "Batteries" (e.g. a wireless
        // mouse) must not drive the pill, so towers show none. No scope attr: accept.
        command: ["bash", "-c", "nmcli -t -f TYPE,STATE,NAME c show --active 2>/dev/null | grep -m1 ':activated' || echo 'none:disconnected:'; b=''; for d in /sys/class/power_supply/*/; do [ \"$(cat \"$d/type\" 2>/dev/null)\" = Battery ] || continue; s=\"$(cat \"$d/scope\" 2>/dev/null)\"; { [ -z \"$s\" ] || [ \"$s\" = System ]; } || continue; b=\"${d%/}\"; break; done; if [ -n \"$b\" ]; then c=$(cat \"$b/capacity\" 2>/dev/null); s=$(cat \"$b/status\" 2>/dev/null); fi; echo \"${c:-}:${s:-}\""]
        stdout: StdioCollector { onStreamFinished: barScope._hwSample(text.trim()) }
    }
    Process {
        id: volProc
        command: ["bash", "-c", "wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || { pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | head -n1; pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null; }"]
        stdout: StdioCollector { onStreamFinished: barScope._volSample(text.trim()) }
    }

    function _startPolling() {
        hyprProc.running = true;
        statProc.running = true;
        hwProc.running = true;
        volProc.running = true;
    }
    Component.onCompleted: barScope._startPolling()

    Timer { interval: 1000; repeat: true; running: barScope.barVisible; onTriggered: hyprProc.running = true }
    Timer { interval: 2000; repeat: true; running: barScope.barVisible; onTriggered: statProc.running = true }
    // nmcli is by far the slowest call; 5s is plenty.
    Timer { interval: 5000; repeat: true; running: barScope.barVisible; onTriggered: hwProc.running = true }
    Timer {
        interval: 2000; repeat: true; running: barScope.barVisible
        onTriggered: { if (barScope._sinkAudio() === null) volProc.running = true; }
    }

    function _hyprSample(line) {
        let sample;
        try { sample = JSON.parse(line); } catch (err) { return; }
        if (Array.isArray(sample.ws)) barScope.pollWsIds = sample.ws;
        if (typeof sample.active === "number") barScope.pollActiveWs = sample.active;
        if (typeof sample.title === "string") barScope.pollTitle = sample.title;
    }
    property var _prevCpu: null
    function _statSample(line) {
        const p = line.split(/\s+/);
        if (p.length < 3) return;
        const busy = parseFloat(p[0]);
        const total = parseFloat(p[1]);
        if (!isNaN(busy) && !isNaN(total)) {
            if (barScope._prevCpu !== null) {
                const dBusy = busy - barScope._prevCpu[0];
                const dTotal = total - barScope._prevCpu[1];
                if (dTotal > 0) barScope.cpuPct = Math.round(dBusy / dTotal * 100);
            }
            barScope._prevCpu = [busy, total];
        }
        const mem = parseInt(p[2], 10);
        if (!isNaN(mem)) barScope.memPct = mem;
    }
    function _hwSample(text) {
        const lines = text.split("\n");
        if (lines.length > 0) barScope._netSample(lines[0].trim());
        if (lines.length > 1) barScope._batSample(lines[1].trim());
    }
    function _netSample(line) {
        // nmcli terse output is "TYPE:STATE:NAME" with ':' escaped in values.
        const m = /^(.*?):([^:]*):(.*)$/.exec(line);
        const type = m ? m[1] : "";
        const state = m ? m[2] : "";
        const name = m ? m[3].replace(/\\:/g, ":") : "";
        if (state !== "activated") {
            barScope.netTxt = barScope.icoOffline + "  off";
            barScope.netDown = true;
        // nmcli types: "802-11-wireless" (and mesh); "wifi" never appears.
        } else if (/wireless/.test(type)) {
            barScope.netTxt = barScope.icoWifi + "  " + name.slice(0, 10);
            barScope.netDown = false;
        } else {
            barScope.netTxt = barScope.icoEth + "  " + (name.slice(0, 10) || "up");
            barScope.netDown = false;
        }
    }
    function _batSample(line) {
        const p = line.split(":");
        const cap = parseInt(p[0], 10);
        if (isNaN(cap)) {
            barScope.batPct = -1;
            barScope.batState = "";
            return;
        }
        barScope.batPct = cap;
        barScope.batState = (p[1] || "").trim();
    }
    function _volSample(line) {
        const muted = /\[MUTED\]|Mute:\s*yes/i.test(line);
        const m = /(\d+)%/.exec(line) || /Volume:\s*([\d.]+)/.exec(line);
        barScope.volPollMuted = muted;
        if (m === null) {
            barScope.volPollPct = -1;
            return;
        }
        const pct = m[1].indexOf(".") >= 0 ? Math.round(parseFloat(m[1]) * 100) : parseInt(m[1], 10);
        // Keep the real level when muted — the mute icon already says so, and
        // the live Pipewire path reports audio.volume regardless of muted.
        barScope.volPollPct = pct;
    }

    // An id resolves to the first instance: pass the window in or multi-monitor menus land on the wrong bar.
    function _openTrayMenu(item, window, mouseArea) {
        const pos = mouseArea.mapToItem(window.contentItem, mouseArea.width / 2, mouseArea.height);
        item.display(window, Math.round(pos.x), Math.round(pos.y));
    }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: barPanel
            required property var modelData
            screen: modelData
            visible: barScope.barVisible
            // Per-screen scale: follows whichever output this bar instance is on.
            readonly property real uiScale: barScope.scaleFor(modelData ? modelData.name : "")
            function px(v) { return Math.round(v * uiScale); }

            anchors { top: true; left: true; right: true }
            implicitHeight: px(38)
            exclusiveZone: barScope.barVisible ? px(38) : 0
            color: "transparent"

            SystemClock { id: clock; precision: SystemClock.Seconds }

            Rectangle {
                anchors.fill: parent
                color: "transparent"

                RowLayout {
                    id: leftRow
                    anchors.left: parent.left
                    anchors.leftMargin: px(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: px(6)

                    Rectangle {
                        Layout.preferredHeight: px(30); Layout.preferredWidth: px(96); radius: px(barScope.theme.radius)
                        color: themeHover.containsMouse ? barScope.theme.moduleBgHover : barScope.theme.moduleBg
                        Text { anchors.centerIn: parent; text: barScope.icoTheme + "  Theme"; color: barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(13); font.bold: true }
                        MouseArea { id: themeHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            // -n: a second click must not stack another theme selector window.
                            onClicked: Quickshell.execDetached(["qs", "-n", "-p", barScope.themeSelectorShell]) }
                    }
                    Repeater {
                        model: barScope.quicklinks
                        delegate: Rectangle {
                            id: quicklink
                            required property var modelData
                            Layout.preferredHeight: px(30); Layout.preferredWidth: px(42); radius: px(barScope.theme.radius)
                            color: quicklinkHover.containsMouse ? barScope.theme.moduleBgHover : barScope.theme.moduleBg
                            Text { anchors.centerIn: parent; text: quicklink.modelData.icon; color: barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(15) }
                            MouseArea { id: quicklinkHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: Quickshell.execDetached(quicklink.modelData.cmd) }
                        }
                    }
                    Rectangle {
                        visible: barScope.winTitle !== ""
                        Layout.preferredHeight: px(30); Layout.maximumWidth: px(360); Layout.preferredWidth: titleTxt.implicitWidth + px(28); radius: px(barScope.theme.radius)
                        color: barScope.theme.moduleBg
                        Text { id: titleTxt; anchors.fill: parent; anchors.leftMargin: px(14); anchors.rightMargin: px(14); verticalAlignment: Text.AlignVCenter
                            text: barScope.winTitle; color: barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(12); elide: Text.ElideRight }
                    }
                }

                RowLayout {
                    id: centerRow
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: px(6)
                    // Never wider than the gap between the side rows, so the
                    // three sections cannot overlap on narrow screens (the
                    // overflow is clipped instead).
                    clip: true
                    width: Math.max(0, Math.min(implicitWidth, parent.width - 2 * Math.max(leftRow.width + px(10), rightRow.width + px(10)) - px(12)))

                    Rectangle {
                        Layout.preferredHeight: px(30); radius: px(barScope.theme.radius); color: barScope.theme.moduleBg
                        Layout.preferredWidth: wsRow.implicitWidth + px(8)
                        RowLayout { id: wsRow; anchors.centerIn: parent; spacing: px(4)
                            Repeater {
                                model: barScope.workspaceIds(barScope.pollWsIds)
                                delegate: Rectangle {
                                    required property var modelData
                                    property int wsId: modelData
                                    property bool isActive: barScope.isFocusedWs(wsId, barScope.pollActiveWs)
                                    Layout.preferredHeight: px(26); Layout.preferredWidth: isActive ? px(34) : px(28); radius: px(9)
                                    color: isActive ? barScope.theme.accent : "transparent"
                                    Text { anchors.centerIn: parent; text: wsId; color: isActive ? barScope.theme.accentFg : barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(13); font.bold: isActive }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: barScope.dispatchWorkspace(wsId) }
                                }
                            }
                        }
                    }
                    Rectangle {
                        Layout.preferredHeight: px(30); Layout.preferredWidth: px(42); radius: px(barScope.theme.radius)
                        color: mediaHover.containsMouse ? barScope.theme.moduleBgHover : barScope.theme.moduleBg
                        // left click: popup, right click: play/pause
                        Text { anchors.centerIn: parent; text: (barScope.mediaPlayer && barScope.mediaPlayer.isPlaying) ? barScope.icoPause : barScope.icoPlay; color: barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(13) }
                        MouseArea { id: mediaHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    const player = barScope.mediaPlayer;
                                    if (!player) return;
                                    if (player.canTogglePlaying) player.togglePlaying();
                                    else if (player.isPlaying) player.pause();
                                    else player.play();
                                } else {
                                    Quickshell.execDetached(["bash", barScope.mediaToggleScript]);
                                }
                            } }
                    }
                }

                RowLayout {
                    id: rightRow
                    anchors.right: parent.right
                    anchors.rightMargin: px(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: px(6)

                    // volume: left = mute toggle, right = mixer, wheel = level
                    Rectangle {
                        Layout.preferredHeight: px(30); Layout.preferredWidth: Math.max(px(78), volRow.implicitWidth + px(22)); radius: px(barScope.theme.radius)
                        color: volHover.containsMouse ? barScope.theme.moduleBgHover : barScope.theme.moduleBg
                        Row {
                            id: volRow
                            anchors.centerIn: parent
                            spacing: px(6)
                            Text {
                                visible: barScope.volBluetooth
                                text: barScope.icoBt
                                color: barScope.volMuted ? barScope.theme.textSub : barScope.theme.accent
                                font.family: barScope.theme.fontFam
                                font.pixelSize: px(12)
                            }
                            Text {
                                text: (barScope.volMuted ? barScope.icoMute : barScope.icoVol) + " " + barScope.volTxt
                                color: barScope.volMuted ? barScope.theme.textSub : barScope.theme.textCol
                                font.family: barScope.theme.fontFam
                                font.pixelSize: px(12)
                            }
                        }
                        MouseArea { id: volHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.LeftButton) {
                                    barScope.toggleMute();
                                } else {
                                    Quickshell.execDetached(["pwvucontrol"]);
                                }
                            }
                            onWheel: wheel => {
                                barScope.bumpVolume(wheel.angleDelta.y > 0 ? 0.05 : -0.05);
                            } }
                    }
                    Rectangle {
                        Layout.preferredHeight: px(30); Layout.maximumWidth: px(150); Layout.preferredWidth: netTxt.implicitWidth + px(28); radius: px(barScope.theme.radius)
                        color: netHover.containsMouse ? barScope.theme.moduleBgHover : barScope.theme.moduleBg
                        Text { id: netTxt; anchors.fill: parent; anchors.leftMargin: px(14); anchors.rightMargin: px(14); verticalAlignment: Text.AlignVCenter
                            text: barScope.netTxt; color: barScope.netDown ? barScope.theme.red : barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(12); elide: Text.ElideRight }
                        MouseArea { id: netHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached([barScope.terminal, "-e", "nmtui"]) }
                    }
                    Rectangle {
                        Layout.preferredHeight: px(30); Layout.preferredWidth: px(78); radius: px(barScope.theme.radius)
                        color: cpuHover.containsMouse ? barScope.theme.moduleBgHover : barScope.theme.moduleBg
                        Text { anchors.centerIn: parent; text: barScope.icoCpu + "  " + (barScope.cpuPct < 0 ? "--%" : barScope.cpuPct + "%"); color: barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(12) }
                        MouseArea { id: cpuHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached([barScope.terminal, "-e", "btop"]) }
                    }
                    Rectangle {
                        Layout.preferredHeight: px(30); Layout.preferredWidth: px(68); radius: px(barScope.theme.radius)
                        color: memHover.containsMouse ? barScope.theme.moduleBgHover : barScope.theme.moduleBg
                        Text { anchors.centerIn: parent; text: barScope.icoMem + "  " + (barScope.memPct < 0 ? "--%" : barScope.memPct + "%"); color: barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(12) }
                        MouseArea { id: memHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached([barScope.terminal, "-e", "btop"]) }
                    }
                    Rectangle {
                        visible: barScope.batPct >= 0
                        Layout.preferredHeight: px(30); Layout.preferredWidth: px(72); radius: px(barScope.theme.radius); color: barScope.theme.moduleBg
                        Text { anchors.centerIn: parent; text: barScope.batIcon + " " + barScope.batPct + "%"; color: barScope.batLow ? barScope.theme.red : barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(12) }
                    }
                    Rectangle {
                        Layout.preferredHeight: px(30); Layout.preferredWidth: px(214); radius: px(barScope.theme.radius); color: barScope.theme.moduleBg
                        Text { anchors.centerIn: parent; text: barScope.icoDate + "  " + Qt.formatDateTime(clock.date, "ddd MMM dd") + "    " + barScope.icoClock + "  " + Qt.formatDateTime(clock.date, "hh:mm"); color: barScope.theme.textCol; font.family: barScope.theme.fontFam; font.pixelSize: px(12); font.bold: true }
                    }
                    Rectangle {
                        visible: trayRow.count > 0
                        Layout.preferredHeight: px(30); Layout.preferredWidth: trayRow.implicitWidth + px(16); radius: px(barScope.theme.radius); color: barScope.theme.moduleBg
                        RowLayout { id: trayRow; anchors.centerIn: parent; spacing: px(4)
                            readonly property int count: SystemTray.items.values.length
                            Repeater {
                                model: SystemTray.items.values
                                delegate: Rectangle {
                                    id: trayItem
                                    required property var modelData
                                    Layout.preferredWidth: px(24); Layout.preferredHeight: px(24); radius: px(7)
                                    color: trayMouse.containsMouse ? barScope.theme.moduleBgHover : "transparent"
                                    IconImage {
                                        id: trayIcon
                                        anchors.centerIn: parent
                                        width: px(16); height: px(16)
                                        source: trayItem.modelData.icon
                                        smooth: true
                                    }
                                    // SNI apps that ship no icon fall back to initials
                                    Text {
                                        anchors.centerIn: parent
                                        visible: trayIcon.status !== Image.Ready && trayIcon.status !== Image.Loading
                                        text: (trayItem.modelData.title || trayItem.modelData.id || "?").charAt(0).toUpperCase()
                                        color: barScope.theme.textSub; font.family: barScope.theme.fontFam; font.pixelSize: px(11); font.bold: true
                                    }
                                    MouseArea {
                                        id: trayMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                        onClicked: mouse => {
                                            const item = trayItem.modelData;
                                            if (mouse.button === Qt.MiddleButton) item.secondaryActivate();
                                            else if (mouse.button === Qt.RightButton) {
                                                if (item.hasMenu) barScope._openTrayMenu(item, barPanel, trayMouse);
                                                else item.secondaryActivate();
                                            } else if (item.onlyMenu && item.hasMenu) barScope._openTrayMenu(item, barPanel, trayMouse);
                                            else item.activate();
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Rectangle {
                        Layout.preferredHeight: px(30); Layout.preferredWidth: px(42); radius: px(barScope.theme.radius)
                        color: exitHover.containsMouse ? Qt.alpha(barScope.theme.red, 0.15) : barScope.theme.moduleBg
                        Text { anchors.centerIn: parent; text: barScope.icoPower; color: exitHover.containsMouse ? barScope.theme.red : barScope.theme.textSub; font.family: barScope.theme.fontFam; font.pixelSize: px(14) }
                        MouseArea { id: exitHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached(["wlogout", "-b", "3"]) }
                    }
                }
            }
        }
    }
}
