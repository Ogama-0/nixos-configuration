import QtQuick
import QtQuick.Shapes

// How far through the track you are, drawn as a braid in the cover's own
// colours: four strands at their own phases, speeds and wavelengths, growing
// from the left edge to the playhead, with a flat divider line for the part
// that has not played yet.
//
// Lifted out of the music card, which is where it was first written and
// where it still appears - the standby screen draws the same bar, and two
// copies of this maths would be two braids that drifted apart the first time
// either was touched.
//
// Geometry only: the strands are PathPolylines fed from a cache, so there
// are no repaint calls anywhere in here. The scene graph redraws them when
// the cache changes and not otherwise.
Item {
    id: root

    // 0..1. A track with no length (a stream) should hide this item rather
    // than pass 0 - a bar that can never fill is worse than no bar.
    property real progress: 0
    // The cover's colours. Empty falls back to `fallback` for every strand.
    property var strands: []
    property color fallback: "@uiAccent@"
    // The line for the part not yet played.
    property color trackColor: "@dividerColor@"
    // Gated: this drives a repeating timer (rule 1,
    // docs/adding-a-bar-widget.md). The caller binds it to the surface being
    // up AND something playing.
    property bool running: false
    property real uiScale: 1

    // Click-to-seek, as a fraction of the track. The component does not
    // know what a second is, so it reports WHERE you clicked and lets the
    // caller decide what that means - the music card seeks, the standby
    // screen (which dismisses on any click) ignores it.
    property bool seekable: false
    signal seekRequested(real fraction)

    property real wavePhase: 0

    property var strandCache: []
    property var trackCache: []

    // Fixed at four so the Repeater's model never changes; how many are
    // actually drawn depends on how many colours the cover gave us, and the
    // rest are stroked transparent. A Repeater whose model changes rebuilds
    // every delegate, which here would mean rebuilding four ShapePaths to
    // change a colour.
    readonly property int strandCount: 4
    readonly property int liveStrands: {
        const n = root.strands.length > 0 ? root.strands.length : 1;
        return Math.min(4, Math.max(3, n));
    }

    function strandColor(s) {
        const pal = root.strands.length > 0 ? root.strands : [root.fallback];
        const c = Qt.color(pal[s % pal.length]);
        return Qt.rgba(c.r, c.g, c.b, 0.85);
    }

    function rebuildWave() {
        const midY = root.height / 2;
        const splitX = root.width * root.progress;
        const k = root.uiScale;

        // The unplayed remainder: a flat line from the playhead to the right
        // edge. Two points, but kept in a cache like the rest so there is one
        // rebuild path.
        root.trackCache = splitX < root.width
            ? [Qt.point(splitX, midY), Qt.point(root.width, midY)]
            : [];

        const step = Math.max(2, 2 * k);
        const next = [];
        for (let s = 0; s < root.strandCount; s++) {
            const phaseOffset = s * 1.7;
            const speedFactor = 1 + s * 0.12;
            const amplitude = (5 + (s % 2) * 2) * k;
            const wavelength = (6 + s * 1.3) * k;
            const pts = [];
            for (let x = 0; x <= splitX; x += step) {
                // Tapered onto the centreline at both ends, so the braid
                // starts and finishes as a point rather than as four lines
                // stopping together.
                const ramp = Math.min(1, x / (20 * k), (splitX - x) / (20 * k));
                pts.push(Qt.point(x, midY + amplitude * ramp
                    * Math.sin(x / wavelength + root.wavePhase * speedFactor + phaseOffset)));
            }
            next.push(pts);
        }
        root.strandCache = next;
    }

    onProgressChanged: root.rebuildWave()
    // Every cached point is scaled by this - step, amplitude, wavelength and
    // the taper - and it resolves after the first layout. A paused track
    // ticks no phase, so without this the braid keeps the stale scale until
    // progress next moves.
    onUiScaleChanged: root.rebuildWave()
    onWidthChanged: root.rebuildWave()
    onHeightChanged: root.rebuildWave()
    onWavePhaseChanged: root.rebuildWave()
    Component.onCompleted: root.rebuildWave()

    // 33ms, the same beat as everything else that moves on this desktop.
    Timer {
        interval: 33
        repeat: true
        running: root.running
        onTriggered: root.wavePhase += 0.1256
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.seekable
        onClicked: mouse => root.seekRequested(
            Math.max(0, Math.min(1, mouse.x / root.width)))
    }

    Shape {
        id: waveShape
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: root.trackColor
            strokeWidth: 2 * root.uiScale
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathPolyline { path: root.trackCache }
        }

        // A ShapePath cannot be a Repeater delegate - it fails silently and
        // draws nothing. The delegate owns one and pushes it into the Shape.
        Repeater {
            model: root.strandCount

            Item {
                required property int index

                property ShapePath shapePath: ShapePath {
                    strokeColor: index < root.liveStrands
                        ? root.strandColor(index)
                        : "transparent"
                    strokeWidth: 2.2 * root.uiScale
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathPolyline { path: root.strandCache[index] || [] }
                }

                Component.onCompleted: waveShape.data.push(shapePath)
            }
        }
    }
}
