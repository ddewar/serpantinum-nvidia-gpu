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

    // A laptop's card can power down when idle, and asking nvidia-smi wakes it
    // and keeps it up. Its sysfs files can be read without waking it.
    //   "fixed": never sleeps   "display": a monitor keeps it up
    //   "idle":  awake but able to sleep   "asleep": leave it alone
    property string power: ""
    property double lastQuery: 0
    readonly property bool live: power === "fixed" || power === "display"
    readonly property string powerScript: '
        n=0
        for d in "$2"/bus/pci/devices/*; do
            [ "$(cat "$d/vendor")" = 0x10de ] || continue
            case "$(cat "$d/class")" in 0x03*) ;; *) continue ;; esac
            if [ "$n" = "$1" ]; then
                [ "$(cat "$d/power/control")" = auto ] || { echo fixed; exit; }
                [ "$(cat "$d/power/runtime_status")" = suspended ] && { echo asleep; exit; }
                grep -qx connected "$d"/drm/card*/card*-*/status 2>/dev/null && { echo display; exit; }
                echo idle; exit
            fi
            n=$((n + 1))
        done
        echo fixed'
    readonly property string query: "--query-gpu=utilization.gpu,temperature.gpu,power.limit,power.draw,memory.used,memory.total,power.default_limit,power.min_limit,power.max_limit"

    function checkPower() {
        if (!allowed) return;
        root.plugin.exec(["sh", "-c", powerScript, "sh", String(gpu), "/sys"], (code, out) => {
            const state = code === 0 ? out.trim() : "fixed";
            const changed = state !== root.power;
            root.power = state;
            if (state === "asleep") {
                root.load = root.temp = root.draw = root.memUsed = -1;
                root.problem = "asleep";
                stream.running = false;
            } else if (state === "idle") {
                stream.running = false;
                // Far enough apart for the card to doze off in between.
                if (Date.now() - root.lastQuery >= 30000) root.once();
            } else if (changed) {
                root.check();
                stream.running = true;
            }
        });
    }

    function once() {
        lastQuery = Date.now();
        root.plugin.exec(["nvidia-smi", "-i", String(gpu), query, "--format=csv,noheader,nounits"], (code, out) => {
            if (code === 0) root.read(out.trim());
            else root.problem = code === -1 ? "missing" : "no_reading";
        });
    }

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
        power = "";
        lastQuery = 0;
        if (!allowed) {
            // Old readings would look current.
            load = temp = watts = draw = memUsed = -1;
            problem = "no_permission";
            return;
        }
        checkPower();
    }

    // A missing program never starts the stream, so ask once to name the cause.
    function check() {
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
            root.query,
            "--format=csv,noheader,nounits"]
        stdout: SplitParser {
            onRead: line => root.read(line)
        }
        onExited: {
            // Stopped on purpose when the card may sleep; keep the last reading.
            if (!root.live) return;
            root.load = root.temp = root.watts = root.draw = -1;
            retry.start();
        }
    }

    // Only a card that can sleep needs watching.
    Timer {
        interval: 10000
        repeat: true
        running: root.allowed && root.power !== "" && root.power !== "fixed"
        onTriggered: root.checkPower()
    }

    // nvidia-smi can die across suspend or a driver update.
    Timer {
        id: retry
        interval: 10000
        onTriggered: if (!stream.running && root.live) stream.running = root.allowed
    }
}
