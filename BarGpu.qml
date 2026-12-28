import QtQuick
import Quickshell
import qs.sdk

// Drawn like the system monitor's gauges: an icon inside a ring. The ring shows
// the chosen reading; the icon turns into a leaf while the card is power capped.
BarFace {
    id: root

    readonly property var gpu: plugin.main
    readonly property bool quiet: gpu ? gpu.quiet : false
    readonly property string ring: plugin.setting("ring", "load")

    function ratio() {
        if (!gpu) return 0;
        let value = gpu.load / 100;
        if (ring === "temp") value = gpu.temp / 100;
        else if (ring === "vram") value = gpu.memTotal > 0 ? gpu.memUsed / gpu.memTotal : 0;
        else if (ring === "power") value = gpu.watts > 0 ? gpu.draw / gpu.watts : 0;
        return Math.max(0, Math.min(1, value));
    }

    function shown(value, unit) {
        return value < 0 ? "—" : Math.round(value) + unit;
    }

    function gigabytes(mib) {
        return mib < 0 ? "—" : (mib / 1024).toFixed(1) + " GB";
    }

    function tip() {
        if (!gpu || gpu.load < 0) {
            const problem = gpu && gpu.problem !== "" ? gpu.problem : "no_reading";
            return plugin.t(problem, "No reading from the GPU");
        }
        let lines = [
            plugin.t("tip_load", "GPU {load}, {temp}").replace("{load}", shown(gpu.load, "%")).replace("{temp}", shown(gpu.temp, "°C")),
            plugin.t("tip_vram", "VRAM {used} of {total}").replace("{used}", gigabytes(gpu.memUsed)).replace("{total}", gigabytes(gpu.memTotal)),
            plugin.t("tip_power", "Power {draw} of {cap} cap").replace("{draw}", shown(gpu.draw, " W")).replace("{cap}", shown(gpu.watts, " W"))
        ];
        if (gpu.canToggle) lines.push(quiet ? plugin.t("tip_full", "Click for Full") : plugin.t("tip_quiet", "Click for Quiet"));
        return lines.join("\n");
    }

    padding: s(5)
    tooltip: tip()
    onClicked: if (gpu) gpu.toggle()

    Item {
        width: root.s(root.isCompact ? 22 : 28)
        height: width

        // The shell's own gauge shader. Not part of the plugin SDK: if an
        // update moves it, the ring disappears and the icon stays.
        ShaderEffect {
            anchors.fill: parent

            property vector2d itemSize: Qt.vector2d(width, height)
            property real fillRatio: root.ratio()
            property real strokeWidth: root.s(2)
            property real useSineWave: 1.0
            property color accentColor: root.plugin.theme.mauve
            property vector4d params: Qt.vector4d(root.s(0.9), 0, 0, 0)

            Behavior on fillRatio { NumberAnimation { duration: 600; easing.type: Easing.OutQuint } }

            fragmentShader: "file://" + Quickshell.shellPath("../assets/shaders/gauges/circular_wave_gauge.frag.qsb")
        }

        PluginIcon {
            anchors.centerIn: parent
            text: root.quiet ? "󰌪" : "󰢮"
            color: root.quiet ? root.plugin.theme.teal : root.plugin.theme.text
            font.pixelSize: root.s(root.isCompact ? 9 : 11)
        }
    }
}
