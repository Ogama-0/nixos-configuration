import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

Scope {
    id: root

    property var imagePaths: []
    property bool pickerOpen: false

    // The background goes on every screen; the PICKER does not. It takes
    // keyboard focus exclusively, and one per output would mean two of them
    // fighting over it. Pinned to the same screen as the rest of the shell,
    // handed down by shell.qml; null falls back to the compositor's choice,
    // which is what the render fixtures get.
    property var primaryScreen: null

    // Where the deck's cursor is, as an index into imagePaths.
    property int deckIndex: 0

    // What was on the desktop when the picker opened, marked on the deck so
    // you can find your way home after travelling.
    //
    // Escape needs no restore and that is deliberate: the picker draws its
    // own full-bleed copy of the candidate and never touches the desktop
    // until you commit, so cancelling is just closing a window. The
    // alternative - transitioning the real wallpaper on every keypress and
    // winding it back on Escape - makes browsing a mutation, and leaves the
    // wrong wallpaper up for good if the shell dies mid-pick.
    property string pathOnOpen: ""

    function currentDeckPath() {
        if (root.imagePaths.length === 0) return ""
        const i = Math.max(0, Math.min(root.imagePaths.length - 1, root.deckIndex))
        return root.imagePaths[i]
    }

    // Which album an image was synced from, read back off its path - dark/,
    // light/ or both/. Nothing stores this; the directory IS the record. See
    // docs/wallpaper-pool.md.
    function poolOf(path) {
        if (!path) return ""
        const cut = path.lastIndexOf("/")
        if (cut <= 0) return ""
        const dir = path.substring(0, cut)
        return dir.substring(dir.lastIndexOf("/") + 1)
    }

    function setDeck(i) {
        if (root.imagePaths.length === 0) return
        root.deckIndex = Math.max(0, Math.min(root.imagePaths.length - 1, i))
        pickerWindow.showCandidate(root.currentDeckPath())
    }

    // Wraps, because a deck you can fall off the end of is worse than one
    // that comes round - there is no scrollbar here to tell you where the
    // end was.
    function stepDeck(delta) {
        const n = root.imagePaths.length
        if (n === 0) return
        root.setDeck((root.deckIndex + delta + n) % n)
    }

    // Keep it, with no transition.
    //
    // The picker has been showing this image full bleed already, so the
    // desktop underneath only has to agree with what you have been looking
    // at. Running the 1200ms transition here instead would flash the OLD
    // wallpaper the instant the picker closes and then crossfade away from
    // it, which reads as the pick having failed.
    function commitPick() {
        const path = root.currentDeckPath()
        root.pickerOpen = false
        if (!path || path === root.currentPath()) return
        if (root.activeLayer === 0) {
            root.pathB = path
            root.activeLayer = 1
        } else {
            root.pathA = path
            root.activeLayer = 0
        }
        root.transitionType = 0
        root.transitionProgress = 1.0
        transitionAnim.stop()
    }

    // Review Focus 4: a mode whose pool is empty (nothing in dark/ and nothing
    // in both/) would otherwise leave no wallpaper at all and no clue why.
    property bool wallpaperPoolEmpty: root.imagePaths.length === 0

    property int activeLayer: 0
    property string pathA: ""
    property string pathB: ""

    // 0 = fade, 1 = wipe, 2 = iris (expanding circle)
    property int transitionType: 0
    property bool wipeVertical: false
    property real originX: 0.5
    property real originY: 0.5
    property real transitionProgress: 1.0

    function currentPath() {
        return root.activeLayer === 0 ? root.pathA : root.pathB
    }

    function beginTransition(next) {
        root.transitionType = Math.floor(Math.random() * 3)
        root.wipeVertical = Math.random() < 0.5
        root.originX = 0.15 + Math.random() * 0.7
        root.originY = 0.15 + Math.random() * 0.7

        if (root.activeLayer === 0) {
            root.pathB = next
            root.activeLayer = 1
        } else {
            root.pathA = next
            root.activeLayer = 0
        }
        root.transitionProgress = 0.0
        transitionAnim.restart()
    }

    function pickNext() {
        if (root.imagePaths.length === 0) return

        let candidates = root.imagePaths
        if (candidates.length > 1) {
            const current = root.currentPath()
            candidates = candidates.filter(p => p !== current)
        }
        root.beginTransition(candidates[Math.floor(Math.random() * candidates.length)])
    }

    // The pool is the union of @wallpaperRoots@ - absolute paths, handed down
    // by the Nix side. Two of them in practice: the variant directory and the
    // variant-agnostic one, both under the Immich sync's cache.
    //
    // 2>/dev/null is deliberate. A root the sync has not created yet is the
    // normal state of a fresh machine, and find would otherwise print to
    // stderr once per missing root while still returning the real images on
    // stdout - noise that reads like a failure when it is just an empty pool.
    readonly property string wallpaperRoots: "@wallpaperRoots@"

    Process {
        id: listProc
        // An empty roots string would leave `find` with no path argument, so
        // it would scan the CWD - the whole session directory. Skip the scan
        // instead. That is the greeter and render-fixture case, where the Nix
        // side passes no root at all.
        running: root.wallpaperRoots.length > 0
        command: [
            "bash", "-c",
            "find " + root.wallpaperRoots + " -maxdepth 1 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) -print 2>/dev/null | sort"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                root.imagePaths = this.text.split("\n").map(s => s.trim()).filter(s => s.length > 0)
                if (root.imagePaths.length === 0)
                    console.warn("wallpaper: pool empty for roots '" + root.wallpaperRoots
                        + "' - check immich-wallpaper-sync.service, or drop an image in the 'both' root")

                // A sync landing while the picker is open can shorten the
                // pool under the cursor. deckIndex is a plain int and would
                // simply point past the end - the deck would empty and the
                // counter would read "31 / 29".
                if (root.deckIndex >= root.imagePaths.length)
                    root.deckIndex = Math.max(0, root.imagePaths.length - 1)

                // The picker takes its full-bleed candidate once, when it
                // opens. Opening it before this scan has returned - which a
                // render fixture does, and a rescan onto a previously empty
                // pool reproduces - leaves it with nothing to show and no
                // later event to fix it.
                if (root.pickerOpen && root.imagePaths.length > 0
                        && pickerWindow.previewA === "" && pickerWindow.previewB === "")
                    pickerWindow.showCandidate(root.currentDeckPath())

                // Only seed on the FIRST scan that found anything. rescan()
                // re-runs this handler while a wallpaper is already up, and
                // re-seeding there would snap the image over with no
                // transition - the sync fires on a timer, so that would happen
                // at arbitrary moments rather than on the 10-minute beat.
                if (root.pathA === "" && root.imagePaths.length > 0) {
                    root.pathA = root.imagePaths[Math.floor(Math.random() * root.imagePaths.length)]
                    root.activeLayer = 0
                    root.transitionProgress = 1.0
                    return
                }

                // The image on screen was pruned - removed from the Immich
                // album, so the sync deleted the file underneath us. Image
                // keeps painting its last decoded frame rather than going
                // black, so this does not look broken until something else
                // forces a reload, which makes it the kind of bug you find
                // weeks later. Transition off it now instead.
                const current = root.currentPath()
                if (current !== "" && root.imagePaths.length > 0
                        && root.imagePaths.indexOf(current) === -1)
                    root.pickNext()
            }
        }
    }

    // Suspended while the picker is up. The re-roll is harmless at any other
    // moment, but landing mid-pick would swap the desktop out from under a
    // deck whose cursor is somewhere else entirely - and because the picker
    // draws its own full-bleed copy, the only visible symptom would be the
    // wrong wallpaper appearing after you had already chosen one.
    Timer {
        interval: 10 * 60 * 1000
        running: !root.pickerOpen
        repeat: true
        triggeredOnStart: false
        onTriggered: root.pickNext()
    }

    IpcHandler {
        target: "wallpaper"
        function next(): void {
            root.pickNext()
        }
        function togglePicker(): void {
            root.pickerOpen = !root.pickerOpen
        }

        // Re-read the pool from disk. Called by the Immich sync once it has
        // actually changed something (see immich-wallpaper.nix); without it a
        // newly synced album is invisible until the next shell restart,
        // because listProc runs once at startup and never again.
        //
        // Does NOT change the wallpaper on screen - only what the pool and the
        // picker contain. The one exception is a pool that was empty, where
        // the handler seeds pathA and the desktop goes from black to an image.
        function rescan(): void {
            // Keep the no-root guard that `running` carries declaratively -
            // assigning it here overwrites that binding, and a forced run with
            // no path argument is the CWD scan listProc exists to avoid.
            if (root.wallpaperRoots.length === 0) return
            listProc.running = false
            listProc.running = true
        }
    }

    NumberAnimation {
        id: transitionAnim
        target: root
        property: "transitionProgress"
        from: 0.0
        to: 1.0
        duration: 1200
        easing.type: Easing.InOutCubic
    }

    // One wallpaper surface per output, not one for the whole session.
    //
    // A bare PanelWindow has no `screen`, which means the compositor puts it
    // wherever it likes - with two monitors that is one screen painted and
    // one left on the black `color` below. Everything the image needs lives
    // on the Scope above (pathA/pathB, the transition, the picker's choice),
    // so replication costs one layer surface per screen and the two stay in
    // step by property binding: the same image, the same wipe, at the same
    // moment on both.
    //
    // Deliberately the only per-output surface in the shell. The bar, the
    // widgets and the panel are pinned to one screen - see shell.qml - but a
    // screen with no wallpaper is just a black rectangle, so this one is
    // worth the second copy.
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            WlrLayershell.namespace: "wallpaper-bg"
            WlrLayershell.layer: WlrLayer.Background
            exclusionMode: ExclusionMode.Ignore
            focusable: false
            mask: Region {}
            color: "#000000"

            Item {
                anchors.fill: parent
                clip: true

                Item {
                    id: layerA
                    anchors.fill: parent

                    readonly property bool incoming: root.activeLayer === 0
                    readonly property real p: root.transitionProgress

                    z: incoming ? 2 : 1
                    visible: incoming || p < 1.0
                    opacity: root.transitionType === 0 ? (incoming ? p : 1.0 - p) : 1.0

                    layer.enabled: root.transitionType !== 0 && incoming && p < 1.0
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: maskA
                        maskThresholdMin: 0.0
                        maskSpreadAtMin: 0.0
                    }

                    Item {
                        id: maskA
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true

                        Rectangle {
                            color: "white"

                            readonly property real p: layerA.p
                            readonly property real cx: root.originX * parent.width
                            readonly property real cy: root.originY * parent.height
                            readonly property real maxR: Math.sqrt(
                                Math.max(cx, parent.width - cx) * Math.max(cx, parent.width - cx) +
                                Math.max(cy, parent.height - cy) * Math.max(cy, parent.height - cy))

                            width: root.transitionType === 1
                                ? (root.wipeVertical ? parent.width : p * parent.width)
                                : p * maxR * 2
                            height: root.transitionType === 1
                                ? (root.wipeVertical ? p * parent.height : parent.height)
                                : p * maxR * 2
                            x: root.transitionType === 1 ? 0 : cx - width / 2
                            y: root.transitionType === 1
                                ? (root.wipeVertical ? parent.height - height : 0)
                                : cy - height / 2
                            radius: root.transitionType === 2 ? width / 2 : 0
                        }
                    }

                    Image {
                        anchors.fill: parent
                        source: root.pathA ? "file://" + root.pathA : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        sourceSize.width: parent.width
                        sourceSize.height: parent.height
                    }
                }

                Item {
                    id: layerB
                    anchors.fill: parent

                    readonly property bool incoming: root.activeLayer === 1
                    readonly property real p: root.transitionProgress

                    z: incoming ? 2 : 1
                    visible: incoming || p < 1.0
                    opacity: root.transitionType === 0 ? (incoming ? p : 1.0 - p) : 1.0

                    layer.enabled: root.transitionType !== 0 && incoming && p < 1.0
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: maskB
                        maskThresholdMin: 0.0
                        maskSpreadAtMin: 0.0
                    }

                    Item {
                        id: maskB
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true

                        Rectangle {
                            color: "white"

                            readonly property real p: layerB.p
                            readonly property real cx: root.originX * parent.width
                            readonly property real cy: root.originY * parent.height
                            readonly property real maxR: Math.sqrt(
                                Math.max(cx, parent.width - cx) * Math.max(cx, parent.width - cx) +
                                Math.max(cy, parent.height - cy) * Math.max(cy, parent.height - cy))

                            width: root.transitionType === 1
                                ? (root.wipeVertical ? parent.width : p * parent.width)
                                : p * maxR * 2
                            height: root.transitionType === 1
                                ? (root.wipeVertical ? p * parent.height : parent.height)
                                : p * maxR * 2
                            x: root.transitionType === 1 ? 0 : cx - width / 2
                            y: root.transitionType === 1
                                ? (root.wipeVertical ? parent.height - height : 0)
                                : cy - height / 2
                            radius: root.transitionType === 2 ? width / 2 : 0
                        }
                    }

                    Image {
                        anchors.fill: parent
                        source: root.pathB ? "file://" + root.pathB : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        sourceSize.width: parent.width
                        sourceSize.height: parent.height
                    }
                }
            }
        }
    }

    // ── The picker ──────────────────────────────────────────────────────
    //
    // A deck, not a grid. The pool fans out across the bottom of the screen,
    // nine or so images deep, each tucked behind its inner neighbour; the one
    // you are on comes forward at full size and the rest fall away in scale
    // and light. Above it, the candidate is drawn FULL BLEED - the picker is
    // the only thing on screen, so what you are judging is the photograph at
    // the size it will actually be, not a 200x130 stamp of it.
    //
    // Deliberately no line, rail or beam under the deck. Three versions had
    // one and every one of them was a liability: cut at each image it
    // shredded into stubs, cut at the selection it left a hook hanging under
    // the tile, and drawn unbroken-but-bent it was simply one thing too many.
    // The photographs already say where you are.
    //
    // The green beam belongs to the bar and stays there. The only colour this
    // surface shares with the rest of the shell is @uiAccent@ on exactly one
    // edge - see docs/theming.md.
    PanelWindow {
        id: pickerWindow
        screen: root.primaryScreen
        visible: root.pickerOpen

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        WlrLayershell.namespace: "wallpaper-picker"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        focusable: true
        color: "transparent"

        // Everything below is written in 1080p-equivalent pixels and
        // multiplied by this, the same convention the bar uses.
        readonly property real uiScale: {
            const h = screen ? screen.height : 1080;
            return Math.max(1, Math.min(3, h / 1080));
        }

        // Centre-to-centre, and deliberately SMALLER than a tile: the deck
        // overlaps. Derived from the width rather than fixed, so a wider
        // output shows the same NINE images rather than more, smaller ones.
        readonly property real pitch: Math.max(90, width / 9)
        readonly property real tileW: pitch * 1.31
        readonly property real tileH: tileW * 10 / 16
        // The baseline every tile's bottom edge sits on.
        //
        // Low on the screen on purpose. The deck is the navigator and the
        // candidate above it is the thing being judged, so the deck gets the
        // bottom sixth and the photograph keeps the rest. It still clears the
        // counter below it.
        readonly property real baseY: height * 0.84

        // The candidate, shown full bleed. TWO layers crossfading, for the
        // same reason the desktop background has two: an Image whose source
        // changes shows nothing until the new one has decoded, and at 4K
        // that gap is visible as a black flash.
        //
        // A plain fade, where the desktop's own transition picks randomly
        // between fade, wipe and iris. Those are right for a change that
        // happens once every ten minutes and wrong for one that happens on
        // every keypress - a wipe per arrow key is seasickness, not polish.
        property bool topLayer: false
        property string previewA: ""
        property string previewB: ""

        // Writes into the layer that is NOT currently showing, then flips to
        // it. Writing into the visible one instead replaces the image under
        // the viewer and leaves the OTHER layer - holding the previous
        // picture, or nothing at all - to fade in over it.
        function showCandidate(path) {
            if (path === "") return;
            if (pickerWindow.topLayer) pickerWindow.previewB = path;
            else pickerWindow.previewA = path;
            pickerWindow.topLayer = !pickerWindow.topLayer;
        }

        Image {
            anchors.fill: parent
            source: pickerWindow.previewA ? "file://" + pickerWindow.previewA : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            sourceSize.width: parent.width
            z: pickerWindow.topLayer ? 1 : 0
            opacity: pickerWindow.topLayer ? 1 : 0
            Behavior on opacity {
                NumberAnimation { duration: 190; easing.type: Easing.InOutQuad }
            }
        }

        Image {
            anchors.fill: parent
            source: pickerWindow.previewB ? "file://" + pickerWindow.previewB : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            sourceSize.width: parent.width
            z: pickerWindow.topLayer ? 0 : 1
            opacity: pickerWindow.topLayer ? 0 : 1
            Behavior on opacity {
                NumberAnimation { duration: 190; easing.type: Easing.InOutQuad }
            }
        }

        // Bottom-weighted, so the deck has something to sit against while the
        // top half of the candidate stays very nearly untouched. The whole
        // argument for this surface is that you are judging the real image;
        // dimming it evenly would undo that.
        //
        // The ramp is steep through the band the deck occupies and gentle
        // above it. It has to be: the deck fades its outer cards towards
        // transparent to say "further away", and a pale photograph at 50%
        // over a bright sky is not dimmer, it is gone.
        Rectangle {
            anchors.fill: parent
            z: 2
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#00000000" }
                GradientStop { position: 0.40; color: "#26000000" }
                GradientStop { position: 0.62; color: "#99000000" }
                GradientStop { position: 1.0; color: "#D9000000" }
            }
        }

        // Clicking away keeps what is on screen rather than reverting it. By
        // the time you click you have been looking at the result full size
        // for as long as you liked, and silently putting the old one back
        // would be the surprise. Escape is the explicit undo.
        MouseArea {
            anchors.fill: parent
            z: 3
            onClicked: root.commitPick()
        }

        // A plain Item, NOT a FocusScope. A FocusScope forwards focus to
        // whichever child has `focus: true` and handles no keys itself, so
        // with no focused child inside it the Keys handlers below never
        // fire - Escape simply did nothing. The old GridView worked here for
        // the same reason this does: it is an Item that takes focus.
        Item {
            id: deckScope
            anchors.fill: parent
            focus: true
            z: 4

            Keys.onLeftPressed: root.stepDeck(-1)
            Keys.onRightPressed: root.stepDeck(1)
            Keys.onUpPressed: root.stepDeck(-1)
            Keys.onDownPressed: root.stepDeck(1)
            // Tab travels, the same way the right arrow does. There is
            // nothing on this surface to move focus BETWEEN - one deck, one
            // cursor - so the key is free, and it is the one a hand already
            // on the keyboard reaches for.
            //
            // Handled here rather than through Keys.onTabPressed, and
            // accepted explicitly: Tab is the focus-navigation key, so an
            // unaccepted one walks the focus chain instead of reaching the
            // deck. Shift+Tab usually arrives as Key_Backtab rather than as
            // Tab carrying a modifier, but not on every input path, so both
            // spellings are matched.
            Keys.onPressed: event => {
                const back = event.key === Qt.Key_Backtab
                    || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier));
                if (back) { root.stepDeck(-1); event.accepted = true; }
                else if (event.key === Qt.Key_Tab) { root.stepDeck(1); event.accepted = true; }
                else if (event.key === Qt.Key_Home) { root.setDeck(0); event.accepted = true; }
                else if (event.key === Qt.Key_End) { root.setDeck(root.imagePaths.length - 1); event.accepted = true; }
            }
            Keys.onReturnPressed: root.commitPick()
            Keys.onEnterPressed: root.commitPick()
            Keys.onEscapePressed: root.pickerOpen = false

            // Where the deck actually is, as a fractional index. Eased rather
            // than snapped, so holding an arrow key reads as travel through a
            // pool instead of a slideshow.
            //
            // A Behavior and not a Timer: it animates only while it has
            // somewhere to go and then stops dead. Nothing on this surface
            // runs at rest - see the comment in CollisionEffects.qml for what
            // a permanently-dirty window costs.
            property real offset: root.deckIndex
            // A Behavior applies to binding-driven changes too, so the
            // declaration above is the whole mechanism - deckIndex moves,
            // offset eases after it. (An explicit `Binding on offset` here
            // as well would fight this one for the same property.)
            Behavior on offset {
                NumberAnimation { duration: 230; easing.type: Easing.OutCubic }
            }

            Item {
                id: deck
                anchors.fill: parent

                Repeater {
                    model: root.imagePaths

                    delegate: Item {
                        id: card

                        required property string modelData
                        required property int index

                        readonly property real near: Math.abs(index - deckScope.offset)
                        // Only the neighbourhood is instantiated as pixels.
                        // The delegate is cheap; the DECODE is not, and a
                        // pool of fifty 4K images decoded on open would stall
                        // the compositor for seconds.
                        readonly property bool loaded: near < 6.5
                        readonly property bool focused: near < 0.5

                        readonly property real t: Math.min(1, near)
                        readonly property real s:
                            Math.max(0.5, 1.26 - 0.34 * t - Math.max(0, near - 1) * 0.05)

                        // Distance is SHADOW, not transparency. Fading a card
                        // out lets the wallpaper through it, and a 50%
                        // photograph over a bright sky is not further away,
                        // it is gone - which is what the first pass looked
                        // like. The cards stay opaque and get darker.
                        readonly property real dim:
                            Math.min(0.56, 0.17 * t + 0.09 * Math.max(0, near - 1))

                        visible: near < 6
                        width: pickerWindow.tileW
                        height: pickerWindow.tileH
                        x: deck.width / 2 + (index - deckScope.offset) * pickerWindow.pitch
                           - width / 2
                        y: pickerWindow.baseY - height
                        // Only the outermost card fades, and only so it does
                        // not pop into existence at the screen edge.
                        opacity: Math.max(0, Math.min(1, 6 - near))
                        // Nearer tiles sit in FRONT, so the deck tucks away
                        // from the centre in both directions rather than
                        // shingling one way.
                        z: 100 - Math.round(near * 10)

                        // Grows UPWARD off the baseline: origin is the bottom
                        // edge, so the row stays level as the selection
                        // swells.
                        transform: Scale {
                            origin.x: card.width / 2
                            origin.y: card.height
                            xScale: card.s
                            yScale: card.s
                        }

                        // Overlapping photographs smear into each other
                        // without an edge. A dark ring separates them; the
                        // accent replaces it on the one you are holding.
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -1 * pickerWindow.uiScale
                            radius: 8 * pickerWindow.uiScale
                            color: "#66000000"
                            border.width: (card.focused ? 2 : 1) * pickerWindow.uiScale
                            border.color: card.focused ? "@uiAccent@" : "#CC000000"
                        }

                        Rectangle {
                            id: cardMask
                            anchors.fill: parent
                            radius: 7 * pickerWindow.uiScale
                            visible: false
                            layer.enabled: true
                        }

                        Image {
                            anchors.fill: parent
                            source: card.loaded ? "file://" + card.modelData : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            // Decoded at the size it is DRAWN, not the size of
                            // the original. Without this each card decodes a
                            // full 4K frame to paint a thumbnail.
                            sourceSize.width: Math.round(pickerWindow.tileW * 1.4)

                            layer.enabled: true
                            layer.effect: MultiEffect {
                                maskEnabled: true
                                maskSource: cardMask
                            }
                        }

                        // The shadow that stands in for distance. On top of
                        // the image rather than applied to it, so the card
                        // stays opaque and the wallpaper never shows through.
                        Rectangle {
                            anchors.fill: parent
                            radius: 7 * pickerWindow.uiScale
                            color: "#000000"
                            opacity: card.dim
                        }

                        // The one that was on the desktop when you opened.
                        // Not the accent: blue means "this is where the
                        // cursor is", and a colour cannot mean two things.
                        Rectangle {
                            anchors.fill: parent
                            radius: 7 * pickerWindow.uiScale
                            color: "transparent"
                            visible: card.modelData === root.pathOnOpen && !card.focused
                            border.width: 1.5 * pickerWindow.uiScale
                            border.color: "@clockColor@"
                            opacity: 0.9
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                root.setDeck(card.index);
                                root.commitPick();
                            }
                        }
                    }
                }
            }
        }

        // Position in the pool, and which album the image came from. There is
        // no name to show - the sync stores files as <uuid>.jpg - so the count
        // is the only orientation this surface can honestly give.
        Row {
            z: 5
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: 26 * pickerWindow.uiScale
            anchors.bottomMargin: 22 * pickerWindow.uiScale
            spacing: 8 * pickerWindow.uiScale

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.imagePaths.length === 0
                    ? "0" : String(root.deckIndex + 1).padStart(2, "0")
                color: "@uiAccent@"
                font.family: "Orbitron"
                font.pixelSize: Math.round(12 * pickerWindow.uiScale)
                font.weight: Font.DemiBold
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "/"
                color: "@mutedColor@"
                font.family: "Orbitron"
                font.pixelSize: Math.round(12 * pickerWindow.uiScale)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: String(root.imagePaths.length)
                color: "@clockColor@"
                font.family: "Orbitron"
                font.pixelSize: Math.round(12 * pickerWindow.uiScale)
                font.weight: Font.DemiBold
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: poolLabel.implicitWidth + 14 * pickerWindow.uiScale
                height: poolLabel.implicitHeight + 5 * pickerWindow.uiScale
                radius: height / 2
                color: "transparent"
                border.width: 1
                border.color: "@cardBorder@"
                Text {
                    id: poolLabel
                    anchors.centerIn: parent
                    // The album is the directory the file was synced into -
                    // dark/, light/ or both/. Not stored anywhere, so it is
                    // read back off the path.
                    text: root.poolOf(root.currentDeckPath())
                    color: "@dateColor@"
                    font.family: "Orbitron"
                    font.pixelSize: Math.round(9 * pickerWindow.uiScale)
                }
            }
        }

        // The pool is empty and the desktop is black. Without this the picker
        // opens onto nothing at all and there is no clue why - see the
        // wallpaperPoolEmpty note above.
        Text {
            z: 5
            anchors.centerIn: parent
            visible: root.wallpaperPoolEmpty
            horizontalAlignment: Text.AlignHCenter
            text: "No wallpapers in the pool.\nCheck immich-wallpaper-sync.service."
            color: "@clockColor@"
            font.pixelSize: Math.round(15 * pickerWindow.uiScale)
        }
    }

    onPickerOpenChanged: {
        if (root.pickerOpen) {
            root.pathOnOpen = root.currentPath();
            const idx = root.imagePaths.indexOf(root.currentPath());
            root.deckIndex = idx >= 0 ? idx : 0;
            pickerWindow.previewA = root.currentDeckPath();
            pickerWindow.previewB = "";
            pickerWindow.topLayer = true;
            return;
        }
        // Drop both full-screen frames on the way out. `visible: false` stops
        // the window drawing but does not release what its Images decoded,
        // and this surface holds TWO copies of a 4K frame - the one you
        // settled on and the one before it.
        pickerWindow.previewA = "";
        pickerWindow.previewB = "";
    }
}
