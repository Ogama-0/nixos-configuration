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
            // takeDown(), not `wanted = false`: focus mode has to be cleared
            // as well, or collapsing the column with Escape and then leaving
            // by a key this one handles brings the NEXT reveal up with no
            // column at all.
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
    function takeDown() {
        root.wanted = false;
        root.focusMode = false;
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

    Timer {
        id: lingerTimer
        interval: root.fadeOutMs + 60
        onTriggered: root.lingering = false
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
        } else {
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
                opacity: root.shown ? 1 : 0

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

                Sleeve {
                    id: sleeve
                    visible: surface.isPrimary
                    width: 376 * stage.ui
                    height: width
                    x: stage.stageCentre - width / 2
                    y: surface.height * 0.40 - height / 2
                    artUrl: root.artUrl
                    accent: root.sweptAccent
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
                    accent: root.sweptAccent
                    player: root.activePlayer
                    remote: root.remote
                    position: root.livePosition
                    strands: root.shuffled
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
                        accent: root.stops.length > 0 ? root.stops[0] : "@uiAccent@"

                        StandbyClock {
                            Layout.fillWidth: true
                            accent: root.stops.length > 0 ? root.stops[0] : "@uiAccent@"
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
                        accent: root.stops.length > 1 ? root.stops[1] : "@uiAccent@"

                        EventList {
                            id: events
                            Layout.fillWidth: true
                            accent: root.stops.length > 1 ? root.stops[1] : "@uiAccent@"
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
                        accent: root.stops.length > 2 ? root.stops[2] : "@uiAccent@"

                        NotifList {
                            id: notifs
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            accent: root.stops.length > 2 ? root.stops[2] : "@uiAccent@"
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
                        accent: root.stops.length > 3 ? root.stops[3] : "@uiAccent@"

                        WindowList {
                            id: windows
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            accent: root.stops.length > 3 ? root.stops[3] : "@uiAccent@"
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
    Behavior on focusT {
        NumberAnimation { duration: 620; easing.type: Easing.InOutQuad }
    }
    onFocusModeChanged: root.focusT = root.focusMode ? 1 : 0
}
