import QtQuick
import QtQuick.Shapes

// Panel icons as drawn geometry, the same approach as WorkspaceIcon.qml and
// for the same reason: they stay crisp and carry the same weight as the
// sheet's own outline.
//
// Coordinates are a 24x24 box centred on the origin, so every path runs
// -12..12. Three stroked slots plus one filled slot, all declared statically
// - a ShapePath cannot be a Repeater delegate, it fails silently and draws
// nothing (BeamSide.qml and WorkspaceIcon.qml document the same trap).
//
// `name` CAN change at runtime - do-not-disturb flips its bell, the power
// profile cycles through three - and that is exactly the case rule 4 breaks:
// a ShapePath whose data changes after load draws wrongly or not at all. The
// first version reassigned `name` on a live Shape and the icon visibly
// smeared when you pressed the tile.
//
// So the Shape is built by a Loader that is torn down and rebuilt whenever
// the name changes. Every Shape therefore has constant path data for its
// whole life, which is the only arrangement that works.
Item {
    id: root

    required property string name
    property color color: "@mutedColor@"
    property real thickness: 1.7
    property real uiScale: 1

    width: 24 * uiScale
    height: 24 * uiScale

    // The cloud every weather glyph is built on. Left lobe, top lobe,
    // right lobe, flat base - one closed outline, so it strokes as a
    // single edge rather than as three overlapping circles.
    readonly property string cloudPath:
        "M -7 2 C -11 2 -11 -3.5 -6.5 -4 C -6 -9 2 -10 3.5 -5 C 8 -5.5 9 2 5 2 Z"

    readonly property var art: {
        switch (name) {
        case "bell":
            return { s: ["M -6 -2 A 6 6 0 0 1 6 -2 L 6 2 L 8 5 L -8 5 L -6 2 Z",
                         "M -2 8 A 2 2 0 0 0 2 8", ""], f: "" };
        // The SAME bell as above, with a line through it. The first
        // version drew a fragment of an arc instead of the bell, so the
        // active tile showed a squiggle and a slash rather than anything
        // switched off. A negated icon has to be the icon first.
        case "bell-off":
            return { s: ["M -6 -2 A 6 6 0 0 1 6 -2 L 6 2 L 8 5 L -8 5 L -6 2 Z",
                         "M -2 8 A 2 2 0 0 0 2 8",
                         "M -8.5 -8.5 L 8.5 8.5"], f: "" };
        // Power profiles. A leaf, a gauge, a bolt - three silhouettes that
        // cannot be mistaken for one another at 21px.
        case "leaf":
            return { s: ["M -8 8 C -8 -2 -2 -8 8 -8 C 8 2 2 8 -8 8 Z",
                         "M -8 8 C -4 4 -1 2 3 0", ""], f: "" };
        case "gauge":
            return { s: ["M -7 5.5 A 7 7 0 1 1 7 5.5",
                         "M 0 5.5 L 4 1", ""],
                     f: "M -1.2 5.5 A 1.2 1.2 0 1 1 1.2 5.5 A 1.2 1.2 0 1 1 -1.2 5.5 Z" };
        case "bolt":
            return { s: ["", "", ""],
                     f: "M 1 -9.5 L -6.5 1.5 L -2 1.5 L -3 9.5 L 4.5 -1.5 L 0 -1.5 Z" };
        // Night light. A sun shedding warm, wavy light - deliberately NOT a
        // crescent, because the crescent belongs to dark mode alone and the
        // two sit one tile apart.
        case "warm":
            return { s: ["M -3.6 -3.5 A 3.6 3.6 0 1 1 3.6 -3.5 A 3.6 3.6 0 1 1 -3.6 -3.5",
                         "M -8.5 3.5 C -7.1 2.3 -5.7 2.3 -4.3 3.5 C -2.9 4.7 -1.5 4.7 -0.1 3.5 C 1.3 2.3 2.7 2.3 4.1 3.5 C 5.5 4.7 6.9 4.7 8.3 3.5",
                         "M -8.5 7.6 C -7.1 6.4 -5.7 6.4 -4.3 7.6 C -2.9 8.8 -1.5 8.8 -0.1 7.6 C 1.3 6.4 2.7 6.4 4.1 7.6 C 5.5 8.8 6.9 8.8 8.3 7.6"],
                     f: "" };
        case "wifi":
            return { s: ["M -10 -3.5 A 16 16 0 0 1 10 -3.5",
                         "M -7 0 A 11 11 0 0 1 7 0",
                         "M -3.5 3.5 A 6 6 0 0 1 3.5 3.5"],
                     f: "M -1 7 A 1 1 0 1 1 1 7 A 1 1 0 1 1 -1 7 Z" };
        case "bluetooth":
            return { s: ["M -5 -5 L 5 5 L 0 9 L 0 -9 L 5 -5 L -5 5", "", ""], f: "" };
        case "moon":
            return { s: ["M 7 2.8 A 8 8 0 0 1 -2.8 -7 A 8 8 0 1 0 7 2.8 Z", "", ""], f: "" };
        case "sun":
            return { s: ["M -4 0 A 4 4 0 1 1 4 0 A 4 4 0 1 1 -4 0",
                         "M 0 -10 L 0 -7 M 0 7 L 0 10 M -10 0 L -7 0 M 7 0 L 10 0",
                         "M -7.1 -7.1 L -5 -5 M 5 5 L 7.1 7.1 M 7.1 -7.1 L 5 -5 M -5 5 L -7.1 7.1"],
                     f: "" };
        // ── weather ──────────────────────────────────────────────────────
        //
        // One cloud, drawn once and reused by every condition that has one,
        // with whatever falls out of it in the second slot. Cubics rather
        // than arcs: an arc whose endpoints are further apart than its
        // diameter is silently dropped by the renderer, and these were
        // written by hand without a canvas to check them against.
        //
        // The cloud sits high in the box (its base at y=2) so there is room
        // under it for rain, snow or a bolt without the glyph growing.
        case "cloud":
            return { s: [root.cloudPath, "", ""], f: "" };
        // The sun behind it, not beside it - "partly" is an occlusion, and
        // two separate symbols side by side read as two forecasts.
        case "cloud-sun":
            return { s: [root.cloudPath,
                         "M -9.5 -4 A 3.6 3.6 0 0 1 -2.4 -4.6",
                         "M -6 -11 L -6 -9 M -11.5 -5.5 L -9.5 -5.5 M -10 -9.5 L -8.6 -8.1"],
                     f: "" };
        case "fog":
            return { s: [root.cloudPath, "M -7 5.5 L 5 5.5 M -4 9 L 7 9", ""], f: "" };
        case "drizzle":
            return { s: [root.cloudPath, "M -3 5 L -4.2 8 M 2 5 L 0.8 8", ""], f: "" };
        case "rain":
            return { s: [root.cloudPath, "M -4 5 L -5.6 9.5 M 0 5 L -1.6 9.5 M 4 5 L 2.4 9.5", ""],
                     f: "" };
        case "snow":
            return { s: [root.cloudPath,
                         "M -4 6 L -4 10.5 M -5.9 7 L -2.1 9.5 M -2.1 7 L -5.9 9.5",
                         "M 3 6 L 3 10.5 M 1.1 7 L 4.9 9.5 M 4.9 7 L 1.1 9.5"],
                     f: "" };
        // The bolt is filled, where the rest of the weather is stroked: it
        // is the one mark that has to read at a glance across a room.
        case "storm":
            return { s: [root.cloudPath, "", ""],
                     f: "M 0.2 3.5 L -3.2 9 L -0.6 9 L -1.6 12.5 L 2.8 6.5 L 0.4 6.5 Z" };
        // The idle tile's three states. An eye because what the tile governs
        // is whether anything is WATCHING for idleness - a padlock would
        // collide with the lock tile sitting next to it, and a moon with dark
        // mode two cells over.
        case "eye":
            return { s: ["M -10 0 C -6 -6 6 -6 10 0 C 6 6 -6 6 -10 0 Z", "", ""],
                     f: "M -2.6 0 A 2.6 2.6 0 1 1 2.6 0 A 2.6 2.6 0 1 1 -2.6 0 Z" };
        // The SAME eye with a line through it, for the same reason bell-off
        // redraws the bell: a negated icon has to be the icon first, or the
        // off state reads as an unrelated glyph rather than as "that thing,
        // switched off".
        case "eye-off":
            return { s: ["M -10 0 C -6 -6 6 -6 10 0 C 6 6 -6 6 -10 0 Z",
                         "",
                         "M -9.5 -9.5 L 9.5 9.5"],
                     f: "M -2.6 0 A 2.6 2.6 0 1 1 2.6 0 A 2.6 2.6 0 1 1 -2.6 0 Z" };
        // Four corner brackets: idle is being held off by sway's own
        // `inhibit_idle fullscreen`, not by the tile. Deliberately not an eye
        // variant - the cause is different from "switched off by hand" and the
        // glyph is the only thing that says which one is in force.
        case "fullscreen":
            return { s: ["M -9 -4 L -9 -9 L -4 -9 M 4 -9 L 9 -9 L 9 -4",
                         "M 9 4 L 9 9 L 4 9 M -4 9 L -9 9 L -9 4",
                         ""],
                     f: "" };
        // A record: outer edge, one groove, spindle hole. The quick standby
        // tile, and it is the standby SCREEN's own emblem - that surface is a
        // spinning record (qml/standby/Sleeve.qml), so the tile wears the
        // thing it summons rather than another clock or another eye.
        //
        // Deliberately not an eye variant. The idle tile two cells along is
        // the eye, and these two toggles are easy enough to confuse by name
        // without sharing a silhouette as well.
        case "disc":
            return { s: ["M 0 -9.5 A 9.5 9.5 0 1 1 0 9.5 A 9.5 9.5 0 1 1 0 -9.5 Z",
                         "M 0 -4.6 A 4.6 4.6 0 1 1 0 4.6 A 4.6 4.6 0 1 1 0 -4.6 Z",
                         ""],
                     f: "M -1.6 0 A 1.6 1.6 0 1 1 1.6 0 A 1.6 1.6 0 1 1 -1.6 0 Z" };
        case "speaker":
            return { s: ["M 5 -4.5 A 5 5 0 0 1 5 4.5", "", ""],
                     f: "M -8 -3 L -4 -3 L 1 -8 L 1 8 L -4 3 L -8 3 Z" };
        case "speaker-muted":
            return { s: ["M 4 -4 L 9.5 4", "M 9.5 -4 L 4 4", ""],
                     f: "M -8 -3 L -4 -3 L 1 -8 L 1 8 L -4 3 L -8 3 Z" };
        case "phone":
            return { s: ["M -6 -10 L 6 -10 A 2 2 0 0 1 8 -8 L 8 8 A 2 2 0 0 1 6 10 L -6 10 A 2 2 0 0 1 -8 8 L -8 -8 A 2 2 0 0 1 -6 -10 Z",
                         "M -2 7 L 2 7", ""], f: "" };
        case "clipboard":
            return { s: ["M -6 -8 L -8 -8 A 1.5 1.5 0 0 0 -9.5 -6.5 L -9.5 8.5 A 1.5 1.5 0 0 0 -8 10 L 8 10 A 1.5 1.5 0 0 0 9.5 8.5 L 9.5 -6.5 A 1.5 1.5 0 0 0 8 -8 L 6 -8",
                         "M -5 -10 L 5 -10 A 1.5 1.5 0 0 1 6.5 -8.5 L 6.5 -6 L -6.5 -6 L -6.5 -8.5 A 1.5 1.5 0 0 1 -5 -10 Z", ""],
                     f: "" };
        case "upload":
            return { s: ["M -9 6 L -9 9 A 1.5 1.5 0 0 0 -7.5 10.5 L 7.5 10.5 A 1.5 1.5 0 0 0 9 9 L 9 6",
                         "M 0 -10 L 0 4",
                         "M -5 -5 L 0 -10 L 5 -5"], f: "" };
        case "lock":
            return { s: ["M -8 -2 L 8 -2 A 2 2 0 0 1 10 0 L 10 7 A 2 2 0 0 1 8 9 L -8 9 A 2 2 0 0 1 -10 7 L -10 0 A 2 2 0 0 1 -8 -2 Z",
                         "M -4 -2 L -4 -5 A 4 4 0 0 1 4 -5 L 4 -2", ""],
                     f: "" };
        // A bubble with a tail off the bottom-left. Not the bell: that one
        // is do-not-disturb's, and a Messages button wearing it reads as
        // notifications rather than as texts.
        case "message":
            return { s: ["M -9 -8 L 9 -8 A 2 2 0 0 1 11 -6 L 11 4 A 2 2 0 0 1 9 6 L -3 6 L -8 10 L -8 6 L -9 6 A 2 2 0 0 1 -11 4 L -11 -6 A 2 2 0 0 1 -9 -8 Z",
                         "", ""], f: "" };
        // A ring and a tail. Drawn as a full circle rather than the usual
        // open arc because at the 13px this renders at, an arc's two end
        // caps read as a break in the glass.
        case "search":
            return { s: ["M -2 -2 m -6 0 a 6 6 0 1 0 12 0 a 6 6 0 1 0 -12 0",
                         "M 2.4 2.4 L 8 8", ""], f: "" };
        // A pencil over a baseline: the compose button. No paper behind it -
        // at this size the sheet outline and the pencil merge into a smudge.
        case "edit":
            return { s: ["M -8 4 L -8 8 L -4 8 L 7 -3 L 3 -7 L -8 4 Z",
                         "M 2 -6 L 6 -2", ""], f: "" };
        // Three stacked dots, a conversation row's "more" trigger. One
        // filled path carrying three disjoint circles rather than three
        // ShapePaths - the `f` slot already exists on every icon and a dot
        // this small does not need a stroke to read.
        // Dots of 2.2, not 1.2. This icon is drawn at the smallest scale
        // anything in the tree asks for, and the glyph box is 24 units: at
        // the 0.45 it was first given, a 1.2 radius came out as a 1.1px dot
        // - three of them, on a 2.6px pitch, inside a 22px button. The
        // radius and the call site's scale have to be read together.
        case "more":
            return { s: ["", "", ""],
                     f: "M -2.2 -6.5 A 2.2 2.2 0 1 1 2.2 -6.5 A 2.2 2.2 0 1 1 -2.2 -6.5 Z "
                      + "M -2.2 0 A 2.2 2.2 0 1 1 2.2 0 A 2.2 2.2 0 1 1 -2.2 0 Z "
                      + "M -2.2 6.5 A 2.2 2.2 0 1 1 2.2 6.5 A 2.2 2.2 0 1 1 -2.2 6.5 Z" };
        }
        return { s: ["", "", ""], f: "" };
    }

    Loader {
        id: builder
        anchors.fill: parent
        sourceComponent: glyph

        Connections {
            target: root
            function onNameChanged() {
                // Tear down and rebuild: a reload is the point, not a cost.
                // These are eleven short paths, rebuilt only when a toggle
                // is actually pressed.
                builder.active = false;
                builder.active = true;
            }
        }
    }

    Component {
        id: glyph

        Shape {
            anchors.fill: parent
            transform: [
                Scale { xScale: root.uiScale; yScale: root.uiScale },
                Translate { x: root.width / 2; y: root.height / 2 }
            ]
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeColor: root.color
                strokeWidth: root.thickness
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: root.art.s[0] }
            }
            ShapePath {
                strokeColor: root.color
                strokeWidth: root.thickness
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: root.art.s[1] }
            }
            ShapePath {
                strokeColor: root.color
                strokeWidth: root.thickness
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: root.art.s[2] }
            }
            ShapePath {
                strokeColor: "transparent"
                strokeWidth: 0
                fillColor: root.color
                PathSvg { path: root.art.f }
            }
        }
    }
}
