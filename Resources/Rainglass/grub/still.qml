// ============================================================================
// One still frame of the rain, for the GRUB menu's background
// ============================================================================
// GRUB cannot animate anything and has no shaders: a gfxmenu theme is a static
// picture with text laid over it (Claude/rainglass.md → The GRUB menu). So the
// Rainglass GRUB theme's background is ONE FRAME of the real shader over a real
// wallpaper, rendered here and committed to the repo as
// Resources/Rainglass/grub/background.png.
//
// Run by Resources/Rainglass/grub-still.sh, by hand, from a workstation — never
// as part of a rebuild. Rendering needs a compositor and a GL stack, and the
// whole point of committing the result is that the system build needs neither.
// Re-run it after changing wallpaper if the boot menu should follow.
//
//   qml -I <qml path> still.qml -- <wallpaper> <out.png> <w> <h> <seed-seconds>
//
// It draws exactly what rainglass draws: the same rain.frag.qsb, the same
// uniforms, at my.rainglass's own settings — with the drift parked at centre,
// since one frame has nowhere to wander to.
// ============================================================================
import QtQuick
import QtQuick.Window
import "defaults.js" as Defaults

Window {
    id: win

    // ⛔ Qt.application.arguments is the WHOLE command line — the qml binary,
    // its own `-I <path>`, the .qml file, the `--`, and only then ours. Reading
    // it by a fixed index quietly picks up Qt's arguments instead: on
    // 2026-12-11 that made the output name "still.qml", and saveToFile
    // truncated this very file to nothing before returning false. So take
    // everything after the `--` and nothing before it.
    readonly property var args: {
        const all = Qt.application.arguments;
        const i = all.indexOf("--");
        return i < 0 ? [] : all.slice(i + 1);
    }

    readonly property string wallpaper: args[0] || ""
    readonly property string outFile: args[1] || "background.png"
    // Where in the rain's own clock to take the frame from. Any value gives a
    // valid frame; this is the dial to turn if the drops land awkwardly.
    readonly property real seed: Number(args[4] || 37)

    // What is rendered is what is saved, so the geometry is the picture's.
    width: Number(args[2] || 2560)
    height: Number(args[3] || 1080)
    visible: true
    color: "#06080b"
    title: "rainglass-grub-still"

    Item {
        id: scene
        anchors.fill: parent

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
            source: win.wallpaper === "" ? "" : "file://" + win.wallpaper.split("/").map(encodeURIComponent).join("/")
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(win.width, win.height)
            // Synchronous: there is nothing to keep smooth here, and a frame
            // grabbed before the picture loaded would be the bare gradient.
            asynchronous: false
            cache: false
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

    ShaderEffect {
        id: glass
        anchors.fill: parent
        fragmentShader: Qt.resolvedUrl("rain.frag.qsb")
        property variant uTexA: tex
        property variant uTexB: tex
        property point uRes: Qt.point(win.width, win.height)
        property real uTime: win.seed
        property real uRain: Defaults.rain
        property real uFog: Defaults.fog
        property real uSize: Defaults.dropSize
        property real uWind: Defaults.wind
        property real uOutside: Defaults.outside
        property real uGloom: Defaults.gloom
        property real uFlash: 0
        property real uMix: 0
        // Parked at centre: one frame has nowhere to drift to, and the GRUB
        // menu is not going to move.
        property point uShift: Qt.point(0, 0)
        property real uDepth: Defaults.driftDepth
    }

    // Let the texture and a few frames settle before grabbing: the
    // ShaderEffectSource is `live: false`, so it has to be asked once, and the
    // first frame or two of a software renderer can come out empty.
    //
    // The exit code is the only channel out of here: console.warn from `qml`
    // prints nothing in this setup whatever QT_LOGGING_RULES says, so
    // grub-still.sh reads these numbers, not a message.
    //   0  the frame was written
    //   1  grabToImage gave nothing back
    //   2  saveToFile refused the name
    property int frames: 0
    Timer {
        interval: 150
        repeat: true
        running: true
        onTriggered: {
            win.frames++;
            if (win.frames === 1) { tex.scheduleUpdate(); return; }
            if (win.frames < 4) return;
            running = false;
            glass.grabToImage(function (result) {
                if (!result) { Qt.exit(1); return; }
                Qt.exit(result.saveToFile(win.outFile) ? 0 : 2);
            }, Qt.size(win.width, win.height));
        }
    }
}
