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
// Parallax (my.rainglass.parallax): the view through the glass follows the
// mouse. The glass itself never moves — the wallpaper slides, the rain outside
// slides less, and the drops and the condensation stay nailed to the monitor,
// which is what makes it read as depth. Nothing in Wayland, niri's IPC or
// Quickshell will tell a client where the cursor is, so rainglass-pointer
// reckons it from /dev/input/mice; its header says why that is exact here.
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

    // ── parallax ─────────────────────────────────────────────────────────────
    // `parallax` is how far the scene behind the glass travels at the edge of a
    // monitor, as a fraction of that monitor's height, so both axes move the
    // same number of pixels. 0 turns it off and nothing is started; a negative
    // value makes the scene follow the mouse instead of swinging against it
    // (against is what a real window does).
    property real parallax: Defaults.parallax
    property real parallaxDepth: Defaults.parallaxDepth
    property real parallaxEase: Defaults.parallaxEase
    property real parallaxRecenter: Defaults.parallaxRecenter
    property real pointerScale: Defaults.pointerScale

    // Where the pointer is (ptr), where the view has eased to (ease), and the
    // point the view is measured from (ref). With parallaxRecenter 0 each
    // surface measures against the middle of its own monitor, so the view stays
    // where the pointer leaves it: parallax. Give it a few seconds and ref
    // creeps after the pointer, so movement pushes the view and it settles back
    // to centre: a sway. Same formula, one knob.
    property real ptrX: 0
    property real ptrY: 0
    property real easeX: 0
    property real easeY: 0
    property real refX: 0
    property real refY: 0
    property bool pointed: false        // rainglass-pointer has said something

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

        // Eased on this clock like everything else, so the uniforms still only
        // change 60 times a second whatever the monitor runs at, and the view
        // can never snap to a flick of the mouse.
        if (parallax !== 0 && pointed) {
            easeX = chase(easeX, ptrX, dt, parallaxEase);
            easeY = chase(easeY, ptrY, dt, parallaxEase);
            if (parallaxRecenter > 0) {
                refX = chase(refX, easeX, dt, parallaxRecenter);
                refY = chase(refY, easeY, dt, parallaxRecenter);
            }
        }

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
            root.step(Math.min(0.1, (now - last) / 1000));
            last = now;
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

    // ── where the mouse is ───────────────────────────────────────────────────
    // rainglass-pointer prints "<x> <y>" in the compositor's global logical
    // pixels, at most once per frame. It is handed the monitor rectangles
    // because clamping to them is what keeps its reckoning locked to the real
    // cursor, so it is restarted whenever the monitors move (or the scale that
    // calibrates it changes). Not restarted when it *exits*: it exits when it
    // cannot read the device, which asking again will not fix. Parallax then
    // stays off and the rain carries on, so a missing mouse is not a fault.
    readonly property var screenRects:
        Quickshell.screens.map(s => s.x + "," + s.y + "," + s.width + "," + s.height)

    function syncPointer() {
        if (pointer.running) pointer.running = false;
        if (root.parallax !== 0 && root.screenRects.length > 0) pointer.running = true;
    }
    onScreenRectsChanged: syncPointer()
    onParallaxChanged: syncPointer()
    onPointerScaleChanged: syncPointer()
    Component.onCompleted: syncPointer()

    Process {
        id: pointer
        command: Defaults.pointerCmd
            .concat(["--scale", String(root.pointerScale)])
            .concat(root.screenRects)
        stdout: SplitParser {
            onRead: line => {
                const at = line.split(" ");
                if (at.length !== 2) return;
                const x = parseFloat(at[0]), y = parseFloat(at[1]);
                if (isNaN(x) || isNaN(y)) return;
                root.ptrX = x;
                root.ptrY = y;
                // The first reading is where the view starts from: easing in
                // from 0,0 would slide the whole scene across at login.
                if (!root.pointed) {
                    root.easeX = x; root.easeY = y;
                    root.refX = x; root.refY = y;
                    root.pointed = true;
                }
            }
        }
        stderr: SplitParser { onRead: line => console.warn(line) }
        onExited: code => {
            if (code !== 0)
                console.warn("rainglass: no parallax, rainglass-pointer exited " + code);
        }
    }

    // ── one surface per monitor ──────────────────────────────────────────────
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            readonly property var src: root.sources[modelData.name] || null

            // ── this monitor's share of the parallax ─────────────────────────
            // How far off centre the pointer is, -1 to 1 at this monitor's own
            // edges (so the feel is the same on a 21:9 and a 16:9), and a third
            // again beyond them: with the pointer on the other monitor this one
            // reads as being looked at from the side rather than freezing at
            // its edge. uShift is screen UV with y flipped, because the shader
            // counts y up; x divides by the width so both axes travel the same
            // number of pixels.
            readonly property real pivotX: root.parallaxRecenter > 0 ? root.refX
                                                                     : modelData.x + modelData.width / 2
            readonly property real pivotY: root.parallaxRecenter > 0 ? root.refY
                                                                     : modelData.y + modelData.height / 2
            readonly property real offX: Math.max(-1.35, Math.min(1.35,
                (root.easeX - pivotX) / Math.max(1, modelData.width / 2)))
            readonly property real offY: Math.max(-1.35, Math.min(1.35,
                (root.easeY - pivotY) / Math.max(1, modelData.height / 2)))
            readonly property point shift: (root.parallax === 0 || !root.pointed)
                ? Qt.point(0, 0)
                : Qt.point(root.parallax * offX * modelData.height / Math.max(1, modelData.width),
                           -root.parallax * offY)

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
                    property real uDepth: root.parallaxDepth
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
            if (key === "lightning") {
                root.lightning = ["1", "true", "on", "yes"].indexOf(value.toLowerCase()) >= 0;
                return "ok";
            }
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
            // Parallax is not weather, so it does not make the look "custom"
            // and no preset touches it.
            case "parallax": root.parallax = v; return "ok";
            case "parallaxDepth": root.parallaxDepth = v; return "ok";
            case "parallaxEase": root.parallaxEase = Math.max(0.01, v); return "ok";
            case "parallaxRecenter": root.parallaxRecenter = v; return "ok";
            case "pointerScale": root.pointerScale = v; return "ok";
            default: return "unknown setting: " + key
                + " (rain, fog, dropSize, speed, wind, outside, gloom, lightning,"
                + " parallax, parallaxDepth, parallaxEase, parallaxRecenter, pointerScale)";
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
                parallax: r(root.parallax), parallaxDepth: r(root.parallaxDepth),
                parallaxEase: r(root.parallaxEase), parallaxRecenter: r(root.parallaxRecenter),
                pointerScale: r(root.pointerScale),
                // Whether the mouse is actually being tracked, which is the one
                // part of the parallax that can quietly not be working.
                pointer: root.parallax === 0 ? "off" : (root.pointed ? "tracking" : "waiting"),
                monitors: root.sources
            });
        }
    }
}
