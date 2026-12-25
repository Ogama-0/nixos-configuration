import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "../common"

// The standby screen: what the desktop becomes thirty seconds into being
// left alone WITH MUSIC PLAYING.
//
// It is not a lock and must never be mistaken for one. The lock is
// ext-session-lock and owns the session; this is an ordinary overlay layer
// surface, so if it ever wedged you could still click your way out of it -
// which is exactly the failure the lockscreen cannot afford and this one
// does not have to risk (see Lock.qml's note about sway's abandoned-lock
// red screen).
//
// WHERE IT COMES FROM
//
// swayidle, at 30s, behind the same inhibit-flag guard as every other
// timeout plus one more: only when a player is actually playing. See
// modules/features/desktop/sway-idle.nix.
//
// WHAT TAKES IT DOWN
//
// Pointer movement, or any key that is not an arrow, space or escape.
//
// Two sources, because the surface holds no keyboard focus: swayidle's
// `resumeCommand` catches the FIRST input after idle (including the
// transport keys, which is why `hide` is ignored for half a second after
// one - see armGuard), and `modes.standby` in the sway config binds the
// typing keys for everything after that.
Scope {
    id: root

    // Wired from shell.qml - the session's one of each. Nothing here owns a
    // model of its own except the window list and the cava feed.
    property var activePlayer: null
    property string playerctlName: ""
    property bool remote: false
    property var remoteLevels: []
    property real tempC: 0
    property string place: ""
    property string condition: ""
    property int weatherCode: -1
    property bool weatherOk: false
    property var calendar: null
    property var notifications: null
    // The session's run of tracks, for the queue strip across the top of the
    // stage. Owned by shell.qml because it has to have been listening since
    // long before this screen appeared - see qml/common/TrackHistory.qml, and
    // read its header before expecting a real MPRIS queue out of it.
    property var trackHistory: null
    property string primaryOutput: ""
    // The lock surface sits above everything; a screen animating underneath
    // one is work nobody can see.
    property bool lockActive: false

    // What the IPC asked for, and what is actually up.
    property bool wanted: false
    readonly property bool shown:
        root.wanted && root.activePlayer !== null && !root.lockActive

    readonly property bool playing:
        root.activePlayer !== null && root.activePlayer.isPlaying

    // Escape collapses the column and gives the whole screen to the record.
    property bool focusMode: false
    // Eased separately from the layout so the sleeve and the wave can travel
    // on the same curve the cards leave on.
    property real focusT: 0

    IpcHandler {
        target: "standby"

        // `reveal` and NOT `show`.
        //
        // `show` is one of quickshell's OWN ipc subcommands, and the CLI
        // takes it before the function name is ever looked up:
        //
        //     quickshell ipc -c widgets call standby show
        //
        // prints the target's function list and calls nothing. It exits 0
        // while doing it, so swayidle would have fired this timeout every
        // minute for the rest of time, written a help listing to its stderr,
        // and never put the screen up once. `hide`, `toggle` and `isShown`
        // are all fine; it is this one name.
        //
        // A no-op with nothing playing, rather than a request left standing.
        // swayidle only calls this while a player is playing, so the guard
        // is for the hand-run case - and without it `wanted` would sit true
        // until something started, and the screen would ambush you on the
        // next press of play.
        function reveal(): void {
            if (root.activePlayer !== null) root.wanted = true;
        }
        // The SOFT hide: swayidle's resume. Ignored for half a second after
        // a transport press, because the resume arrives right behind the key
        // that caused it - see armGuard().
        function hide(): void {
            if (root.transportGuard) return;
            root.takeDown();
        }

        // The HARD one, and the distinction matters. The dismiss keys in
        // `modes.standby` leave the mode unconditionally, so a guarded hide
        // from one of them would strand the surface: no mode, therefore no
        // arrows, and `shown` never changed so nothing re-enters the mode
        // either. Press space then a letter inside half a second and the
        // screen used to be left up with no key able to take it down.
        function dismiss(): void { root.takeDown(); }
        function toggle(): void {
            if (root.wanted) root.wanted = false;
            else if (root.activePlayer !== null) root.wanted = true;
        }
        function isShown(): bool { return root.shown }

        // The transport, called from `modes.standby`. Each one holds the
        // door open behind itself.
        function next(): void { root.armGuard(); root.skipNext(); }
        function previous(): void { root.armGuard(); root.skipPrevious(); }
        function playPause(): void { root.armGuard(); root.togglePlaying(); }
        function focusToggle(): void {
            root.armGuard();
            root.focusMode = !root.focusMode;
        }
    }

    // Named takeDown and not dismiss: the IpcHandler below exposes a
    // `dismiss` of its own, and `root.dismiss()` inside it is a question
    // nobody should have to answer.
    //
    // It does NOT clear focus mode, and that is the fix for the one thing
    // the fade-out used to do wrong. Clearing it here starts a 620ms layout
    // animation underneath a 320ms dissolve: the sleeve, the wave and the
    // words travel back across the screen into the positions they hold with
    // the column up, in full view, while the screen is leaving. It reads as
    // the picture collapsing rather than as the screen going. clearFocus()
    // below does it as a snap instead, once nobody can see the surface.
    function takeDown() {
        root.wanted = false;
    }

    // The state reset, as a reset: no easing, whatever the Behavior would
    // otherwise do. Called when the surface is genuinely gone (the linger
    // has expired) and again on the way back up, which covers the one race
    // between them - a reveal inside the third of a second the old surface
    // is still fading would otherwise come back collapsed.
    property bool snapFocus: false
    function clearFocus() {
        root.snapFocus = true;
        root.focusMode = false;
        root.focusT = 0;
        root.snapFocus = false;
    }

    // Entering and leaving `modes.standby`, which is where the arrows, space
    // and escape come from now. Left by ANY route the surface goes down -
    // the pointer, a key, the player stopping, the lock - because a mode
    // left behind is a keyboard that behaves oddly until you notice.
    Process { id: swayMode }

    // One swaymsg, two commands: the mode that carries the transport keys,
    // and the pointer.
    //
    // Qt.BlankCursor on the surface's own MouseArea is not enough, and the
    // reason is circular: a cursor shape only takes effect once Qt has
    // processed a hover event, a hover event needs the pointer to MOVE, and
    // any movement dismisses the screen. So a pointer already sitting on
    // screen when it appears keeps whatever arrow the window underneath gave
    // it, for as long as the screen is up.
    //
    // sway hides it instead, after a fifth of a second of stillness - which
    // on a screen nobody is touching is immediately - and the setting goes
    // back to the default the moment the screen does. 0 is sway's "never
    // hide", which is what the config asks for the rest of the time.
    function setMode(name) {
        const hideAfter = name === "standby" ? "200" : "0";
        swayMode.running = false;
        swayMode.command = ["@swaymsgBin@",
                            "mode " + name + "; seat - hide_cursor " + hideAfter];
        swayMode.running = true;
    }

    // Arriving slowly and leaving promptly, which is not symmetry for its
    // own sake: the screen appearing is something that happens TO a room
    // you have left, and it should drift in. The screen leaving is an
    // answer to your hand on the mouse, and anything that lingers there
    // reads as lag.
    readonly property int fadeInMs: 900
    readonly property int fadeOutMs: 320

    // `visible` on the window cannot simply be `shown`: unmapping the
    // layer surface cuts the content mid-animation, so the fade-out was
    // never seen at all - the screen just vanished. The window outlives
    // `shown` by the length of the fade instead, which is the same dance
    // Lock.qml does with `unlocking`.
    property bool lingering: false
    readonly property bool surfaceUp: root.shown || root.lingering

    // ── the warm frame ───────────────────────────────────────────────────
    //
    // The window goes up a third of a second before the picture does, and
    // that pause is the whole difference between a dissolve and a stutter.
    //
    // Putting a 2880x1800 layer surface on screen is not free, and it is not
    // one cost but two. Measured with QSG_RENDER_TIMING over the render
    // fixture at panel resolution, against 14ms for an ordinary frame:
    //
    //   at the map     ~55ms, nearly all of it `sync` - the scene graph for
    //                  the whole screen, the glyph atlases for the column,
    //                  the album texture
    //   ~120ms later   ~50ms, nearly all of it `render` - the pipeline for
    //                  every material on the surface, built the first time
    //                  that material is actually drawn
    //
    // Both of those used to land inside the first fifth of the fade-in,
    // which is the worst place on the timeline for them: the dissolve begins
    // by dropping half a dozen frames, and a 900ms animation that starts
    // badly reads as lag for its whole length however smooth the rest of it
    // is.
    //
    // So the surface is raised at once and the picture is held at nothing
    // for 320ms, comfortably past the second spike. Both land against a
    // window nobody can see through, and the fade then runs at a flat 2-3ms
    // of render per frame from its first frame to its last.
    property bool warming: false
    Timer {
        id: warmTimer
        interval: 320
        onTriggered: root.warming = false
    }

    // NOT zero - and not nearly zero either.
    //
    // Qt treats a subtree whose effective opacity is under 0.001 as blocked
    // and skips it outright, which would skip exactly the work this exists
    // to do early. EFFECTIVE is the trap: the opacities multiply, so a warm
    // frame at a thousandth puts the aurora's fields (0.2 of their parent)
    // under the line and leaves their pipelines to be built in the fade
    // after all. Measured, the second spike both moves later and grows: 50ms
    // at 5%, 100ms at 1.2%.
    //
    // 5% of a picture whose ground is 7% grey, for a third of a second, on a
    // desktop nobody is sitting at.
    readonly property real warmOpacity: 0.05

    Timer {
        id: lingerTimer
        interval: root.fadeOutMs + 60
        // `lingering` first: clearFocus snaps rather than eases only while
        // the surface is down, and surfaceUp is what tells it that.
        onTriggered: {
            root.lingering = false;
            root.clearFocus();
        }
    }

    // A fresh process starts with `shown` false, so onShownChanged never
    // fires and nothing would undo a mode the PREVIOUS process left
    // behind. darkman restarts the shell on every sunrise and sunset and
    // guards only on the lock, so a transition while this screen is up
    // used to strand sway in `mode standby` with the cursor hidden - and
    // the arrows are not dismiss keys, so there was no way out of it.
    Component.onCompleted: root.setMode("default")

    onShownChanged: {
        root.setMode(root.shown ? "standby" : "default");
        if (root.shown) {
            lingerTimer.stop();
            root.lingering = false;
            root.warming = true;
            warmTimer.restart();
            // The linger may still have been running, in which case focus
            // mode has not been cleared yet. Snapped here, before the fade
            // starts, so the screen comes back the way it always comes back:
            // with the column up.
            root.clearFocus();
        } else {
            // Dismissed inside the warm frame - rare, but it must not leave
            // `warming` set, or the next reveal starts with the picture up
            // and no fade at all.
            root.warming = false;
            warmTimer.stop();
            root.lingering = true;
            lingerTimer.restart();
        }
    }

    // swayidle's resume fires on the FIRST input after idle, whatever it
    // was, and that is what takes this screen down for every key the mode
    // does not claim. It also fires for the keys the mode DOES claim, which
    // would dismiss the screen on the first press of Right.
    //
    // So a transport press holds the door for half a second: long enough to
    // outlast the resume it triggered, short enough that it cannot swallow a
    // real dismissal you meant.
    property bool transportGuard: false
    Timer {
        id: guardTimer
        interval: 500
        onTriggered: root.transportGuard = false
    }
    function armGuard() {
        root.transportGuard = true;
        guardTimer.restart();
    }

    // Playback stopping is not the same as the player going away. Pausing
    // from this screen keeps it up - you pressed space, you did not come
    // back - but a player that leaves the bus entirely means the album is
    // over, and then the ordinary lock timer should have the session back.
    // Ten seconds of grace, because the gap between two tracks is not the
    // end of anything.
    Timer {
        id: noPlayerGrace
        interval: 10000
        repeat: false
        onTriggered: if (root.activePlayer === null) root.takeDown()
    }

    // The lock masks `shown` but leaves `wanted` alone, so without this a
    // standby that was up when the session locked comes back the instant
    // it unlocks - in front of a session someone has just authenticated
    // into. ControlPanel does the same thing with its own lockActive.
    onLockActiveChanged: if (root.lockActive) root.takeDown()

    onActivePlayerChanged: {
        if (root.activePlayer === null) noPlayerGrace.restart();
        else noPlayerGrace.stop();
    }

    // ── the spectrum ─────────────────────────────────────────────────────
    //
    // Its own cava, gated on the screen being up, exactly as the music card
    // and the bar capsule each run their own. Not shared: every consumer of
    // cava in this repo starts it when its surface appears and stops it when
    // it goes, and a shared feed would have to stay running for whichever
    // one happened to be visible.
    property var cavaValues: []
    readonly property var levels: root.remote ? root.remoteLevels : root.cavaValues

    Process {
        id: cavaProc
        running: root.shown && root.playing && !root.remote
        command: ["cava", "-p", Quickshell.shellDir + "/cava.conf"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                const parts = data.split(";").filter(s => s.length > 0).map(Number);
                if (parts.length > 0) root.cavaValues = parts;
            }
        }
    }

    // quickshell's MprisPlayer.position only resyncs on a status change or a
    // Seeked signal, neither of which most players emit on Next() - so it
    // goes stale across a skip. Poll the real one, as the lock surface and
    // the music card both do.
    property real livePosition: 0
    Process {
        id: positionProc
        running: false
        command: ["playerctl", "-p", root.playerctlName, "position"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = parseFloat(this.text);
                if (!isNaN(v)) root.livePosition = v;
            }
        }
    }
    Timer {
        interval: 1000
        running: root.shown && root.activePlayer !== null
        repeat: true
        triggeredOnStart: true
        onTriggered: positionProc.running = true
    }

    // ── colour ───────────────────────────────────────────────────────────
    //
    // Both handed down from shell.qml, which owns the session's one art
    // reader. This surface used to run an ArtPalette of its own, and because
    // its `artUrl` was derived straight off the player rather than gated on
    // being shown, it downloaded and quantised every cover of every track
    // whether or not the screen had ever appeared.
    property var art: null
    property string artUrl: ""

    readonly property var stops: root.art ? root.art.stops : []
    readonly property color sweptAccent: root.art ? root.art.sweptAccent : "@uiAccent@"
    readonly property var shuffled: root.art ? root.art.shuffled : []

    // How much colour is on the cover, and how dark it is. Straight through
    // to the aurora, which is the only thing that reads them - see
    // AuroraBackground, where they decide the ground rather than the stops.
    readonly property real chromaMass: root.art ? root.art.chromaMass : 0
    readonly property real tone: root.art ? root.art.tone : 0.5

    // Which way up the desktop is, from @themeIsLight@ - the one token that
    // is not a colour (lib/qml-theme.nix says why). This surface needs it
    // where no other does, because it does not take a ground from the
    // palette at all: it paints one out of the record, and so it is the one
    // place a polarity-correct colour cannot be handed down from Nix.
    readonly property bool lightVariant: @themeIsLight@

    ColorUtils { id: colours }

    // The ramp twice over, because this surface does two different things
    // with the album's colours and they want opposite treatments on a pale
    // ground (both are no-ops in dark - see ColorUtils):
    //
    //   inkStops    TEXT. The column's headings, the temperature, the event
    //               times, the artist line. Deepened, because it has a
    //               contrast floor to clear.
    //   markStops   DECORATION. The wave's strands, the sleeve's glow, the
    //               braid. Kept at the cover's own lightness and saturated
    //               hard, because it has only to be seen - and because
    //               dragging a vivid orange down far enough to be legible as
    //               11px type is how you get a brown wave off an orange
    //               record.
    //
    // Mapped here, once, rather than at each of the dozen bindings below:
    // the one call site that got forgotten would be invisible until someone
    // switched theme at sunrise.
    readonly property var inkStops:
        root.stops.map(c => colours.ink(c, root.lightVariant))
    readonly property color inkAccent: colours.ink(root.sweptAccent, root.lightVariant)

    readonly property color markAccent: colours.mark(root.sweptAccent, root.lightVariant)
    readonly property var markShuffled:
        root.shuffled.map(c => colours.mark(c, root.lightVariant))

    function inkStopAt(i) {
        return root.inkStops.length > i ? root.inkStops[i] : "@uiAccent@";
    }

    // ── the arrival ──────────────────────────────────────────────────────
    //
    // Which notification just landed, handed to NotifList so that exactly
    // one plate plays the 900ms fade-and-settle - the column's answer to a
    // toast, and the only thing on this screen allowed to move in response
    // to an event (toasts themselves are suppressed while it is up; see
    // ControlPanel.onPosted).
    //
    // It has to be an identity and not "the list changed": with a JS array
    // as a Repeater's model every delegate is destroyed and rebuilt whenever
    // anything arrives, so an animation that ran on creation would replay
    // for the whole column every time.
    //
    // This was referenced by the binding below and never declared, which in
    // QML is not an error - the binding quietly assigned `undefined`, no uid
    // ever matched, and the arrival animation had simply never played. The
    // only outward sign was one line on every start of the shell:
    //
    //     Unable to assign [undefined] to QString
    property string arrivedUid: ""

    Connections {
        target: root.notifications
        function onPosted(record) {
            root.arrivedUid = record && record.uid ? record.uid : "";
        }
    }

    // ── transport ────────────────────────────────────────────────────────
    //
    // Fired optimistically: at the end of a playlist Deezer simply no-ops
    // next(), and the glyph still plays because the key WAS heard - nothing
    // else moves, because nothing else changed.
    signal skipped(int dir)

    // Named skip*, not next/previous: the IpcHandler below has functions of
    // those names and reading `root.next()` inside one of them is a question
    // nobody should have to answer.
    function skipNext() {
        if (root.activePlayer && root.activePlayer.canGoNext) root.activePlayer.next();
        root.skipped(1);
    }
    function skipPrevious() {
        if (root.activePlayer && root.activePlayer.canGoPrevious) root.activePlayer.previous();
        root.skipped(-1);
    }
    function togglePlaying() {
        if (root.activePlayer && root.activePlayer.canTogglePlaying)
            root.activePlayer.togglePlaying();
        root.pulsed(root.playing ? "pause" : "play");
    }
    signal pulsed(string glyph)

    onSkipped: dir => root.pulsed(dir > 0 ? "next" : "prev")

    // ── the surfaces ─────────────────────────────────────────────────────
    //
    // Every output is covered. A lit desktop beside the standby screen
    // defeats the point of having one - but only the primary gets the column
    // and the stage; the others get the aurora and the clock, because a
    // second copy of the whole thing is clutter, not a feature (the same
    // call the bar's primaryOutput option documents).
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: surface
            required property var modelData

            screen: surface.modelData
            visible: root.surfaceUp
            color: "transparent"

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore

            WlrLayershell.namespace: "standby"
            WlrLayershell.layer: WlrLayer.Overlay

            // NO KEYBOARD FOCUS. Not "none while hidden" - none at all.
            //
            // This was Exclusive, so that the arrows and space would reach
            // the screen. An exclusive layer surface receives EVERY key,
            // which means sway stops dispatching its own bindings for as
            // long as it is up: the volume keys, the brightness keys and
            // every Mod binding on the machine stop working. With this
            // surface appearing every thirty seconds, that reads as the
            // laptop breaking rather than as an idle screen.
            //
            // The transport comes through `modes.standby` in the sway config
            // instead - the same mechanism the control panel uses, for the
            // same reason - and that mode copies every normal binding, so
            // nothing stops working while this is up.
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            readonly property bool isPrimary:
                root.primaryOutput === "" || surface.modelData.name === root.primaryOutput

            // OUTSIDE the drifting layer, and that is the whole reason it is
            // declared separately rather than as stage's first child.
            // The burn-in drift translates everything it contains by a few
            // pixels, and a background that moves with it slides off its own
            // edge - leaving a strip of live desktop down the side of the
            // screen for as long as the drift is away from zero.
            AuroraBackground {
                anchors.fill: parent
                stops: root.stops
                // What the ground is made of, as opposed to what is drawn on
                // it: a black sleeve with a red insect on it gets a black
                // screen with red in it, not a red one.
                chromaMass: root.chromaMass
                tone: root.tone
                // surfaceUp, not shown: these keep moving THROUGH the
                // fade-out. Stopping them the moment `shown` flips freezes
                // the picture and then dissolves a still, which is a
                // different and worse gesture than fading something alive.
                animating: root.surfaceUp
                opacity: stage.opacity
            }

            // The pointer half of the dismissal contract, and it lives OUT
            // HERE for the same reason the background does: `stage` drifts
            // a few pixels for the OLED, and a MouseArea inside it sees a
            // perfectly still mouse travel twenty-odd pixels in its own
            // coordinates as the layer slides under it. It dismissed itself
            // about a second after appearing, every time - which looked
            // exactly like swayidle never firing at all.
            //
            // A few pixels of slop still, so a lorry going past the desk
            // does not end the album; a press of any button counts
            // immediately. Declared after `stage` so it is on top of it.
            MouseArea {
                id: pointer
                anchors.fill: parent
                // `shown`, not `surfaceUp`: the surface lingers for the
                // fade, and a grab that lingers with it eats the click
                // you make on a window in the third of a second after
                // dismissing.
                enabled: root.shown
                // Declared before `stage` for readability, so it is lifted
                // above it explicitly rather than by declaration order.
                z: 10
                hoverEnabled: true
                acceptedButtons: Qt.AllButtons
                // No pointer on an idle screen. It is the one thing on it
                // that was not put there deliberately, and the first
                // movement takes the surface down anyway, so it is never
                // needed to aim at anything.
                cursorShape: Qt.BlankCursor

                // Qualified through `pointer`, every one of them: an
                // unqualified write inside a handler goes to the GLOBAL
                // object and Qt refuses it outright.
                property real originX: -1
                property real originY: -1

                onPositionChanged: mouse => {
                    if (pointer.originX < 0) {
                        pointer.originX = mouse.x;
                        pointer.originY = mouse.y;
                        return;
                    }
                    if (Math.abs(mouse.x - pointer.originX)
                        + Math.abs(mouse.y - pointer.originY) > 16)
                        root.takeDown();
                }
                onPressed: root.takeDown()

                Connections {
                    target: root
                    function onShownChanged() {
                        pointer.originX = -1;
                        pointer.originY = -1;
                    }
                }
            }

            // NOT `content`: StandbyCard declares `default property alias
            // content`, and QML resolves an object's own properties before the
            // component scope - so every `content.ui` inside a StandbyCard
            // binding silently read that alias (a list) and evaluated to NaN.
            Item {
                id: stage
                anchors.fill: parent
                // Bound to `shown`, not set once on completion. This item is
                // built with the PanelWindow at shell startup, so the old
                // Component.onCompleted ran while the surface was hidden and
                // every actual reveal after that was a hard cut.
                //
                // The middle case is the warm frame: up, drawn, and not yet
                // visible - see root.warmOpacity.
                opacity: root.shown ? (root.warming ? root.warmOpacity : 1) : 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: root.shown ? root.fadeInMs : root.fadeOutMs
                        easing.type: root.shown ? Easing.InOutQuad : Easing.OutQuad
                    }
                }

                // The one thing that moves without being asked to: over
                // three minutes the whole layer creeps a few pixels and
                // comes back. The screens never blank while music plays - the
                // 10-minute timeout is skipped for exactly that reason - so
                // this surface can be up for three hours on an OLED panel,
                // and a static edge is the one thing that panel cannot take.
                property real driftX: 0
                property real driftY: 0
                transform: Translate { x: stage.driftX; y: stage.driftY }

                SequentialAnimation on driftX {
                    running: root.shown
                    loops: Animation.Infinite
                    NumberAnimation { to: 7; duration: 94000; easing.type: Easing.InOutSine }
                    NumberAnimation { to: -7; duration: 94000; easing.type: Easing.InOutSine }
                }
                SequentialAnimation on driftY {
                    running: root.shown
                    loops: Animation.Infinite
                    NumberAnimation { to: -5; duration: 121000; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 5; duration: 121000; easing.type: Easing.InOutSine }
                }

                // ── the stage ────────────────────────────────────────────
                //
                // Laid out in logical pixels against a 1600x1000 reference,
                // scaled by the surface's own height, so the 2880x1800 panel
                // and a 1080p monitor get the same picture rather than the
                // same pixel sizes.
                readonly property real ui: Math.max(0.75, surface.height / 1000)
                readonly property real pad: 44 * stage.ui
                readonly property real colWidth: 470 * stage.ui
                readonly property real gap: 28 * stage.ui

                // Under about 1100 logical px a 470 column leaves no stage
                // worth looking at, so a narrow or rotated output starts in
                // focus mode. Escape still works there: a default, not a
                // lockout.
                readonly property bool tooNarrow:
                    surface.width / stage.ui < 1100 || !surface.isPrimary
                readonly property bool columnUp: !stage.tooNarrow && root.focusT < 0.999

                readonly property real stageCentre: {
                    const withCol = (stage.pad + stage.colWidth + stage.gap
                                     + (surface.width - stage.pad)) / 2;
                    return withCol + (surface.width / 2 - withCol) * root.focusT;
                }
                // How far the wave reaches either side of the sleeve.
                //
                // Deliberately FURTHER than the stage, by enough that both
                // ends are hidden: the left one behind the column's opaque
                // cards, the right one off the edge of the screen. The
                // envelope still dies away to nothing, but the last few
                // treads - where the two mirrored sides converge into a
                // short thick bar - are no longer sitting in open space
                // looking like the wave was cut off with scissors.
                //
                // It stays a half-width about the sleeve, so extending it
                // moves both ends outward equally and the picture is as
                // centred on the record as it ever was.
                readonly property real overshoot: 170 * stage.ui

                readonly property real stageSpan: {
                    const colHalf = (surface.width - stage.pad
                                     - (stage.pad + stage.colWidth + stage.gap)) / 2
                                    + stage.overshoot;
                    const full = surface.width / 2 + stage.overshoot;
                    return colHalf + (full - colHalf) * root.focusT;
                }

                HorizonWave {
                    id: wave
                    visible: surface.isPrimary
                    anchors.fill: parent
                    stops: root.stops
                    levels: root.levels
                    centreX: stage.stageCentre
                    axisY: surface.height * 0.40
                    span: stage.stageSpan
                    active: root.surfaceUp && surface.isPrimary

                    // Paused, the wave lies down over about a second rather
                    // than freezing mid-step, which reads as a crash.
                    amplitude: root.playing ? 1 : 0.055
                    Behavior on amplitude { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }

                    // A skip throws a swell through the wave that settles
                    // over the same half-second the sleeve travels in.
                    NumberAnimation {
                        id: swellAnim
                        target: wave
                        property: "swell"
                        from: 1
                        to: 0
                        duration: 520
                        easing.type: Easing.OutCubic
                    }

                    Connections {
                        target: root
                        function onSkipped(dir) { swellAnim.restart(); }
                    }
                }

                // The queue strip, across the top of the stage: what came
                // before, what is playing, and what is next when that is
                // actually knowable (usually it is not - QueueStrip.qml and
                // TrackHistory.qml both say why).
                //
                // Up here rather than under the words, for two reasons. The
                // top of the stage is the one part of this screen that was
                // empty, and the strip repeats the current title - which
                // immediately above the 54px copy of it in NowPlaying would
                // read as a duplicate rather than as a position in a list.
                //
                // Declared before the sleeve and after the wave: the wave's
                // treads reach about 0.14 of the height at rest and cross up
                // here only on a skip swell, which is exactly the moment the
                // strip is changing anyway.
                QueueStrip {
                    id: queue
                    visible: surface.isPrimary
                    x: stage.stageCentre - width / 2
                    y: stage.pad
                    width: Math.min(820 * stage.ui, stage.stageSpan * 2)
                    accent: root.inkAccent
                    history: root.trackHistory
                    uiScale: stage.ui

                    // Travels with the sleeve and the words: same direction,
                    // same curve, so a skip stays one movement.
                    property real slide: 0
                    transform: Translate { x: queue.slide }
                    NumberAnimation {
                        id: queueSlide
                        target: queue
                        property: "slide"
                        to: 0
                        duration: 420
                        easing.type: Easing.OutCubic
                    }

                    Connections {
                        target: root
                        function onSkipped(dir) {
                            queue.slide = dir * 54 * stage.ui;
                            queueSlide.restart();
                        }
                    }
                }

                Sleeve {
                    id: sleeve
                    visible: surface.isPrimary
                    width: 376 * stage.ui
                    height: width
                    x: stage.stageCentre - width / 2
                    y: surface.height * 0.40 - height / 2
                    artUrl: root.artUrl
                    // The grooves and the transport glyph are cut into a
                    // near-black record in BOTH variants, so they take the
                    // dark-ground ink whichever variant this is - `false`
                    // here is the ground, not the theme. A dominant that is
                    // itself dark (ArtPalette keeps a stop's own tone now)
                    // would otherwise cut black grooves into a black disc.
                    accent: colours.ink(root.sweptAccent, false)
                    // The glow is thrown onto the SCREEN's ground and
                    // follows the variant instead - as a mark, not as ink:
                    // it is a glow, nobody reads it.
                    glowColor: root.markAccent
                    playing: root.playing
                    active: root.surfaceUp && surface.isPrimary

                    Connections {
                        target: root
                        function onSkipped(dir) { sleeve.skipFrom(dir); }
                        function onPulsed(glyph) { sleeve.pulse(glyph); }
                    }
                }

                NowPlaying {
                    id: nowPlaying
                    visible: surface.isPrimary
                    x: stage.stageCentre - width / 2
                    y: surface.height - height - 44 * stage.ui
                    width: Math.min(820 * stage.ui, stage.stageSpan * 2)
                    accent: root.inkAccent
                    player: root.activePlayer
                    remote: root.remote
                    position: root.livePosition
                    strands: root.markShuffled
                    playing: root.playing && root.shown && surface.isPrimary
                    uiScale: stage.ui

                    // The words travel with the sleeve: same direction, same
                    // curve, so a skip is one movement rather than three
                    // things changing at once.
                    property real slide: 0
                    transform: Translate { x: nowPlaying.slide }
                    NumberAnimation {
                        id: metaSlide
                        target: nowPlaying
                        property: "slide"
                        to: 0
                        duration: 420
                        easing.type: Easing.OutCubic
                    }

                    Connections {
                        target: root
                        function onSkipped(dir) {
                            nowPlaying.slide = dir * 54 * stage.ui;
                            metaSlide.restart();
                        }
                    }
                }

                // ── the column ───────────────────────────────────────────
                //
                // Fades and drifts left as it collapses, on the same curve
                // the sleeve travels on. Opacity, not visibility: it has to
                // leave as a movement.
                ColumnLayout {
                    id: column
                    visible: stage.columnUp && opacity > 0.01
                    opacity: stage.tooNarrow ? 0 : 1 - root.focusT
                    x: stage.pad - 54 * stage.ui * root.focusT
                    y: stage.pad
                    width: stage.colWidth
                    height: surface.height - stage.pad * 2
                    spacing: 16 * stage.ui

                    // Clock and events are fixed; notifications and windows
                    // are the two elastic boxes, in that order of priority.
                    StandbyCard {
                        Layout.fillWidth: true
                        accent: root.inkStopAt(0)

                        StandbyClock {
                            Layout.fillWidth: true
                            accent: root.inkStopAt(0)
                            active: root.shown && surface.isPrimary
                            tempC: root.tempC
                            place: root.place
                            condition: root.condition
                            code: root.weatherCode
                            weatherOk: root.weatherOk
                        }
                    }

                    StandbyCard {
                        Layout.fillWidth: true
                        heading: "Next up"
                        countLabel: events.total > 2 ? "2 of " + events.total : ""
                        accent: root.inkStopAt(1)

                        EventList {
                            id: events
                            Layout.fillWidth: true
                            accent: root.inkStopAt(1)
                            calendar: root.calendar
                        }
                    }

                    // Empty cards are REMOVED, not emptied. "Nothing new" and
                    // "nothing open" are noise on a screen whose job is to be
                    // calm, and their space is better spent on the card that
                    // does have something to say.
                    StandbyCard {
                        id: notifCard
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: 0
                        // minPlate, not plateHeight: the latter is derived from the
                        // height this very binding helps decide.
                        Layout.minimumHeight: notifs.minPlate + padding * 2 + 40 * stage.ui
                        visible: notifs.total > 0
                        heading: "Notifications"
                        countLabel: notifs.total > notifs.shown ? notifs.total.toString() : ""
                        accent: root.inkStopAt(2)

                        NotifList {
                            id: notifs
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            accent: root.inkStopAt(2)
                            server: root.notifications
                            arrivedUid: root.arrivedUid
                            active: root.shown && surface.isPrimary
                            uiScale: 1.3 * stage.ui
                            // parent.height, NOT height. `height` is this
                            // item's own, and this item's implicitHeight is
                            // the sum of the plates it decided to show - so
                            // reading it back to decide how many fit is a
                            // loop that settles on "more than there is room
                            // for", and the overflow spills out of the card
                            // onto the one below.
                            available: parent.height
                        }
                    }

                    // Sized for its rows rather than fighting the
                    // notifications for the slack. Four apps is a glance;
                    // past that the count in the heading does the talking,
                    // and whatever is left over goes to the notifications,
                    // which is the card that genuinely wants more.
                    StandbyCard {
                        id: windowCard
                        Layout.fillWidth: true
                        Layout.preferredHeight: windows.wantHeight + padding * 2 + 40 * stage.ui
                        visible: windows.total > 0
                        heading: "Open"
                        countLabel: windows.total > windows.shown ? windows.total.toString() : ""
                        accent: root.inkStopAt(3)

                        WindowList {
                            id: windows
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            accent: root.inkStopAt(3)
                            // isPrimary too: the column is not drawn on a
                            // secondary output, and an ungated refresh here
                            // is a `swaymsg -t get_tree` per screen.
                            active: root.shown && surface.isPrimary
                            available: parent.height
                        }
                    }

                    // Where the slack goes when BOTH elastic cards are gone
                    // - nothing to notify about, nothing open. Without it no
                    // item takes the leftover height and the layout spreads
                    // the clock and the diary down the whole column, which
                    // reads as a bug rather than as an empty evening.
                    Item {
                        Layout.fillHeight: true
                        visible: !notifCard.visible && !windowCard.visible
                    }
                }
            }
        }
    }

    // The collapse, eased here rather than in each consumer so the column,
    // the sleeve and the wave's span are all reading one number.
    //
    // Only while someone can see it, though. Escape is a gesture and gets
    // its 620ms; the reset that happens when the screen goes is not, and
    // easing that one is what dragged the whole stage back across a screen
    // that was in the middle of dissolving. See clearFocus().
    Behavior on focusT {
        enabled: root.surfaceUp && !root.snapFocus
        NumberAnimation { duration: 620; easing.type: Easing.InOutQuad }
    }
    onFocusModeChanged: root.focusT = root.focusMode ? 1 : 0
}
