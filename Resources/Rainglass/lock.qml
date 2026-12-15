// ============================================================================
// Rainlock: the lock screen, with rain on the glass (Quickshell)
// ============================================================================
// Run by rainlock.service as `qs --path <store dir>`. The store dir holds this
// file as shell.qml, the same rain.frag.qsb and defaults.js as rainglass, lock.js
// (PAM service, cava command), and fonts/ (Anurati, Orbitron Light).
// Modules/Desktop/rainglass.nix builds it; `rainlock` (noctalia's idle lock and
// the session menu's Lock) starts the service. See Claude/rainglass.md → Rainlock.
//
// It is a real session lock (ext-session-lock-v1), so while it is up the
// compositor shows nothing but these surfaces — which is why it draws the
// wallpaper and the rain itself instead of letting rainglass show through.
//
// Safety, in order:
//   - the lock is taken within 1 s of starting, as soon as the wallpaper is
//     loaded (see `takeLock`), and given back only on a PAM success, by
//     setting `locked = false` BEFORE quitting;
//   - if this dies while locked, niri keeps the screens locked (blank) and
//     rainlock.service starts it again, which takes the lock back over;
//   - if it keeps dying, the service gives up and its OnFailure runs noctalia's
//     own lock screen instead (rainlock-fallback.service).
//   - if the compositor refuses the lock (another locker already holds it),
//     this exits 3, which the service treats as done.
// ============================================================================
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Pam
import Quickshell.Services.Mpris
import "defaults.js" as Defaults
import "lock.js" as Lock

ShellRoot {
    id: root

    // ── unlocking ─────────────────────────────────────────────────────────────
    // Shared by every monitor's surface: type on either, both show the dots.
    property string typed: ""
    property bool busy: false
    property bool unlocking: false
    property bool leaving: false   // the password took: every surface fades out together
    property int fails: 0          // each wrong password bumps it, which shakes the dots
    property int heldDots: 0       // the dots of the password that failed, shaken then let go
    property string note: ""       // a PAM message worth showing (tries left, an error)

    // The fade out, shorter than the 700 ms in: coming back to work should not be
    // made to wait on an animation the way arriving at the lock can be.
    readonly property int fadeOutMs: 320

    function submit() {
        if (busy || unlocking || typed === "") return;
        note = "";
        busy = true;
        if (!pam.start()) {
            busy = false;
            note = "Could not start the password check";
        }
    }

    // Let the clock, date and dots fade away before handing the screen back, so
    // the last frame the lock shows is the bare wallpaper under the rain — the
    // same picture the desktop is already showing, which is what keeps the join
    // off black. The rain itself never fades; see `stage` below.
    //
    // ⚠️ The lock is still HELD while it fades. Releasing it first would let the
    // compositor tear the surfaces down mid-fade, so there would be nothing left
    // to watch. `leave()` is what finally gives it back.
    // ⚠️ The TIMER is the authority, not the animation's onFinished: a stalled or
    // never-started fade must not be able to strand the session locked. Every
    // path out of `unlock()` therefore ends at `leave()` within `interval`.
    function unlock() {
        if (unlocking) return;
        unlocking = true;
        leaving = true;
        leaveTimer.start();
    }

    function leave() {
        // Give the lock back first: quitting while locked leaves the screens
        // blank and locked, which is the point of a session lock.
        lock.locked = false;
        Qt.quit();
    }

    Timer {
        id: leaveTimer
        interval: root.fadeOutMs + 60   // the fade, plus a frame or two
        repeat: false
        onTriggered: root.leave()
    }

    PamContext {
        id: pam
        config: Lock.pamService
        configDirectory: Lock.pamDir

        // pam_unix asks for the password once; anything else it says (faillock's
        // "the account is locked", say) is shown under the dots.
        onPamMessage: {
            if (pam.responseRequired) {
                pam.respond(root.typed);
            } else if (pam.message !== "") {
                root.note = pam.message;
            }
        }

        onCompleted: result => {
            root.busy = false;
            if (result === PamResult.Success) {
                root.unlock();
                return;
            }
            root.heldDots = root.typed.length;
            root.typed = "";
            root.fails += 1;
            if (result === PamResult.MaxTries) root.note = "Too many tries. Wait a moment";
            else if (result === PamResult.Error) root.note = root.note || "The password check failed";
        }

        onError: err => {
            root.busy = false;
            root.heldDots = root.typed.length;
            root.typed = "";
            root.fails += 1;
            root.note = "Could not check the password (PAM error " + err + ")";
        }
    }

    // ── the lock itself ──────────────────────────────────────────────────────
    WlSessionLock {
        id: lock
        // Taken by takeLock(), not here — see "when to take the lock" below.
        locked: false

        // Locked → unlocked without us asking: the compositor refused the lock
        // (another locker holds it) or ended it. Nothing to guard; leave.
        onLockedChanged: {
            if (!locked && !root.unlocking) {
                console.warn("rainlock: the compositor refused or ended the lock");
                Qt.exit(3);
            }
        }

        WlSessionLockSurface {
            id: surf
            color: "#06080b"

            readonly property var src: root.sources[surf.screen ? surf.screen.name : ""] || null
            readonly property real dpr: surf.screen ? surf.screen.devicePixelRatio : 1
            // Sized for 1080 lines; DP-2 (2560x1080) and HDMI-A-1 (1920x1080) are both 1.
            readonly property real s: Math.max(0.6, Math.min(surf.height / 1080, surf.width / 1920))

            // This monitor's share of the drift, as shell.qml's surfaces work
            // it out: y flipped for the shader, and x divided by the width so
            // both axes travel the same number of pixels. `root.springs` holds
            // where this monitor's view is, the desktop's way (see "drift").
            readonly property var spring: root.springs[surf.screen ? surf.screen.name : ""] || [0, 0, 0, 0]
            readonly property point shift: Qt.point(root.driftTravel * spring[0] * surf.height / Math.max(1, surf.width),
                                                    -root.driftTravel * spring[1])

            // ── wallpaper + rain ────────────────────────────────────────────
            Item {
                id: stage
                anchors.fill: parent
                // ⭐ THE RAIN DOES NOT FADE. The lock arrives already raining over
                // the wallpaper, because wallpaper + rain is exactly what the
                // desktop behind it is already showing — so both ends of the lock
                // are a wallpaper-to-wallpaper join and never pass through black.
                //
                // ⚠️ Fading `stage` is what caused that black, and it is not
                // obvious why: `hideSource: true` on the ShaderEffectSource below
                // means `scene` (the gradient and the wallpaper) is NEVER drawn
                // directly — it exists only as a texture the shader samples. The
                // ShaderEffect is therefore the one and only visible layer, so
                // dimming it does not reveal the wallpaper, it reveals
                // `surf.color` (#06080b). Do not re-add an opacity fade here.
                //
                // Only the chrome — the clock, the date, the dots, the player —
                // fades, and `chrome` is what drives it.
                opacity: ready ? 1 : 0
                property real chrome: 0

                // Both are explicit `target`/`property` animations rather than a
                // `NumberAnimation on chrome` value source: a value source OWNS
                // the property it is written on, so a second animation driving
                // the same property is not reliably in charge of it.
                readonly property bool ready: wall.status === Image.Ready || wall.status === Image.Error
                                              || (root.sourcesDone && !surf.src)
                onReadyChanged: if (ready && !root.leaving) { scene.refresh(); fadeIn.start(); }
                NumberAnimation {
                    id: fadeIn
                    target: stage
                    property: "chrome"
                    to: 1
                    duration: 700
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    id: fadeOut
                    target: stage
                    property: "chrome"
                    to: 0
                    duration: root.fadeOutMs
                    easing.type: Easing.InCubic
                }

                // Driven from root, not by an id: this surface is instantiated
                // once per monitor, so `stage` is not reachable from `unlock()` —
                // and every monitor has to fade at the same moment anyway.
                Connections {
                    target: root
                    function onLeavingChanged() {
                        if (root.leaving) { fadeIn.stop(); fadeOut.start(); }
                    }
                }

                // What the glass sits in front of: the wallpaper, fitted like
                // skwd fits it, over a dark gradient that only shows if there is
                // no picture (skwd down) or a fit mode leaves bars.
                Item {
                    id: scene
                    anchors.fill: parent
                    function refresh() { tex.scheduleUpdate(); }
                    onWidthChanged: refresh()
                    onHeightChanged: refresh()

                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#1a2230" }
                            GradientStop { position: 1.0; color: "#07090d" }
                        }
                    }
                    Image {
                        id: wall
                        anchors.fill: parent
                        source: root.wallUrl(surf.src)
                        fillMode: root.wallFill(surf.src)
                        sourceSize: root.wallSize(surf.screen)
                        asynchronous: true
                        // cache: true is what makes the preload count: the same
                        // url, size and fill mode as `preload` below is a cache
                        // hit, which Qt hands back Ready at once even with
                        // asynchronous on — so the surface's first frame has the
                        // picture. (A miss still loads in the background.)
                        cache: true
                        onStatusChanged: if (status === Image.Ready) scene.refresh()
                    }
                }
                ShaderEffectSource {
                    id: tex
                    sourceItem: scene
                    hideSource: true
                    live: false
                    mipmap: true
                    smooth: true
                }
                // The same shader as rainglass; uMix 0 with one picture.
                ShaderEffect {
                    anchors.fill: parent
                    fragmentShader: Qt.resolvedUrl("rain.frag.qsb")
                    property variant uTexA: tex
                    property variant uTexB: tex
                    property point uRes: Qt.point(width * surf.dpr, height * surf.dpr)
                    property real uTime: root.sim
                    property real uRain: Defaults.rain
                    property real uFog: Defaults.fog
                    property real uSize: Defaults.dropSize
                    property real uWind: Defaults.wind
                    property real uOutside: Defaults.outside
                    property real uGloom: Defaults.gloom
                    property real uFlash: root.flash
                    property real uMix: 0
                    property point uShift: surf.shift
                    property real uDepth: root.desktop ? root.desktop.driftDepth : Defaults.driftDepth
                }

                // A soft shade behind the clock so it reads on a bright picture.
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeWidth: -1
                        fillGradient: RadialGradient {
                            centerX: stage.width / 2; centerY: stage.height * 0.46
                            focalX: centerX; focalY: centerY
                            centerRadius: 620 * surf.s
                            GradientStop { position: 0.0; color: "#73000000" }
                            GradientStop { position: 0.55; color: "#33000000" }
                            GradientStop { position: 1.0; color: "#00000000" }
                        }
                        PathRectangle { x: 0; y: 0; width: stage.width; height: stage.height }
                    }
                }
            }

            // ── keys ────────────────────────────────────────────────────────
            // Typed straight into root.typed: no text field to style around, and
            // nothing the user types is ever drawn.
            Item {
                id: keys
                anchors.fill: parent
                focus: true
                Keys.onPressed: e => {
                    e.accepted = true;
                    if (root.busy || root.unlocking) return;
                    if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                        root.submit();
                    } else if (e.key === Qt.Key_Escape) {
                        root.typed = "";
                        root.note = "";
                    } else if (e.key === Qt.Key_Backspace) {
                        root.typed = (e.modifiers & Qt.ControlModifier) ? "" : root.typed.slice(0, -1);
                    } else if (e.text.length > 0 && e.text.charCodeAt(0) >= 32 && !(e.modifiers & Qt.ControlModifier)) {
                        root.typed += e.text;
                        root.note = "";
                    }
                }
            }
            // A click anywhere gives the keys back to the password.
            MouseArea {
                anchors.fill: parent
                onPressed: keys.forceActiveFocus()
            }

            // ── the clock ───────────────────────────────────────────────────
            Column {
                id: clock
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -40 * surf.s
                spacing: 18 * surf.s
                opacity: stage.chrome

                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#b0000000"
                    shadowBlur: 0.8
                    shadowVerticalOffset: 2
                    blurMax: 32
                }

                // Day name in Anurati. It has no digits, so the time and date
                // are Orbitron Light, the nearest in spirit.
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDate(root.now, "dddd").toUpperCase()
                    font.family: anurati.name
                    font.pixelSize: 88 * surf.s
                    font.letterSpacing: 16 * surf.s
                    color: "#ececec"
                    // letterSpacing pads the right of the last letter too.
                    leftPadding: font.letterSpacing
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 22 * surf.s
                    Rectangle {
                        width: 44 * surf.s; height: Math.max(1, surf.s)
                        anchors.verticalCenter: parent.verticalCenter
                        color: "#ffffff"; opacity: 0.35
                    }
                    Text {
                        text: Qt.formatTime(root.now, "h:mm AP")
                        font.family: orbitron.name
                        font.pixelSize: 34 * surf.s
                        font.letterSpacing: 6 * surf.s
                        leftPadding: font.letterSpacing
                        color: "#e2e2e2"
                    }
                    Rectangle {
                        width: 44 * surf.s; height: Math.max(1, surf.s)
                        anchors.verticalCenter: parent.verticalCenter
                        color: "#ffffff"; opacity: 0.35
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDate(root.now, "d MMMM yyyy").toUpperCase()
                    font.family: orbitron.name
                    font.pixelSize: 14 * surf.s
                    font.letterSpacing: 6 * surf.s
                    leftPadding: font.letterSpacing
                    color: "#bdbdbd"
                }
            }

            // ── the password: dots on a line ────────────────────────────────
            Item {
                id: entry
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: clock.bottom
                anchors.topMargin: 64 * surf.s
                width: 240 * surf.s
                height: 30 * surf.s
                opacity: stage.chrome

                property real shake: 0
                Connections {
                    target: root
                    function onFailsChanged() { shakeAnim.restart(); failGlow.restart(); }
                }
                SequentialAnimation {
                    id: shakeAnim
                    NumberAnimation { target: entry; property: "shake"; to: -14; duration: 50 }
                    NumberAnimation { target: entry; property: "shake"; to: 12; duration: 70 }
                    NumberAnimation { target: entry; property: "shake"; to: -8; duration: 70 }
                    NumberAnimation { target: entry; property: "shake"; to: 4; duration: 60 }
                    NumberAnimation { target: entry; property: "shake"; to: 0; duration: 60 }
                }
                property real fail: 0
                SequentialAnimation {
                    id: failGlow
                    NumberAnimation { target: entry; property: "fail"; to: 1; duration: 80 }
                    PauseAnimation { duration: 450 }
                    NumberAnimation { target: entry; property: "fail"; to: 0; duration: 700; easing.type: Easing.InOutQuad }
                }

                // While PAM checks: the dots breathe.
                property real pulse: 1
                SequentialAnimation on pulse {
                    running: root.busy
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) entry.pulse = 1
                    NumberAnimation { to: 0.35; duration: 420; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 420; easing.type: Easing.InOutSine }
                }

                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -4 * surf.s
                    visible: root.typed.length === 0 && !root.busy && entry.fail === 0
                    text: "TYPE TO UNLOCK"
                    font.family: orbitron.name
                    font.pixelSize: 11 * surf.s
                    font.letterSpacing: 5 * surf.s
                    leftPadding: font.letterSpacing
                    color: "#ffffff"
                    opacity: 0.42
                }

                Row {
                    id: dots
                    x: (parent.width - width) / 2 + entry.shake * surf.s
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: -4 * surf.s
                    spacing: 8 * surf.s
                    // After a wrong password the old dots stay a moment, red, to
                    // be shaken off, then fade out with the red.
                    readonly property bool held: root.typed.length === 0 && entry.fail > 0
                    opacity: held ? Math.min(1, entry.fail * 1.6) : entry.pulse
                    Repeater {
                        // A dot per character, up to what fits on the line.
                        model: Math.min(dots.held ? root.heldDots : root.typed.length, 16)
                        Rectangle {
                            width: 7 * surf.s; height: width; radius: width / 2
                            color: dots.held ? "#ff7a7a" : "#f2f2f2"
                        }
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    height: Math.max(1, surf.s)
                    color: Qt.rgba(1, 0.48 + 0.52 * (1 - entry.fail), 0.48 + 0.52 * (1 - entry.fail), 1)
                    opacity: root.typed.length > 0 || entry.fail > 0 ? 0.75 : 0.3
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }

                Text {
                    anchors.top: parent.bottom
                    anchors.topMargin: 14 * surf.s
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 520 * surf.s
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: root.note !== ""
                    text: root.note
                    font.pixelSize: 13 * surf.s
                    color: "#ffb4b4"
                    opacity: 0.85
                }
            }

            // ── now playing + visualizer ────────────────────────────────────
            Item {
                id: media
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 56 * surf.s
                width: Math.max(card.width, 420 * surf.s)
                height: card.height + bars.height + 18 * surf.s
                opacity: root.player ? stage.chrome : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 400 } }

                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#a0000000"
                    shadowBlur: 0.7
                    shadowVerticalOffset: 2
                    blurMax: 24
                }

                // Mirrored bars from cava, centred on a line above the card.
                Row {
                    id: bars
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    height: 56 * surf.s
                    spacing: 3 * surf.s
                    // Hidden until cava sends something, so no audio (cava
                    // failing, PipeWire down) shows no row at all.
                    opacity: root.playing && root.levels.length > 0 ? 0.55 : 0
                    Behavior on opacity { NumberAnimation { duration: 500 } }
                    Repeater {
                        model: Lock.bars
                        Item {
                            required property int index
                            width: 3 * surf.s
                            height: bars.height
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width
                                radius: width / 2
                                height: Math.max(width, bars.height * (root.levels[parent.index] || 0) / 100)
                                color: "#ffffff"
                            }
                        }
                    }
                }

                Row {
                    id: card
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    spacing: 16 * surf.s

                    ClippingRectangle {
                        width: 52 * surf.s; height: width
                        radius: 8 * surf.s
                        color: "#22ffffff"
                        visible: art.status === Image.Ready
                        Image {
                            id: art
                            anchors.fill: parent
                            source: root.player ? root.player.trackArtUrl : ""
                            sourceSize: Qt.size(width * surf.dpr, height * surf.dpr)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4 * surf.s
                        width: Math.min(implicitWidth, 360 * surf.s)
                        Text {
                            width: Math.min(implicitWidth, 360 * surf.s)
                            elide: Text.ElideRight
                            text: root.player ? root.player.trackTitle : ""
                            font.family: Lock.textFont
                            font.pixelSize: 15 * surf.s
                            font.weight: Font.Medium
                            color: "#f0f0f0"
                        }
                        Text {
                            width: Math.min(implicitWidth, 360 * surf.s)
                            elide: Text.ElideRight
                            text: root.player ? (root.player.trackArtist || root.player.identity) : ""
                            font.family: Lock.textFont
                            font.pixelSize: 13 * surf.s
                            color: "#c8c8c8"
                            opacity: 0.8
                        }
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6 * surf.s
                        leftPadding: 6 * surf.s
                        MediaButton {
                            glyph: "prev"; size: 34 * surf.s
                            enabled: root.player !== null && root.player.canGoPrevious
                            onClicked: root.player.previous()
                        }
                        MediaButton {
                            glyph: root.playing ? "pause" : "play"; size: 40 * surf.s
                            enabled: root.player !== null && root.player.canTogglePlaying
                            onClicked: root.player.togglePlaying()
                        }
                        MediaButton {
                            glyph: "next"; size: 34 * surf.s
                            enabled: root.player !== null && root.player.canGoNext
                            onClicked: root.player.next()
                        }
                    }
                }
            }
        }
    }

    // Media controls drawn as shapes, so no icon font is needed.
    component MediaButton: Item {
        id: btn
        property string glyph: "play"
        property real size: 36
        signal clicked()
        width: size; height: size
        opacity: !enabled ? 0.3 : hover.containsMouse ? 1 : 0.75
        Behavior on opacity { NumberAnimation { duration: 120 } }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "#ffffff"
            opacity: hover.pressed ? 0.22 : hover.containsMouse ? 0.12 : 0
        }
        Shape {
            anchors.centerIn: parent
            width: btn.size * 0.42; height: width
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "#ffffff"; strokeWidth: -1
                PathSvg {
                    path: {
                        const u = btn.size * 0.42 / 12;
                        const p = (x, y) => (x * u) + " " + (y * u);
                        switch (btn.glyph) {
                        case "pause": return "M" + p(2, 1) + " L" + p(5, 1) + " L" + p(5, 11) + " L" + p(2, 11) + " Z"
                                           + " M" + p(7, 1) + " L" + p(10, 1) + " L" + p(10, 11) + " L" + p(7, 11) + " Z";
                        case "next": return "M" + p(1, 1) + " L" + p(8, 6) + " L" + p(1, 11) + " Z"
                                          + " M" + p(9, 1) + " L" + p(11, 1) + " L" + p(11, 11) + " L" + p(9, 11) + " Z";
                        case "prev": return "M" + p(11, 1) + " L" + p(4, 6) + " L" + p(11, 11) + " Z"
                                          + " M" + p(1, 1) + " L" + p(3, 1) + " L" + p(3, 11) + " L" + p(1, 11) + " Z";
                        default: return "M" + p(2.5, 1) + " L" + p(11, 6) + " L" + p(2.5, 11) + " Z";
                        }
                    }
                }
            }
        }
        MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            enabled: btn.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }

    FontLoader { id: anurati; source: Qt.resolvedUrl("fonts/Anurati.otf") }
    FontLoader { id: orbitron; source: Qt.resolvedUrl("fonts/Orbitron-Light.otf") }

    // ── time ─────────────────────────────────────────────────────────────────
    property date now: new Date()
    Timer {
        // Ticks just after each second, so the minute turns over on time.
        interval: 1000 - (Date.now() % 1000) + 5
        repeat: true
        running: true
        onTriggered: { root.now = new Date(); interval = 1000 - (Date.now() % 1000) + 5; }
    }

    // ── drift ────────────────────────────────────────────────────────────────
    // The lock shows the view EXACTLY where the desktop has it, and moves it
    // exactly as the desktop would, so neither locking nor unlocking jumps the
    // picture (rock, 2026-12-15: "the img is jumping").
    //
    //   - The wander runs on the wall clock in both programs (shell.qml's
    //     driftT), so both compute the same swing at the same moment.
    //   - Each monitor starts from the desktop's own spring state (`rainglass
    //     status` → springs), and follows the same spring toward the same
    //     target: the wander where the desktop shows it, the middle where it
    //     holds still (windows open there, rain off or drying, drift off).
    //   - With the desktop rain not running there is nothing to match, so the
    //     lock holds still too: the desktop is showing skwd's picture unmoved.
    //
    // Before this the lock started its own wander from the middle at sin 0
    // and the desktop kept swinging underneath: a jump in, and another out.
    property var desktop: null          // `rainglass status`, or null
    property bool desktopDone: false
    readonly property real driftTravel: desktop ? desktop.driftTravel : Defaults.driftTravel
    readonly property real driftPeriod: desktop ? desktop.driftPeriod : Defaults.driftPeriod
    readonly property real driftSettle: desktop ? desktop.driftSettle : Defaults.driftSettle
    property real waveX: 0
    property real waveY: 0
    // name → [ox, oy, vx, vy], replaced every tick (a new object, so bindings see it).
    property var springs: ({})

    // Whether the desktop shows the wander on this monitor right now.
    function wandering(name) {
        return desktop !== null && desktop.drift && desktop.waveOn >= 1
            && (!desktop.driftDesktopOnly || (desktop.covered || []).indexOf(name) < 0);
    }

    Process {
        command: Lock.desktopCmd
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text || "{}");
                    // Not running answers {"raining": false, "running": false}.
                    if (d && d.springs) {
                        root.desktop = d;
                        root.springs = d.springs;
                        // Carried forward by however long the answer took
                        // (qs ipc starts a process), so the drops line up.
                        if (typeof d.sim === "number")
                            root.sim = d.sim + Math.max(0, (Date.now() - (d.at || Date.now())) / 1000) * (d.speed || 1);
                    }
                } catch (e) { console.warn("rainlock: could not read rainglass status:", e); }
                root.desktopDone = true;
            }
        }
        stderr: SplitParser { onRead: line => console.warn(line) }
        onExited: root.desktopDone = true
    }

    // The desktop's spring (shell.qml, win → onTicked), one step for every monitor.
    function stepSprings(dt) {
        const k = 5 / Math.max(0.05, driftSettle);
        const n = Math.max(1, Math.ceil(dt * 480)), h = dt / n;
        const out = {};
        for (let s = 0; s < Quickshell.screens.length; s++) {
            const name = Quickshell.screens[s].name;
            const on = wandering(name) ? 1 : 0;
            const tx = waveX * on, ty = waveY * on;
            let [ox, oy, vx, vy] = springs[name] || [0, 0, 0, 0];
            if (tx === 0 && ty === 0 && Math.abs(ox) + Math.abs(oy) < 1e-4 && Math.abs(vx) + Math.abs(vy) < 1e-4) {
                out[name] = [0, 0, 0, 0];
                continue;
            }
            for (let i = 0; i < n; i++) {
                vx += (k * k * (tx - ox) - 2 * k * vx) * h; ox += vx * h;
                vy += (k * k * (ty - oy) - 2 * k * vy) * h; oy += vy * h;
            }
            out[name] = [ox, oy, vx, vy];
        }
        springs = out;
    }

    // ── rain: rock's my.rainglass look, always raining ──────────────────────
    // Already on the glass when the lock fades in: the desktop behind was most
    // likely raining too, and rain that builds up from dry reads as a delay.
    property real sim: 37
    property real flash: 0
    property real flashT: -1
    property real nextFlash: 5

    function flashEnvelope(t) {
        const p1 = Math.exp(-Math.pow((t - 0.05) / 0.04, 2)) * 0.85;
        const p2 = Math.exp(-Math.pow((t - 0.24) / 0.05, 2));
        const tail = t > 0.24 ? Math.exp(-(t - 0.24) / 0.35) * 0.45 : 0;
        return Math.min(1, p1 + p2 + tail) * 0.75;
    }

    Timer {
        property double last: Date.now()
        interval: 16
        repeat: true
        running: true
        onTriggered: {
            const now = Date.now();
            const dt = Math.min(0.1, (now - last) / 1000);
            last = now;
            root.sim += dt * (root.desktop ? root.desktop.speed : Defaults.speed);
            // The wall clock, as shell.qml does it, so the two agree.
            const t = now / 1000;
            const w = 2 * Math.PI / Math.max(1, root.driftPeriod);
            root.waveX = 0.85 * Math.sin(w * t);
            root.waveY = 0.6 * Math.sin(w * t / 0.67);
            root.stepSprings(dt);
            if (Defaults.lightning) {
                root.nextFlash -= dt;
                if (root.nextFlash <= 0) {
                    root.flashT = 0;
                    root.nextFlash = (6 + Math.random() * 12) * (2 - Math.min(1, Defaults.rain));
                }
            }
            if (root.flashT >= 0) {
                root.flashT += dt;
                root.flash = root.flashEnvelope(root.flashT);
                if (root.flashT > 1.6) { root.flashT = -1; root.flash = 0; }
            }
        }
    }

    // ── the picture each surface will show ───────────────────────────────────
    // One place for the url, fill mode and size, because the preload below and
    // each surface's Image must ask for EXACTLY the same thing — Qt's pixmap
    // cache keys on all three, and a near miss is a second decode.
    function wallUrl(src) {
        return src ? "file://" + src.image.split("/").map(encodeURIComponent).join("/") : "";
    }
    function wallFill(src) {
        switch (src ? src.fill : "fill") {
        case "fit": return Image.PreserveAspectFit;
        case "stretch": return Image.Stretch;
        case "center": return Image.Pad;
        case "tile": return Image.Tile;
        default: return Image.PreserveAspectCrop;
        }
    }
    // By the screen rather than the surface: a lock surface can be 0x0 until
    // the compositor configures it, and that would be a different cache key.
    function wallSize(screen) {
        return screen ? Qt.size(screen.width * screen.devicePixelRatio, screen.height * screen.devicePixelRatio)
                      : Qt.size(0, 0);
    }

    // ── when to take the lock ────────────────────────────────────────────────
    // The lock used to be taken the moment this started. From that instant
    // niri shows nothing but lock surfaces, and ours stayed near-black until
    // rainglass-sources answered (up to 1.5 s) and the wallpaper decoded —
    // the black flash on Mod+L and on idle. Now the pictures are found and
    // decoded FIRST, off screen, and the lock is taken once they are, so the
    // lock's first frame is already the wallpaper under the rain.
    //
    // ⚠ The 1 s timer is the authority: however slow skwd or the decode is,
    // the screen is locked within 1 s of `rainlock`. A surface whose picture
    // was not ready by then just comes in late, as it always did.
    property bool lockTaken: false
    function takeLock() {
        if (lockTaken || unlocking) return;
        lockTaken = true;
        lock.locked = true;
    }
    Timer { interval: 1000; running: true; onTriggered: root.takeLock() }

    readonly property bool primed: {
        if (!sourcesDone || !desktopDone) return false;
        for (let i = 0; i < preload.instances.length; i++)
            if (!preload.instances[i].settled) return false;
        return true;
    }
    onPrimedChanged: if (primed) takeLock()

    // Never shown: these exist to put each monitor's picture into Qt's pixmap
    // cache before there is a lock surface to show it on.
    Variants {
        id: preload
        model: Quickshell.screens
        Image {
            required property var modelData
            readonly property var src: root.sources[modelData.name] || null
            readonly property bool settled: !src || status === Image.Ready || status === Image.Error
            visible: false
            source: root.wallUrl(src)
            fillMode: root.wallFill(src)
            sourceSize: root.wallSize(modelData)
            asynchronous: true
            cache: true
        }
    }

    // ── which picture is on each monitor (read once) ─────────────────────────
    // (Also read once before locking: where the desktop's view is — see "drift".)
    property var sources: ({})
    property bool sourcesDone: false
    Process {
        command: [Defaults.sourcesCmd]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.sources = JSON.parse(text || "{}"); }
                catch (e) { console.warn("rainlock: could not read the wallpaper list:", e); }
                root.sourcesDone = true;
            }
        }
        stderr: SplitParser { onRead: line => console.warn(line) }
        onExited: root.sourcesDone = true
    }
    // skwd slow to answer: come in over the dark gradient rather than wait.
    Timer { interval: 1500; running: true; onTriggered: root.sourcesDone = true }

    // ── what is playing ──────────────────────────────────────────────────────
    // The player playing now, else one paused on a track. skwd-music is skwd's
    // inert MPRIS player (no metadata, claims every capability); noctalia
    // blacklists it for the same reason.
    readonly property var player: {
        let paused = null;
        for (const p of Mpris.players.values) {
            if (!p || (p.dbusName || "").indexOf("skwd") >= 0 || !p.trackTitle) continue;
            if (p.isPlaying) return p;
            if (!paused && p.playbackState === MprisPlaybackState.Paused) paused = p;
        }
        return paused;
    }
    readonly property bool playing: player !== null && player.isPlaying

    // cava, only while something plays: raw ascii, `;` between bars, a frame
    // per line, each bar 0-100 (lock.js has the command, cava.conf the rest).
    // Started and stopped by hand rather than bound: if cava exits on its own
    // (PipeWire restarting), a binding would not start it again.
    property var levels: []
    onPlayingChanged: cava.running = playing
    Process {
        id: cava
        command: Lock.cavaCmd
        stdout: SplitParser {
            onRead: line => {
                const out = [];
                for (const v of line.split(";")) if (v !== "") out.push(+v);
                root.levels = out;
            }
        }
        onRunningChanged: {
            if (running) return;
            root.levels = [];
            if (root.playing) cavaRetry.restart();
        }
    }
    Timer { id: cavaRetry; interval: 3000; onTriggered: cava.running = root.playing }
    Component.onCompleted: cava.running = playing
}
