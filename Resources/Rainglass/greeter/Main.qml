// ============================================================================
// Rainglass greeter: the SDDM login screen, with rain on the glass
// ============================================================================
// The same rain, over the same wallpaper, in the same type as Rainlock
// (Resources/Rainglass/lock.qml) — so the screen you log in at and the screen
// you unlock at are the same screen. Modules/Boot/sddm.nix builds the theme
// directory this is the MainScript of: this file, rain.frag.qsb (the very same
// compiled shader rainglass and rainlock draw), defaults.js (generated from
// my.rainglass), fonts/ and wallpaper.jpg (the baked fallback).
//
// Why this is a port and not a shared file: Rainlock is a Quickshell program —
// it holds an ext-session-lock, talks to PAM itself and reads MPRIS. The SDDM
// greeter is SDDM's own Qt Quick app: it hands the theme a `sddm` object to log
// in with, a `userModel` and a `sessionModel`, and nothing else. Everything
// visible, though, is plain Qt Quick in both, so the wallpaper, the shader, the
// drift, the clock and the dots-on-a-line are the same code with the Quickshell
// plumbing cut away.
//
// ⛔ Do not import Quickshell anything here. The greeter is not a Wayland
// layer-shell client, and an unresolved import makes SDDM fall back to its
// built-in embedded theme — which looks like "the theme didn't apply" rather
// than an error (see Modules/Boot/sddm.nix on Qt5Compat).
//
// The wallpaper: SDDM runs as the `sddm` user and /home/rock is 0700, so the
// greeter cannot read skwd's picture where skwd keeps it. A user path unit
// copies the current one, as a JPEG, to a world-readable spot on every
// wallpaper change (my.rainglass.greeter in Modules/Desktop/rainglass.nix);
// if it isn't there — a fresh install, or skwd never applied anything — the
// Image falls back to the one baked into the theme.
//
// See Claude/rainglass.md → The greeter.
// ============================================================================
import QtQuick
import QtQuick.Window
import QtQuick.Effects
import QtQuick.Shapes
import "defaults.js" as Defaults

Rectangle {
    id: root
    width: Screen.width
    height: Screen.height
    color: "#06080b"

    // Sized for 1080 lines, exactly as lock.qml does it.
    readonly property real s: Math.max(0.6, Math.min(height / 1080, width / 1920))
    readonly property real dpr: Screen.devicePixelRatio

    // ── what is on the glass ─────────────────────────────────────────────────
    // The greeter never changes weather: it rains at my.rainglass's own
    // settings, eased in from dry so the rain builds up as the screen appears
    // instead of being there already.
    property real rain: 0
    property real fog: 0
    property real outside: 0
    property real gloom: 0
    property real sim: 37          // mid-cycle, so drops are already about
    property real flash: 0
    property real flashT: -1
    property real nextFlash: 4

    // ── drift ────────────────────────────────────────────────────────────────
    // The same slow wander as the desktop and the lock. There are no windows
    // to hold it still for here, so drift.desktopOnly does not apply: if drift
    // is on at all, the greeter drifts.
    property real driftT: 0
    property real waveX: 0
    property real waveY: 0
    property real waveOn: 0

    readonly property point shift: Qt.point(Defaults.driftTravel * waveX * waveOn * height / Math.max(1, width),
                                            -Defaults.driftTravel * waveY * waveOn)

    property date now: new Date()

    function chase(cur, to, dt, tau) {
        return cur + (to - cur) * (1 - Math.exp(-dt / tau));
    }

    function flashEnvelope(t) {
        const p1 = Math.exp(-Math.pow((t - 0.05) / 0.04, 2)) * 0.85;
        const p2 = Math.exp(-Math.pow((t - 0.24) / 0.05, 2));
        const tail = t > 0.24 ? Math.exp(-(t - 0.24) / 0.35) * 0.45 : 0;
        return Math.min(1, p1 + p2 + tail) * 0.75;
    }

    function step(dt) {
        rain = chase(rain, Defaults.rain, dt, 2.0);
        fog = chase(fog, Defaults.fog, dt, 3.5);
        outside = chase(outside, Defaults.outside, dt, 1.5);
        gloom = chase(gloom, Defaults.gloom, dt, 2.5);
        sim += dt * Defaults.speed;

        driftT += dt;
        const w = 2 * Math.PI / Math.max(1, Defaults.driftPeriod);
        waveX = 0.85 * Math.sin(w * driftT);
        waveY = 0.6 * Math.sin(w * driftT / 0.67);
        waveOn = Defaults.drift && stage.opacity >= 1 ? 1 : 0;

        if (Defaults.lightning && rain > 0.15) {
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
    }

    // 60 fps whatever the monitor runs at, as rainglass does. The scene only
    // redraws when these values change.
    Timer {
        property double last: Date.now()
        interval: 16
        repeat: true
        running: true
        onTriggered: {
            const t = Date.now();
            // Never a negative frame, as shell.qml: a wall clock stepped
            // backwards would otherwise arrive as one huge negative dt.
            const dt = Math.max(0, Math.min(0.1, (t - last) / 1000));
            last = t;
            root.step(dt);
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    FontLoader { id: anurati; source: Qt.resolvedUrl("fonts/Anurati.otf") }
    FontLoader { id: orbitron; source: Qt.resolvedUrl("fonts/Orbitron-Light.otf") }

    // The pointer keeps its shape; SDDM's default is the busy cursor on some
    // setups, and the greeter has nothing to wait for.
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.ArrowCursor
        z: -1
    }

    // ── login ────────────────────────────────────────────────────────────────
    property string typed: ""
    property bool busy: false
    property int fails: 0
    property int heldDots: 0
    property string note: ""

    // Which account, and which session it logs into. One user is the normal
    // case on both desktops; Tab cycles if there is more than one.
    property int userIndex: (typeof userModel !== "undefined" && userModel.lastIndex >= 0)
                            ? userModel.lastIndex : 0
    property int sessionIndex: (typeof sessionModel !== "undefined" && sessionModel.lastIndex >= 0)
                               ? sessionModel.lastIndex : 0

    readonly property int userCount: typeof userModel !== "undefined" ? userModel.count : 0
    readonly property int sessionCount: typeof sessionModel !== "undefined" ? sessionModel.count : 0

    // SDDM's UserModel roles start at Qt.UserRole + 1 = NameRole; +2 is the
    // real name. The role numbers are the model's API, not a guess: sddm's
    // UserModel::UserRoles has NameRole first.
    function userField(offset) {
        if (typeof userModel === "undefined" || userModel.count === 0) return "";
        return userModel.data(userModel.index(root.userIndex, 0), Qt.UserRole + offset) || "";
    }
    readonly property string userName: userField(1)
    readonly property string userReal: userField(2)

    function sessionField(offset) {
        if (typeof sessionModel === "undefined" || sessionModel.count === 0) return "";
        return sessionModel.data(sessionModel.index(root.sessionIndex, 0), Qt.UserRole + offset) || "";
    }
    readonly property string sessionName: sessionField(4)

    function submit() {
        if (busy || typed === "") return;
        note = "";
        busy = true;
        sddm.login(root.userName, root.typed, root.sessionIndex);
    }

    Connections {
        target: typeof sddm !== "undefined" ? sddm : null

        // Wrong password. Keep the dots a moment, red, to be shaken off — the
        // same answer Rainlock gives.
        function onLoginFailed() {
            root.busy = false;
            root.heldDots = Math.min(root.typed.length, 16);
            root.typed = "";
            root.fails++;
            keys.forceActiveFocus();
        }

        // SDDM is switching to the session; nothing more to type. The day, clock
        // and dots fade away and the wallpaper is left raining, so the last frame
        // the greeter shows is the picture the session is about to show too.
        //
        // Nothing here blocks SDDM: it tears the greeter down on its own schedule
        // (measured ~5 s between the login call and "Greeter stopping"), so the
        // fade either finishes or is cut off by a teardown that was going to
        // happen anyway. It must never gate the login.
        function onLoginSucceeded() {
            root.busy = false;
            root.note = "";
            fadeIn.stop();
            fadeOut.start();
        }

        // PAM had something to say (an expired password, tries left).
        function onInformationMessage(message) {
            root.busy = false;
            root.note = message;
        }
    }

    // ── wallpaper + rain ─────────────────────────────────────────────────────
    Item {
        id: stage
        anchors.fill: parent
        // ⭐ THE RAIN DOES NOT FADE, the same as Rainlock: the greeter shows the
        // wallpaper the session will show, so letting the wallpaper stand at both
        // ends keeps the join off black. Only the chrome — the day, the clock,
        // the dots — fades, which is what `chrome` drives.
        //
        // ⚠️ Do not re-add an opacity fade on `stage`. `hideSource: true` on the
        // ShaderEffectSource below means `scene` (the gradient and the wallpaper)
        // is NEVER drawn directly — it is only a texture the shader samples — so
        // the ShaderEffect is the one visible layer, and dimming it reveals the
        // window's own near-black, not the wallpaper.
        //
        // `ready` is true on Image.Error too, so a greeter with no wallpaper at
        // all still appears instead of staying black.
        opacity: ready ? 1 : 0
        property real chrome: 0

        // Both are explicit `target`/`property` animations rather than a
        // `NumberAnimation on chrome` value source: a value source OWNS the
        // property it is written on, so a second animation driving the same
        // property is not reliably in charge of it.
        readonly property bool ready: wall.status === Image.Ready || wall.status === Image.Error
        onReadyChanged: if (ready) { scene.refresh(); fadeIn.start(); }
        // With the picture loaded synchronously `ready` can already be true
        // when bindings settle, and then onReadyChanged never fires — the
        // clock would stay at chrome 0. Start the fade here in that case.
        Component.onCompleted: if (ready && !fadeIn.running && chrome === 0) { scene.refresh(); fadeIn.start(); }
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
            duration: 320
            easing.type: Easing.InCubic
        }

        Item {
            id: scene
            anchors.fill: parent
            function refresh() { tex.scheduleUpdate(); }
            onWidthChanged: refresh()
            onHeightChanged: refresh()

            // Only shows if there is no picture at all, or a fit mode leaves bars.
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
                // The copy of the desktop's current wallpaper first; the one
                // baked into the theme if that is not there to be read.
                source: Defaults.greeterWall
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(root.width * root.dpr, root.height * root.dpr)
                // Loaded SYNCHRONOUSLY, on purpose. Asynchronous, the first
                // frames went out with `stage` still hidden (it waits for this),
                // which is the window's own near-black: Plymouth's picture →
                // near-black → the wallpaper snapping in. Synchronous, the
                // window's first frame already has the picture. It is a JPEG
                // no bigger than 3840x2160 (greeter-wall.sh shrinks it), so
                // the wait is a few tens of milliseconds, before anything
                // is shown — and Xorg's `-background none` keeps the splash's
                // last frame up meanwhile (Modules/Boot/sddm.nix).
                asynchronous: false
                cache: false
                onStatusChanged: {
                    if (status === Image.Error && source != Qt.resolvedUrl("wallpaper.jpg")) {
                        console.warn("rainglass-greeter: no wallpaper at " + source + "; using the baked one");
                        source = Qt.resolvedUrl("wallpaper.jpg");
                    } else if (status === Image.Ready) {
                        scene.refresh();
                    }
                }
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

        // The same shader as rainglass and rainlock; uMix 0 with one picture.
        ShaderEffect {
            anchors.fill: parent
            fragmentShader: Qt.resolvedUrl("rain.frag.qsb")
            property variant uTexA: tex
            property variant uTexB: tex
            property point uRes: Qt.point(width * root.dpr, height * root.dpr)
            property real uTime: root.sim
            property real uRain: root.rain
            property real uFog: root.fog
            property real uSize: Defaults.dropSize
            property real uWind: Defaults.wind
            property real uOutside: root.outside
            property real uGloom: root.gloom
            property real uFlash: root.flash
            property real uMix: 0
            property point uShift: root.shift
            property real uDepth: Defaults.driftDepth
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
                    centerRadius: 620 * root.s
                    GradientStop { position: 0.0; color: "#73000000" }
                    GradientStop { position: 0.55; color: "#33000000" }
                    GradientStop { position: 1.0; color: "#00000000" }
                }
                PathRectangle { x: 0; y: 0; width: stage.width; height: stage.height }
            }
        }
    }

    // ── keys ─────────────────────────────────────────────────────────────────
    // Typed straight into root.typed: no text field to style around, and
    // nothing typed is ever drawn. Rainlock does the same.
    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            e.accepted = true;
            if (root.busy) return;
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                root.submit();
            } else if (e.key === Qt.Key_Escape) {
                root.typed = "";
                root.note = "";
            } else if (e.key === Qt.Key_Backspace) {
                root.typed = (e.modifiers & Qt.ControlModifier) ? "" : root.typed.slice(0, -1);
            } else if (e.key === Qt.Key_Tab && root.userCount > 1) {
                root.typed = "";
                root.note = "";
                root.userIndex = (root.userIndex + 1) % root.userCount;
            } else if (e.key === Qt.Key_F2 && root.sessionCount > 1) {
                root.sessionIndex = (root.sessionIndex + 1) % root.sessionCount;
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
    // SDDM loads the theme into a Loader, which does not propagate `focus: true`.
    Timer { interval: 300; running: true; onTriggered: keys.forceActiveFocus() }

    // ── the clock ────────────────────────────────────────────────────────────
    Column {
        id: clock
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -40 * root.s
        spacing: 18 * root.s
        opacity: stage.chrome

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "#b0000000"
            shadowBlur: 0.8
            shadowVerticalOffset: 2
            blurMax: 32
        }

        // Day name in Anurati. It has no digits, so the time and date are
        // Orbitron Light, the nearest in spirit.
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDate(root.now, "dddd").toUpperCase()
            font.family: anurati.name
            font.pixelSize: 88 * root.s
            font.letterSpacing: 16 * root.s
            color: "#ececec"
            // letterSpacing pads the right of the last letter too.
            leftPadding: font.letterSpacing
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 22 * root.s
            Rectangle {
                width: 44 * root.s; height: Math.max(1, root.s)
                anchors.verticalCenter: parent.verticalCenter
                color: "#ffffff"; opacity: 0.35
            }
            Text {
                text: Qt.formatTime(root.now, "h:mm AP")
                font.family: orbitron.name
                font.pixelSize: 34 * root.s
                font.letterSpacing: 6 * root.s
                leftPadding: font.letterSpacing
                color: "#e2e2e2"
            }
            Rectangle {
                width: 44 * root.s; height: Math.max(1, root.s)
                anchors.verticalCenter: parent.verticalCenter
                color: "#ffffff"; opacity: 0.35
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDate(root.now, "d MMMM yyyy").toUpperCase()
            font.family: orbitron.name
            font.pixelSize: 14 * root.s
            font.letterSpacing: 6 * root.s
            leftPadding: font.letterSpacing
            color: "#bdbdbd"
        }
    }

    // ── the password: dots on a line ─────────────────────────────────────────
    Item {
        id: entry
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: clock.bottom
        anchors.topMargin: 56 * root.s
        width: 240 * root.s
        height: 54 * root.s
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

        // While SDDM checks: the dots breathe.
        property real pulse: 1
        SequentialAnimation on pulse {
            running: root.busy
            loops: Animation.Infinite
            onRunningChanged: if (!running) entry.pulse = 1
            NumberAnimation { to: 0.35; duration: 420; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1; duration: 420; easing.type: Easing.InOutSine }
        }

        // Who is logging in. The name only, in the same small Orbitron as the
        // date — Tab says itself only when there is another account to reach.
        Text {
            id: who
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            text: (root.userReal !== "" ? root.userReal : root.userName).toUpperCase()
                  + (root.userCount > 1 ? "   ·   TAB" : "")
            font.family: orbitron.name
            font.pixelSize: 11 * root.s
            font.letterSpacing: 5 * root.s
            leftPadding: font.letterSpacing
            color: "#ffffff"
            opacity: 0.55
        }

        Item {
            anchors.top: who.bottom
            anchors.topMargin: 16 * root.s
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            height: 30 * root.s

            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -4 * root.s
                visible: root.typed.length === 0 && !root.busy && entry.fail === 0
                text: "TYPE TO LOG IN"
                font.family: orbitron.name
                font.pixelSize: 11 * root.s
                font.letterSpacing: 5 * root.s
                leftPadding: font.letterSpacing
                color: "#ffffff"
                opacity: 0.42
            }

            Row {
                id: dots
                x: (parent.width - width) / 2 + entry.shake * root.s
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -4 * root.s
                spacing: 8 * root.s
                // After a wrong password the old dots stay a moment, red, to be
                // shaken off, then fade out with the red.
                readonly property bool held: root.typed.length === 0 && entry.fail > 0
                opacity: held ? Math.min(1, entry.fail * 1.6) : entry.pulse
                Repeater {
                    // A dot per character, up to what fits on the line.
                    model: Math.min(dots.held ? root.heldDots : root.typed.length, 16)
                    Rectangle {
                        width: 7 * root.s; height: width; radius: width / 2
                        color: dots.held ? "#ff7a7a" : "#f2f2f2"
                    }
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                height: Math.max(1, root.s)
                color: Qt.rgba(1, 0.48 + 0.52 * (1 - entry.fail), 0.48 + 0.52 * (1 - entry.fail), 1)
                opacity: root.typed.length > 0 || entry.fail > 0 ? 0.75 : 0.3
                Behavior on opacity { NumberAnimation { duration: 200 } }
            }

            // Caps Lock, and whatever PAM had to say, on one line under the
            // rule — never both, and nothing at all in the ordinary case.
            Text {
                anchors.top: parent.bottom
                anchors.topMargin: 14 * root.s
                anchors.horizontalCenter: parent.horizontalCenter
                width: 520 * root.s
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                readonly property bool caps: typeof keyboard !== "undefined" && keyboard.capsLock
                visible: text !== ""
                text: root.note !== "" ? root.note : (caps ? "CAPS LOCK IS ON" : "")
                font.family: root.note !== "" ? "" : orbitron.name
                font.pixelSize: root.note !== "" ? 13 * root.s : 11 * root.s
                font.letterSpacing: root.note !== "" ? 0 : 5 * root.s
                leftPadding: font.letterSpacing
                color: "#ffb4b4"
                opacity: 0.85
            }
        }
    }

    // ── session, and the way out ─────────────────────────────────────────────
    // Thin Orbitron along the bottom, in the same rules-and-letterspacing the
    // clock uses. The session only shows itself when there is a choice to make.
    Text {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: 48 * root.s
        anchors.bottomMargin: 40 * root.s
        opacity: stage.chrome * 0.5
        visible: root.sessionCount > 1 && root.sessionName !== ""
        text: root.sessionName.toUpperCase() + "   ·   F2"
        font.family: orbitron.name
        font.pixelSize: 11 * root.s
        font.letterSpacing: 5 * root.s
        leftPadding: font.letterSpacing
        color: "#ffffff"

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.sessionIndex = (root.sessionIndex + 1) % root.sessionCount;
                keys.forceActiveFocus();
            }
        }
    }

    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 48 * root.s
        anchors.bottomMargin: 40 * root.s
        spacing: 26 * root.s
        opacity: stage.chrome

        Repeater {
            model: [
                { label: "SLEEP",   can: typeof sddm !== "undefined" && sddm.canSuspend,  act: "suspend" },
                { label: "RESTART", can: typeof sddm !== "undefined" && sddm.canReboot,   act: "reboot" },
                { label: "OFF",     can: typeof sddm !== "undefined" && sddm.canPowerOff, act: "off" }
            ]
            Text {
                required property var modelData
                visible: modelData.can
                text: modelData.label
                font.family: orbitron.name
                font.pixelSize: 11 * root.s
                font.letterSpacing: 5 * root.s
                leftPadding: font.letterSpacing
                color: "#ffffff"
                opacity: tap.containsMouse ? 0.9 : 0.42
                Behavior on opacity { NumberAnimation { duration: 180 } }

                MouseArea {
                    id: tap
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (modelData.act === "suspend") sddm.suspend();
                        else if (modelData.act === "reboot") sddm.reboot();
                        else sddm.powerOff();
                    }
                }
            }
        }
    }
}
