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
//   - the lock is taken the moment this starts (`locked: true`), and given back
//     only on a PAM success, by setting `locked = false` BEFORE quitting;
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
    property int fails: 0          // each wrong password bumps it, which shakes the dots
    property int heldDots: 0       // the dots of the password that failed, shaken then let go
    property string note: ""       // a PAM message worth showing (tries left, an error)

    function submit() {
        if (busy || unlocking || typed === "") return;
        note = "";
        busy = true;
        if (!pam.start()) {
            busy = false;
            note = "Could not start the password check";
        }
    }

    function unlock() {
        unlocking = true;
        // Give the lock back first: quitting while locked leaves the screens
        // blank and locked, which is the point of a session lock.
        lock.locked = false;
        Qt.quit();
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
        locked: true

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

            // This monitor's share of the parallax, exactly as shell.qml's
            // surfaces work it out: -1 to 1 at this monitor's own edges, a
            // third again beyond them, y flipped for the shader, and x divided
            // by the width so both axes travel the same number of pixels.
            readonly property real originX: surf.screen ? surf.screen.x : 0
            readonly property real originY: surf.screen ? surf.screen.y : 0
            readonly property real pivotX: root.parallaxRecenter > 0 ? root.refX
                                                                     : originX + surf.width / 2
            readonly property real pivotY: root.parallaxRecenter > 0 ? root.refY
                                                                     : originY + surf.height / 2
            readonly property real offX: Math.max(-1.35, Math.min(1.35,
                (root.easeX - pivotX) / Math.max(1, surf.width / 2)))
            readonly property real offY: Math.max(-1.35, Math.min(1.35,
                (root.easeY - pivotY) / Math.max(1, surf.height / 2)))
            readonly property point shift: (root.parallax === 0 || !root.pointed)
                ? Qt.point(0, 0)
                : Qt.point(root.parallax * offX * surf.height / Math.max(1, surf.width),
                           -root.parallax * offY)

            // ── wallpaper + rain ────────────────────────────────────────────
            Item {
                id: stage
                anchors.fill: parent
                opacity: 0
                // In from the dark once the picture is ready (or known missing).
                readonly property bool ready: wall.status === Image.Ready || wall.status === Image.Error
                                              || (root.sourcesDone && !surf.src)
                onReadyChanged: if (ready) { scene.refresh(); fadeIn.start(); }
                NumberAnimation on opacity {
                    id: fadeIn
                    running: false
                    to: 1
                    duration: 700
                    easing.type: Easing.OutCubic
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
                        source: surf.src ? "file://" + surf.src.image.split("/").map(encodeURIComponent).join("/") : ""
                        fillMode: {
                            switch (surf.src ? surf.src.fill : "fill") {
                            case "fit": return Image.PreserveAspectFit;
                            case "stretch": return Image.Stretch;
                            case "center": return Image.Pad;
                            case "tile": return Image.Tile;
                            default: return Image.PreserveAspectCrop;
                            }
                        }
                        sourceSize: Qt.size(surf.width * surf.dpr, surf.height * surf.dpr)
                        asynchronous: true
                        cache: false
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
                    property real uDepth: root.parallaxDepth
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
            // Also where the parallax gets the pointer. It sits under
            // everything, so the three media buttons (the only other thing
            // here that wants hover) shadow it and the view holds while the
            // mouse is on one of them — which is a 40 px strip you are
            // clicking, not looking at.
            MouseArea {
                anchors.fill: parent
                hoverEnabled: root.parallax !== 0
                onPressed: keys.forceActiveFocus()
                onPositionChanged: mouse => root.track(surf.originX + mouse.x,
                                                       surf.originY + mouse.y)
                // The pointer can already be over this surface when the lock
                // maps, which arrives as an enter rather than a move.
                onContainsMouseChanged: if (containsMouse)
                    root.track(surf.originX + mouseX, surf.originY + mouseY)
            }

            // ── the clock ───────────────────────────────────────────────────
            Column {
                id: clock
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -40 * surf.s
                spacing: 18 * surf.s
                opacity: stage.opacity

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
                opacity: stage.opacity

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
                opacity: root.player ? stage.opacity : 0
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

    // ── parallax ─────────────────────────────────────────────────────────────
    // my.rainglass's values, and the same arithmetic as shell.qml — but none of
    // its machinery. A session lock holds the pointer exclusively while it is
    // up, so a MouseArea here is handed the true cursor position; there is
    // nothing to reckon and rainglass-pointer is not involved. Each surface
    // hands its own local position back in global coordinates, so the monitor
    // the mouse is *not* on is looked at from the side rather than frozen.
    property real parallax: Defaults.parallax
    property real parallaxDepth: Defaults.parallaxDepth
    property real parallaxEase: Defaults.parallaxEase
    property real parallaxRecenter: Defaults.parallaxRecenter

    property real ptrX: 0
    property real ptrY: 0
    property real easeX: 0
    property real easeY: 0
    property real refX: 0
    property real refY: 0
    property bool pointed: false

    function chase(cur, to, dt, tau) {
        return cur + (to - cur) * (1 - Math.exp(-dt / tau));
    }

    // Nothing has moved the mouse yet when the lock comes up, so the view
    // starts dead centre and the first movement eases it out from there.
    function track(gx, gy) {
        if (root.parallax === 0)
            return;
        root.ptrX = gx;
        root.ptrY = gy;
        if (!root.pointed) {
            root.easeX = gx; root.easeY = gy;
            root.refX = gx; root.refY = gy;
            root.pointed = true;
        }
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
            root.sim += dt * Defaults.speed;
            if (root.parallax !== 0 && root.pointed) {
                root.easeX = root.chase(root.easeX, root.ptrX, dt, root.parallaxEase);
                root.easeY = root.chase(root.easeY, root.ptrY, dt, root.parallaxEase);
                if (root.parallaxRecenter > 0) {
                    root.refX = root.chase(root.refX, root.easeX, dt, root.parallaxRecenter);
                    root.refY = root.chase(root.refY, root.easeY, dt, root.parallaxRecenter);
                }
            }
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

    // ── which picture is on each monitor (read once) ─────────────────────────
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
