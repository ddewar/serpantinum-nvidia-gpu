import QtQuick
import Quickshell.Io
import qs.sdk

// One long-running nvidia-smi feeds every screen's bar face.
PluginMain {
    id: root

    readonly property bool allowed: plugin !== null && plugin.permissions.has("exec")
    readonly property int interval: plugin ? plugin.setting("interval", 3) : 3
    readonly property int gpu: plugin ? plugin.setting("gpu", 0) : 0
    readonly property bool canToggle: plugin ? plugin.setting("clickToggle", false) : false

    // -1 while unknown. Cards report some of these as N/A.
    property real load: -1
    property real temp: -1
    property real watts: -1
    property real draw: -1
    property real memUsed: -1
    property real memTotal: -1
    property real defaultWatts: -1
    property real minWatts: -1
    property real maxWatts: -1

    // Why there is no reading: "", "no_permission", "missing" or "no_reading".
    property string problem: ""

    // True while a limit change is being applied.
    property bool busy: false

    readonly property real fullWatts: clamp(setting("fullWatts") || defaultWatts)
    readonly property real quietWatts: clamp(setting("quietWatts") || Math.round(defaultWatts * 0.8))
    readonly property bool quiet: watts > 0 && quietWatts < fullWatts && watts <= quietWatts + 2

    function setting(key) {
        return plugin ? Number(plugin.setting(key, 0)) : 0;
    }

    function clamp(value) {
        return minWatts > 0 && maxWatts > 0 ? Math.max(minWatts, Math.min(maxWatts, value)) : value;
    }

    function read(line) {
        const v = line.split(",").map(x => { const n = parseFloat(x); return isNaN(n) ? -1 : n; });
        if (v.length !== 9) return;
        problem = "";
        [load, temp, watts, draw, memUsed, memTotal, defaultWatts, minWatts, maxWatts] = v;
    }

    function restart() {
        stream.running = false;
        check();
        Qt.callLater(() => { stream.running = root.allowed; });
    }

    // A missing program never starts the stream, so ask once to name the cause.
    function check() {
        if (!allowed) {
            problem = "no_permission";
            return;
        }
        root.plugin.exec(["nvidia-smi", "-i", String(gpu), "-L"], code => {
            root.problem = code === 0 ? "" : (code === -1 ? "missing" : "no_reading");
        });
    }

    function toggle() {
        if (busy || !canToggle || defaultWatts <= 0) return;
        const target = Math.round(quiet ? fullWatts : quietWatts);
        busy = root.plugin.exec(["sudo", "-n", "nvidia-smi", "-i", String(gpu), "-pl", String(target)], code => {
            root.busy = false;
            if (code !== 0) {
                root.plugin.notify(root.plugin.t("failed", "GPU power limit not changed"), root.plugin.t("failed_text", "Passwordless sudo for nvidia-smi is needed."));
                return;
            }
            // Don't wait for the next reading: a second click must see this.
            root.watts = target;
            root.plugin.notify(root.plugin.t("changed", "GPU power limit"), target + " W");
        });
    }

    onAllowedChanged: restart()
    onIntervalChanged: restart()
    onGpuChanged: restart()
    Component.onCompleted: restart()

    Process {
        id: stream
        command: ["nvidia-smi", "-i", String(root.gpu), "-l", String(root.interval),
            "--query-gpu=utilization.gpu,temperature.gpu,power.limit,power.draw,memory.used,memory.total,power.default_limit,power.min_limit,power.max_limit",
            "--format=csv,noheader,nounits"]
        stdout: SplitParser {
            onRead: line => root.read(line)
        }
        onExited: {
            root.load = root.temp = root.watts = root.draw = -1;
            retry.start();
        }
    }

    // nvidia-smi can die across suspend or a driver update.
    Timer {
        id: retry
        interval: 10000
        onTriggered: if (!stream.running) stream.running = root.allowed
    }
}
