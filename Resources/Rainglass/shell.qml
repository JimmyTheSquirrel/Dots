// ============================================================================
// Rainglass: rain on the glass, over the wallpaper (Quickshell)
// ============================================================================
// Run by rainglass.service as `qs --no-duplicate --path <store dir>`, where the
// store dir holds this file, rain.frag.qsb (Resources/Rainglass/rain.frag,
// compiled at build time) and defaults.js (generated from my.rainglass).
// Modules/Desktop/rainglass.nix builds all three. `rainglass toggle` (Mod+Shift+R)
// talks to it over Quickshell IPC, target "rainglass".
//
// One surface per monitor, on the BOTTOM layer, namespace "rainglass". Each
// draws that monitor's current wallpaper itself, fitted the way skwd fits it,
// with the glass over it: drops can only bend a picture the program holds, and
// it cannot see skwd's surface. So while it rains, rainglass IS the wallpaper,
// and the shader output with no rain and no fog is that picture unchanged.
//
// ⚠ Bottom, not Background. skwd starts a new renderer surface for every
// wallpaper change, and within one layer the newest surface draws on top: on
// Background the new wallpaper landed over the rain, and the remap that brought
// rainglass back on top flicked new → old → crossfade (2026-12-02). On Bottom,
// skwd's surfaces are always beneath, so a change is only ever rainglass's own
// crossfade, and skwd's transition plays unseen underneath. The one thing that
// shares Bottom is noctalia's desktop widgets, and there are none
// (desktop_widgets.widget_order = [ ] in Modules/Desktop/noctalia.nix).
//
// Drift (my.rainglass.drift): the view through the glass wanders very slowly,
// on its own — no mouse. The glass itself never moves: the wallpaper slides, the
// rain outside slides less, and the drops and the condensation stay nailed to
// the monitor, which is what makes it read as depth. It holds still on a
// monitor whose workspace has windows on it (niri's event stream says which),
// and eases home there over a couple of seconds rather than stopping dead.
// It replaced a mouse-following parallax on 2026-12-08; Claude/rainglass.md
// has why.
//
// Lifecycle: starts with the session (and after an `off`, from the CLI), with
// the glass dry, and eases into rain once skwd has said what is on a monitor;
// `stop` lets the drops run off and the condensation clear, then the program
// exits, so nothing runs at all while rainglass is off. `toggle` while drying
// brings the rain back.
//
// See Claude/rainglass.md.
// ============================================================================
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "defaults.js" as Defaults

ShellRoot {
    id: root

    // Rain is falling (true) or the glass is drying off (false).
    property bool active: true

    // Where the look is heading. Presets and `rainglass set` change these, and
    // step() eases the glass over to them, so nothing ever jumps.
    property real tRain: Defaults.rain
    property real tFog: Defaults.fog
    property real tSpeed: Defaults.speed
    property real tWind: Defaults.wind
    property real tOutside: Defaults.outside
    property real tGloom: Defaults.gloom
    property real dropSize: Defaults.dropSize
    property bool lightning: Defaults.lightning
    property string preset: "rain"

    // What is on the glass this frame. Starts dry.
    property real rain: 0
    property real fog: 0
    property real outside: 0
    property real gloom: 0
    property real wind: Defaults.wind
    property real sim: 37          // speed-scaled seconds; mid-cycle so drops are already about
    property real flash: 0
    property real shown: 0         // surface opacity: fades in at start, out just before exit

    property real flashT: -1
    property real nextFlash: 4

    // ── drift ────────────────────────────────────────────────────────────────
    // A slow wander of the view behind the glass. `driftTravel` is how far it
    // goes at the end of a swing, as a fraction of a monitor's height (so both
    // axes move the same number of pixels and a 21:9 feels like a 16:9);
    // `driftPeriod` is one sideways swing, and the up-and-down runs at two
    // thirds of it, so the path is a slow figure that only repeats every two
    // swings. Every monitor follows the same path, as one pane would.
    property bool drift: Defaults.drift
    property real driftTravel: Defaults.driftTravel
    property real driftPeriod: Defaults.driftPeriod
    property real driftSettle: Defaults.driftSettle
    property real driftDepth: Defaults.driftDepth
    property bool driftDesktopOnly: Defaults.driftDesktopOnly

    // Where the wander is right now, -1 to 1 (before each monitor's spring).
    // `driftT` is real seconds, not the rain's speed-scaled clock: a storm
    // shouldn't swing the view faster. It is the WALL CLOCK (Unix seconds),
    // not seconds since this started, so Rainlock — a separate program —
    // computes the very same wander at the very same moment, and locking or
    // unlocking never jumps the picture from one swing to another.
    property real driftT: 0
    property real waveX: 0
    property real waveY: 0
    // 1 while the wander may show at all: off while drift is off, while the
    // glass is drying, and until the fade-in has finished, so the picture
    // rainglass fades in over skwd-paper is never a shifted one.
    property real waveOn: 0

    // Each monitor's surface eases toward the wander on this, with its own spring.
    signal ticked(real dt)

    // Weather presets. "rain" is my.rainglass itself (rock's tuning); the others
    // were set relative to it on the preview page. None of them touch drop size
    // or lightning, which are taste, not weather.
    readonly property var presets: ({
        drizzle:  { rain: 0.25, fog: 0.40, speed: 0.75, wind: 0.05, outside: 0.20, gloom: 0.15 },
        rain:     { rain: Defaults.rain, fog: Defaults.fog, speed: Defaults.speed,
                    wind: Defaults.wind, outside: Defaults.outside, gloom: Defaults.gloom },
        downpour: { rain: 0.75, fog: 0.70, speed: 1.35, wind: 0.20, outside: 0.80, gloom: 0.45 },
        storm:    { rain: 0.95, fog: 0.60, speed: 1.60, wind: 0.45, outside: 1.00, gloom: 0.60 }
    })

    function chase(cur, to, dt, tau) {
        return cur + (to - cur) * (1 - Math.exp(-dt / tau));
    }

    // A double flash with a short afterglow.
    function flashEnvelope(t) {
        const p1 = Math.exp(-Math.pow((t - 0.05) / 0.04, 2)) * 0.85;
        const p2 = Math.exp(-Math.pow((t - 0.24) / 0.05, 2));
        const tail = t > 0.24 ? Math.exp(-(t - 0.24) / 0.35) * 0.45 : 0;
        return Math.min(1, p1 + p2 + tail) * 0.75;
    }

    function step(dt) {
        // Dry until there is a picture to draw (`seen`): at login this can be
        // up before skwd answers, and rain that built up unseen would pop in
        // already heavy when the picture arrives.
        const on = active && seen ? 1 : 0;
        rain = chase(rain, tRain * on, dt, active ? 2.0 : 3.2);
        fog = chase(fog, tFog * on, dt, active ? 3.5 : 5.0);
        outside = chase(outside, tOutside * on, dt, 1.5);
        gloom = chase(gloom, tGloom * on, dt, 2.5);
        wind = chase(wind, tWind, dt, 0.6);
        sim += dt * tSpeed;

        // The wander. At its fastest it moves ~3 px a second, so the 60 Hz
        // clock can't show as a stutter even on DP-2's 144 Hz.
        driftT = Date.now() / 1000;
        const w = 2 * Math.PI / Math.max(1, driftPeriod);
        waveX = 0.85 * Math.sin(w * driftT);
        waveY = 0.6 * Math.sin(w * driftT / 0.67);
        waveOn = drift && active && seen && shown >= 1 ? 1 : 0;

        // Every 6-18 s in heavy rain, up to twice as long in a drizzle.
        if (lightning && active && rain > 0.15) {
            nextFlash -= dt;
            if (nextFlash <= 0) {
                flashT = 0;
                nextFlash = (6 + Math.random() * 12) * (2 - Math.min(1, rain));
            }
        }
        if (flashT >= 0) {
            flashT += dt;
            flash = flashEnvelope(flashT);
            if (flashT > 1.6) { flashT = -1; flash = 0; }
        }

        if (active) {
            shown = Math.min(1, shown + dt / 0.6);
        } else if (rain < 0.004 && fog < 0.004 && outside < 0.004) {
            // Dry: what is drawn now is the plain wallpaper, so fading the
            // surface out shows no change at all. Then exit.
            shown = Math.max(0, shown - dt / 0.5);
            if (shown <= 0) Qt.quit();
        }
    }

    // 60 fps whatever the monitor runs at: DP-2 is 144 Hz and rain gains
    // nothing from it. The scene only redraws when these values change.
    Timer {
        property double last: Date.now()
        interval: 16
        repeat: true
        running: true
        onTriggered: {
            const now = Date.now();
            // Never a negative frame. Date.now() is the wall clock, so a jump
            // backwards — timesyncd correcting an RTC that Windows left
            // holding local time — arrives as one enormous negative dt: it
            // drives `shown` (the surface opacity) tens of thousands negative, so
            // the glass sits invisibly dry for as long as the jump was, and it
            // puts Infinity through chase(), leaving rain and fog NaN for good.
            const dt = Math.max(0, Math.min(0.1, (now - last) / 1000));
            last = now;
            root.step(dt);
            root.ticked(dt);
        }
    }

    // ── which picture is on each monitor ─────────────────────────────────────
    // {"DP-2": {"image": "/abs/path", "fill": "fill"}, ...} from rainglass-sources,
    // which asks skwd and turns videos into a still frame. A monitor missing
    // from it gets no rain rather than rain over the wrong picture.
    property var sources: ({})
    readonly property bool seen: Object.keys(sources).length > 0

    function refresh() {
        sourcesProc.running = false;
        sourcesProc.running = true;
    }

    Process {
        id: sourcesProc
        command: [Defaults.sourcesCmd]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const next = JSON.parse(text || "{}");
                    // An empty answer after a good one is skwd hiccuping (a
                    // restart, a timeout), not every monitor losing its
                    // wallpaper: keep what is on the glass.
                    if (Object.keys(next).length === 0 && Object.keys(root.sources).length > 0) {
                        console.warn("rainglass: skwd gave no wallpapers this time; keeping the last ones");
                        return;
                    }
                    root.sources = next;
                } catch (e) {
                    console.warn("rainglass: could not read the wallpaper list:", e);
                }
            }
        }
        stderr: SplitParser {
            onRead: line => console.warn(line)
        }
    }

    // skwd announces every wallpaper change as a skwd.wall.applied event.
    // `skwd-helm watch` exits when the daemon goes away; retry until it is back,
    // and re-read the pictures each time it (re)connects.
    Process {
        id: watcher
        command: [Defaults.helm, "watch"]
        running: true
        onStarted: root.refresh()
        onExited: rewatch.start()
        stdout: SplitParser {
            onRead: line => {
                if (line.indexOf("skwd.wall.applied") >= 0) settle.restart();
            }
        }
    }
    Timer { id: rewatch; interval: 5000; onTriggered: watcher.running = true }

    // After a change: read the new picture and crossfade to it. skwd publishes
    // the event after the change is committed, so its outputs already name the
    // new picture; it writes last-wallpaper.json (the Wallpaper Engine fallback)
    // just after, so a second read catches that. Re-reading the same picture is
    // a no-op (load() compares paths). Nothing here moves the surfaces: on the
    // Bottom layer, skwd's new surface is always underneath.
    Timer {
        id: settle
        interval: 150
        onTriggered: { root.refresh(); recheck.restart(); }
    }
    Timer { id: recheck; interval: 1500; onTriggered: root.refresh() }

    // ── which monitors are covered ───────────────────────────────────────────
    // The drift holds still where windows cover the desktop (driftDesktopOnly):
    // most windows here are see-through (kitty 70%, the rest 75-90%), and a
    // wallpaper wandering behind text is a distraction, not depth. niri's event
    // stream gives every workspace (its output, whether it is the active one
    // there) and every window (its workspace), the whole state first and then
    // each change; `busy` is the outputs whose active workspace holds a window.
    // If niri can't be reached, `busy` stays empty and the drift runs everywhere.
    property var busy: ({})
    property var niriWs: ({})       // workspace id -> { output, active }
    property var niriWin: ({})      // window id -> workspace id

    function niriEvent(line) {
        let ev;
        try { ev = JSON.parse(line); } catch (e) { return; }
        const kind = Object.keys(ev || {})[0];
        const v = kind ? ev[kind] : null;
        if (!v) return;
        switch (kind) {
        case "WorkspacesChanged": {
            const ws = {};
            for (const w of v.workspaces || []) ws[w.id] = { output: w.output, active: w.is_active };
            niriWs = ws;
            break;
        }
        case "WorkspaceActivated": {
            const on = niriWs[v.id];
            if (!on) return;
            for (const id in niriWs)
                if (niriWs[id].output === on.output) niriWs[id].active = String(id) === String(v.id);
            break;
        }
        case "WindowsChanged": {
            const win = {};
            for (const w of v.windows || []) win[w.id] = w.workspace_id;
            niriWin = win;
            break;
        }
        case "WindowOpenedOrChanged":
            if (v.window) niriWin[v.window.id] = v.window.workspace_id;
            break;
        case "WindowClosed":
            delete niriWin[v.id];
            break;
        default:
            return;
        }
        const full = {};
        for (const id in niriWin) {
            const w = niriWs[niriWin[id]];
            if (w && w.active && w.output) full[w.output] = true;
        }
        busy = full;
    }

    // Exits when niri goes away (or can't be reached); tried again every 5 s,
    // saying so once rather than every 5 s until it is back.
    property bool niriQuiet: false
    Process {
        id: niriWatch
        command: Defaults.niriEvents
        running: true
        stdout: SplitParser {
            onRead: line => { root.niriQuiet = false; root.niriEvent(line); }
        }
        stderr: SplitParser {
            onRead: line => { if (!root.niriQuiet) console.warn("rainglass: niri:", line); }
        }
        onExited: {
            if (!root.niriQuiet)
                console.warn("rainglass: no niri event stream; drifting on every monitor until it is back");
            root.niriQuiet = true;
            root.busy = ({});
            niriRetry.start();
        }
    }
    Timer { id: niriRetry; interval: 5000; onTriggered: niriWatch.running = true }

    // ── one surface per monitor ──────────────────────────────────────────────
    Variants {
        id: wins
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            readonly property var src: root.sources[modelData.name] || null

            // ── this monitor's share of the drift ────────────────────────────
            // A critically damped spring toward the wander, or toward the
            // middle while this monitor's workspace has windows on it: it eases
            // out of rest as well as into it, so the view never starts or stops
            // with a kick. driftSettle is roughly how long it takes to arrive.
            readonly property bool covered: root.driftDesktopOnly && root.busy[modelData.name] === true
            property real ox: 0
            property real oy: 0
            property real vx: 0
            property real vy: 0
            Connections {
                target: root
                function onTicked(dt) {
                    const on = win.covered ? 0 : root.waveOn;
                    const tx = root.waveX * on, ty = root.waveY * on;
                    if (tx === 0 && ty === 0 && Math.abs(win.ox) + Math.abs(win.oy) < 1e-4
                            && Math.abs(win.vx) + Math.abs(win.vy) < 1e-4) {
                        // Home: exactly 0, so the output is the picture unchanged.
                        if (win.ox !== 0 || win.oy !== 0) { win.ox = 0; win.oy = 0; win.vx = 0; win.vy = 0; }
                        return;
                    }
                    const k = 5 / Math.max(0.05, root.driftSettle);
                    const n = Math.max(1, Math.ceil(dt * 480)), h = dt / n;
                    let ox = win.ox, oy = win.oy, vx = win.vx, vy = win.vy;
                    for (let i = 0; i < n; i++) {
                        vx += (k * k * (tx - ox) - 2 * k * vx) * h; ox += vx * h;
                        vy += (k * k * (ty - oy) - 2 * k * vy) * h; oy += vy * h;
                    }
                    win.ox = ox; win.oy = oy; win.vx = vx; win.vy = vy;
                }
            }
            // Screen UV with y flipped, because the shader counts y up; x divides
            // by the width so both axes travel the same number of pixels.
            readonly property point shift: Qt.point(root.driftTravel * ox * modelData.height / Math.max(1, modelData.width),
                                                    -root.driftTravel * oy)

            visible: src !== null
            // A re-shown surface may come back with empty layer textures.
            onVisibleChanged: if (visible) { texA.scheduleUpdate(); texB.scheduleUpdate(); }
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Bottom     // above every skwd surface; see the header
            WlrLayershell.namespace: "rainglass"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            mask: Region {}        // never takes a click

            Item {
                id: stage
                anchors.fill: parent
                opacity: root.shown

                // Two picture slots so a new wallpaper crossfades in under the
                // rain. `front` is the one on the glass; the other loads the next.
                property int front: 0
                property real mixAB: 0
                property string pathA: ""
                property string pathB: ""
                readonly property string want: win.src ? win.src.image : ""
                readonly property string fillName: win.src ? (win.src.fill || "fill") : "fill"

                onWantChanged: load()
                onWidthChanged: { texA.scheduleUpdate(); texB.scheduleUpdate(); }
                onHeightChanged: { texA.scheduleUpdate(); texB.scheduleUpdate(); }

                function urlOf(path) {
                    return "file://" + path.split("/").map(encodeURIComponent).join("/");
                }

                // skwd's fill modes; "fill" crops to cover the monitor.
                function fillFor(name) {
                    switch (name) {
                    case "fit": return Image.PreserveAspectFit;
                    case "stretch": return Image.Stretch;
                    case "center": return Image.Pad;
                    case "tile": return Image.Tile;
                    default: return Image.PreserveAspectCrop;
                    }
                }

                function load() {
                    if (!want) return;
                    if (crossfade.running) {            // finish the one in flight first
                        crossfade.stop();
                        front = 1 - front;
                        mixAB = 0;
                    }
                    if ((front === 0 ? pathA : pathB) === want) return;
                    const cur = front === 0 ? imgA : imgB;
                    if (cur.status !== Image.Ready) {   // first picture: no crossfade
                        setSlot(front, want);
                        return;
                    }
                    setSlot(1 - front, want);           // loaded() starts the crossfade
                }

                function setSlot(slot, path) {
                    if (slot === 0) { pathA = path; imgA.source = urlOf(path); }
                    else { pathB = path; imgB.source = urlOf(path); }
                }

                function loaded(slot) {
                    const img = slot === 0 ? imgA : imgB;
                    if (img.status === Image.Error) {
                        console.warn("rainglass: cannot read", img.source);
                        return;
                    }
                    if (img.status !== Image.Ready) return;
                    (slot === 0 ? texA : texB).scheduleUpdate();
                    // Only a picture that is still the one wanted may fade in; a
                    // slot that merely reloaded must not start a crossfade.
                    if (slot !== front && (slot === 0 ? pathA : pathB) === want) crossfade.restart();
                }

                NumberAnimation {
                    id: crossfade
                    target: stage
                    property: "mixAB"
                    from: 0
                    to: 1
                    duration: 1400
                    easing.type: Easing.InOutQuad
                    onFinished: {
                        stage.front = 1 - stage.front;
                        stage.mixAB = 0;
                        // Let go of the old picture.
                        if (stage.front === 0) { stage.pathB = ""; imgB.source = ""; }
                        else { stage.pathA = ""; imgA.source = ""; }
                    }
                }

                // The wallpaper, fitted like skwd fits it, rendered once into a
                // mipmapped texture: the mip levels are the condensation blur and
                // the squeeze inside each drop.
                Image {
                    id: imgA
                    anchors.fill: parent
                    fillMode: stage.fillFor(stage.fillName)
                    sourceSize: Qt.size(win.modelData.width * win.modelData.devicePixelRatio, win.modelData.height * win.modelData.devicePixelRatio)
                    asynchronous: true
                    cache: false
                    onStatusChanged: stage.loaded(0)
                }
                Image {
                    id: imgB
                    anchors.fill: parent
                    fillMode: stage.fillFor(stage.fillName)
                    sourceSize: Qt.size(win.modelData.width * win.modelData.devicePixelRatio, win.modelData.height * win.modelData.devicePixelRatio)
                    asynchronous: true
                    cache: false
                    onStatusChanged: stage.loaded(1)
                }
                ShaderEffectSource {
                    id: texA
                    sourceItem: imgA
                    hideSource: true
                    live: false
                    mipmap: true
                    smooth: true
                }
                ShaderEffectSource {
                    id: texB
                    sourceItem: imgB
                    hideSource: true
                    live: false
                    mipmap: true
                    smooth: true
                }

                // Every property name here is a uniform in rain.frag.
                ShaderEffect {
                    anchors.fill: parent
                    fragmentShader: Qt.resolvedUrl("rain.frag.qsb")
                    property variant uTexA: stage.front === 0 ? texA : texB
                    property variant uTexB: stage.front === 0 ? texB : texA
                    property point uRes: Qt.point(width * win.modelData.devicePixelRatio, height * win.modelData.devicePixelRatio)
                    property real uTime: root.sim
                    property real uRain: root.rain
                    property real uFog: root.fog
                    property real uSize: root.dropSize
                    property real uWind: root.wind
                    property real uOutside: root.outside
                    property real uGloom: root.gloom
                    property real uFlash: root.flash
                    property real uMix: stage.mixAB
                    property point uShift: win.shift
                    property real uDepth: root.driftDepth
                }
            }
        }
    }

    // ── `rainglass` talks to this ────────────────────────────────────────────
    // qs --path <store dir> ipc call rainglass <function> [args]
    IpcHandler {
        target: "rainglass"

        function toggle(): void { root.active = !root.active; }
        function start(): void { root.active = true; }
        function stop(): void { root.active = false; }

        function preset(name: string): string {
            const p = root.presets[name];
            if (!p) return "unknown preset: " + name + " (drizzle, rain, downpour, storm)";
            root.tRain = p.rain;
            root.tFog = p.fog;
            root.tSpeed = p.speed;
            root.tWind = p.wind;
            root.tOutside = p.outside;
            root.tGloom = p.gloom;
            root.preset = name;
            root.active = true;
            return "ok";
        }

        function set(key: string, value: string): string {
            const yes = ["1", "true", "on", "yes"].indexOf(value.toLowerCase()) >= 0;
            if (key === "lightning") { root.lightning = yes; return "ok"; }
            if (key === "drift") { root.drift = yes; return "ok"; }
            if (key === "driftDesktopOnly") { root.driftDesktopOnly = yes; return "ok"; }
            const v = parseFloat(value);
            if (isNaN(v)) return "not a number: " + value;
            switch (key) {
            case "rain": root.tRain = v; break;
            case "fog": root.tFog = v; break;
            case "speed": root.tSpeed = v; break;
            case "wind": root.tWind = v; break;
            case "outside": root.tOutside = v; break;
            case "gloom": root.tGloom = v; break;
            case "dropSize": root.dropSize = v; break;
            // The drift is not weather, so it does not make the look "custom"
            // and no preset touches it.
            case "driftTravel": root.driftTravel = v; return "ok";
            case "driftPeriod": root.driftPeriod = Math.max(1, v); return "ok";
            case "driftSettle": root.driftSettle = Math.max(0.05, v); return "ok";
            case "driftDepth": root.driftDepth = v; return "ok";
            default: return "unknown setting: " + key
                + " (rain, fog, dropSize, speed, wind, outside, gloom, lightning, drift,"
                + " driftDesktopOnly, driftTravel, driftPeriod, driftSettle, driftDepth)";
            }
            root.preset = "custom";
            return "ok";
        }

        function flash(): void { root.flashT = 0; }
        function reload(): void { root.refresh(); }

        function status(): string {
            const r = x => Math.round(x * 100) / 100;
            return JSON.stringify({
                raining: root.active,
                preset: root.preset,
                rain: r(root.tRain), fog: r(root.tFog), dropSize: r(root.dropSize),
                speed: r(root.tSpeed), wind: r(root.tWind), outside: r(root.tOutside),
                gloom: r(root.tGloom), lightning: root.lightning,
                drift: root.drift, driftDesktopOnly: root.driftDesktopOnly,
                driftTravel: Math.round(root.driftTravel * 1000) / 1000, driftPeriod: r(root.driftPeriod),
                driftSettle: r(root.driftSettle), driftDepth: r(root.driftDepth),
                // Outputs whose workspace has windows, so the drift holds still
                // there: the one part of it that depends on niri answering.
                covered: Object.keys(root.busy).sort(),
                monitors: root.sources,
                // What Rainlock needs to start exactly where the desktop is, so
                // the picture does not jump as it locks: the rain's clock, whether
                // the wander is showing at all, and each monitor's spring
                // (offset x, y and velocity x, y; see `win` below). Unrounded.
                sim: root.sim,
                at: Date.now(),        // when `sim` was read: the answer takes a moment to arrive
                waveOn: root.waveOn,
                springs: (() => {
                    const out = {};
                    for (let i = 0; i < wins.instances.length; i++) {
                        const w = wins.instances[i];
                        out[w.modelData.name] = [w.ox, w.oy, w.vx, w.vy];
                    }
                    return out;
                })()
            });
        }
    }
}
