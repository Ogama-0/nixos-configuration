import QtQuick
import QtQuick.Shapes
import "../common"

// The Horizon: one standing wave, mirrored about its own axis, with the
// sleeve resting on it.
//
// The shape is a STAIRCASE, and that is deliberate. It began as a sampling
// artefact - twenty cava bands held flat across a thousand pixels, so the
// outline climbed in treads - and it looked better than the smooth carrier
// that replaced it. So it is drawn properly now: treads laid out on real
// band boundaries with real vertical risers, mirrored about the sleeve so
// the centre is the bass and the ends are the top of the spectrum. The steps
// ARE the spectrum, one plateau per band, rather than an accident of how it
// was sampled.
//
// Geometry is rebuilt on one 30Hz tick, the same beat the music card runs on
// (see Music.qml - a NumberAnimation would step this once per displayed
// frame instead, which doubled that card's cost for no visible gain).
Item {
    id: root

    // The swept palette. Each layer takes its own stop, so the stack is the
    // ramp - and because the stops reach their new colour one after another,
    // a track change travels through the layers instead of switching them
    // all at once.
    property var stops: []
    // 0..100, cava's units: this machine's output, or RemoteSpectrum's
    // stand-in when the phone is the player.
    property var levels: []
    // Amplitude, 0..1. Driven to 0 when paused so the wave lies down.
    property real amplitude: 1
    // Where the sleeve is, and how far the wave reaches either side of it.
    property real centreX: width / 2
    property real axisY: height * 0.4
    property real span: width / 2
    // A skip throws a swell through the wave; 0 at rest.
    property real swell: 0
    property bool active: true

    // Which way up the desktop is, from @themeIsLight@. The wave is drawn in
    // the album's own colours either way; what changes is that on the light
    // variant's pale ground those colours have to come DOWN to be a mark at
    // all, and the lit core goes from near-white to near-black.
    readonly property bool light: @themeIsLight@

    ColorUtils { id: colours }

    readonly property int layers: 5
    readonly property int bandCount: 20

    // How much of the spectrum the span is spent on.
    //
    // cava's top bands are near-silent almost all the time - music has
    // very little energy up there - so mapping all twenty across the
    // wave spent its outer thirds drawing a flat line. The quiet end of
    // the spectrum is cut instead, and the bands that actually move get
    // the whole span: the same staircase, with no dead stretches in it.
    readonly property real spectrumSpan: 0.6
    readonly property int activeBands:
        Math.max(4, Math.round(root.bandCount * root.spectrumSpan))

    // A COLOUR, never the token string. Consumers read .r/.g/.b and
    // .hslHue off this; a string has none of them, so returning one draws
    // black and does it silently.
    readonly property color fallbackStop: "@uiAccent@"

    function stopAt(i) {
        if (!root.stops || root.stops.length === 0) return root.fallbackStop;
        return root.stops[i % root.stops.length];
    }

    // Smoothed bands. cava smooths in time already, but the treads are wide
    // and flat, so any residual jitter reads as the whole step twitching
    // rather than as a line wobbling.
    property var bands: []

    Timer {
        interval: 33
        running: root.active
        repeat: true
        onTriggered: root.step()
    }

    property real phase: 0

    // cava emits 0..100 but almost never reaches the top of it: 100 is a bass
    // transient, and an ordinary loud passage sits around 40. Drawn
    // literally the wave spends a whole track as a thin line with a kink in
    // it, which is what "the shape is gone" looks like from across a room.
    // The gain is applied before the floor so a quiet passage still has
    // visible structure rather than being clamped flat.
    readonly property real gain: 1.8

    function step() {
        const src = root.levels || [];
        const next = [];
        for (let i = 0; i < root.bandCount; i++) {
            const raw = (i < src.length ? src[i] : 0) / 100;
            const target = Math.min(1, raw * root.gain);
            const prev = i < root.bands.length ? root.bands[i] : 0;
            next.push(prev + (target - prev) * 0.5);
        }
        root.bands = next;
        root.phase += 0.045;
        root.rebuild();
    }

    // One polyline per layer per side. Rebuilt in place into `cache`, which
    // the ShapePaths below are bound to.
    property var cache: []

    function rebuild() {
        const segs = root.bandCount * 2;
        const w = (root.span * 2) / segs;
        const out = [];

        for (let l = 0; l < root.layers; l++) {
            const t = root.layers > 1 ? l / (root.layers - 1) : 0;
            const amp = root.height * 0.26 * (1 - t * 0.42)
                        * root.amplitude * (1 + root.swell * 1.5);
            for (let sign = 1; sign >= -1; sign -= 2) {
                const pts = [];
                for (let s = 0; s < segs; s++) {
                    const x0 = root.centreX - root.span + s * w;
                    const x1 = x0 + w;
                    const p = (s + 0.5) / segs;
                    const d = Math.abs(s + 0.5 - segs / 2) / (segs / 2);
                    const v = root.bands[Math.min(root.activeBands - 1,
                                                  Math.floor(d * root.activeBands))] || 0;
                    // What makes the staircase alive rather than a diagram.
                    //
                    // Two ripples per layer at different rates, and both
                    // travel OUTWARD from the sleeve (the `- root.phase`
                    // terms against `d`, which is distance from the centre),
                    // so the steps march away from the record in time with
                    // it instead of breathing on the spot. The layers are
                    // offset against each other so the stack never lines up
                    // into one thick outline.
                    const march = d * 9 - root.phase * 2.1 + l * 1.3;
                    const live = 0.72 + 0.20 * Math.sin(march)
                                      + 0.12 * Math.sin(march * 0.37 + root.phase * 1.3);
                    // Windowed to both ends, so the wave dies away rather
                    // than being cut off by the edge of its span.
                    //
                    // The exponent decides how much of the span is spent
                    // arriving. Above 1 the amplitude collapses early, so
                    // by the time the treads reach the cards they are
                    // already a flat line and what shows through the
                    // translucent plate behind them is a line, not a
                    // staircase crossing a card.
                    const env = Math.pow(Math.sin(p * Math.PI), 1.15);
                    // A floor high enough that a quiet passage still has
                    // a wave rather than a line with a wobble on it: the
                    // travelling modulation above has something to move.
                    const y = root.axisY + sign * amp * (0.34 + 0.66 * v) * live * env;
                    pts.push(Qt.point(x0, y));   // the riser
                    pts.push(Qt.point(x1, y));   // the tread
                }
                out.push(pts);
            }
        }
        root.cache = out;
    }

    Shape {
        id: wave
        anchors.fill: parent
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        // A ShapePath cannot be a Repeater delegate - it fails silently and
        // draws nothing (rule 4, docs/adding-a-bar-widget.md). The delegate
        // is an Item that OWNS a ShapePath and pushes it into the Shape, the
        // same arrangement Music.qml's wave ring uses.
        Repeater {
            model: root.layers * 2

            delegate: Item {
                id: strand
                required property int index

                // NOT `layer`: Item.layer is FINAL, and a property that shadows it
                // is refused at load time with "Cannot override FINAL property".
                readonly property int layerIndex: Math.floor(strand.index / 2)
                readonly property real t:
                    root.layers > 1 ? strand.layerIndex / (root.layers - 1) : 0

                // The stop this strand wears, as a mark on the ground it
                // is actually drawn on - see ColorUtils.mark. Unchanged in
                // dark; saturated rather than darkened in light, which is
                // the difference between the cover's orange and a brown
                // one.
                readonly property color strandColor:
                    colours.mark(root.stopAt(strand.layerIndex), root.light)

                property ShapePath shapePath: ShapePath {
                    fillColor: "transparent"
                    // Carried a little heavier on the light ground: the same
                    // alpha over cream is half the mark it is over black.
                    strokeColor: Qt.rgba(strand.strandColor.r,
                                         strand.strandColor.g,
                                         strand.strandColor.b,
                                         (root.light ? 0.18 : 0.12)
                                         + (root.light ? 0.50 : 0.42)
                                           * Math.pow(1 - strand.t, 1.5))
                    strokeWidth: 2 + (1 - strand.t) * 4
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathPolyline { path: root.cache[strand.index] || [] }
                }

                Component.onCompleted: wave.data.push(strand.shapePath)
            }
        }
    }

    // The bright core, the bar's own trick: a thin near-white line on the
    // innermost treads so the stack has a lit edge instead of being five
    // translucent strokes. Layer 0's exact geometry, read back out of the
    // same cache - a core that drifts against its own wave is the thing that
    // looks like a mistake.
    //
    // "Bright" means away from the ground, not white. On the light variant a
    // near-white core over a pale ground is a line that is there in the
    // scene graph and nowhere on the screen, so it goes near-black and the
    // stack keeps its lit edge.
    readonly property color coreColor:
        root.light ? Qt.rgba(0.12, 0.10, 0.11, 0.8) : Qt.rgba(1, 0.98, 0.95, 0.9)

    Shape {
        anchors.fill: parent
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer
        opacity: 0.5 * root.amplitude

        ShapePath {
            fillColor: "transparent"
            strokeColor: root.coreColor
            strokeWidth: 1.4
            PathPolyline { path: root.cache[0] || [] }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.coreColor
            strokeWidth: 1.4
            PathPolyline { path: root.cache[1] || [] }
        }
    }
}
