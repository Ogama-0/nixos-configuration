import QtQuick
import QtQuick.Shapes

// The standby screen's whole background. There is no wallpaper behind it and
// no photograph in it: every pixel is drawn from the colours of the cover
// that is playing.
//
// Three soft fields over a near-black wash of the dominant hue, each drifting
// on its own long cycle so the picture never repeats and never snaps. They
// are Shape ellipses with a RadialGradient fill, NOT blurred Rectangles: a
// MultiEffect blur over a 900px circle is re-rendered every frame it moves,
// while a gradient fill is one GPU pass whatever the item does. Same look,
// and the difference is most of the power budget of a screen that stays up
// for as long as the album lasts.
//
// Path data is constant for the life of each Shape - a fixed ellipse at the
// origin - and the drift is applied to the Item around it. That is rule 4 in
// docs/adding-a-bar-widget.md: a ShapePath whose geometry changes after load
// draws nothing at all, silently. The COLOURS change freely; only geometry
// is forbidden.
Item {
    id: root

    // The swept stops from ArtPalette. Bound, not copied, so the fields move
    // through a track change on exactly the same curve as the wave - there is
    // no separate crossfade here and nothing to keep in step.
    property var stops: []

    // Everything in here repeats forever, so it is gated rather than left
    // running behind a hidden surface (rule 1, docs/adding-a-bar-widget.md).
    property bool animating: true

    // Which way up the desktop is, from @themeIsLight@ - the one token in
    // lib/qml-theme.nix that is not a colour. This surface cannot infer its
    // polarity from the palette it is handed, because it does not take a
    // ground from the palette at all: it paints one out of the record. In
    // light the whole picture inverts, and the album's colours come down
    // onto a pale ground instead of up off a near-black one.
    readonly property bool light: @themeIsLight@

    // What the cover is like as a whole, from ArtPalette - how much colour
    // is on it (0.02 for a black-and-white sleeve, 0.29 for a gold one) and
    // how dark it is (0.04 to 0.84).
    //
    // They are here because the ground is the one thing on this screen that
    // should NOT be a flat function of the dominant colour. A sleeve that is
    // 90% black with a red insect on it was coming out as a red screen - the
    // dominant was red, so everything was - when what it should look like is
    // a black screen with red in it.
    //
    // Eased locally. ArtPalette deliberately refuses to animate these (the
    // stops travel; a single number has nowhere to travel to), but a ground
    // that steps to a new lightness on a track change is exactly the kind of
    // movement this screen exists not to make.
    property real chromaMass: 0
    property real tone: 0.5

    Behavior on chromaMass { NumberAnimation { duration: 2400; easing.type: Easing.InOutQuad } }
    Behavior on tone { NumberAnimation { duration: 2400; easing.type: Easing.InOutQuad } }

    // chromaMass as a 0..1 dial. 0.22 is about where a cover stops reading
    // as "a dark photograph with something coloured in it" and starts
    // reading as a poster - above that the fields are at full strength and
    // this is the picture it always was.
    readonly property real colourfulness: Math.min(1, root.chromaMass / 0.22)

    // A COLOUR, never the token string. Consumers read .r/.g/.b and
    // .hslHue off this; a string has none of them, so returning one draws
    // black and does it silently.
    readonly property color fallbackStop: "@uiAccent@"

    function stopAt(i) {
        if (!root.stops || root.stops.length === 0) return root.fallbackStop;
        return root.stops[i % root.stops.length];
    }

    // The ground. Not black: a black screen with three coloured fields on it
    // reads as a screensaver from 2003. Taking the cover's own hue to the
    // very bottom (or, in light, the very top) of the lightness range keeps
    // the whole surface one colour family, which is most of what makes it
    // look designed rather than tinted.
    //
    // Both ends of it follow the sleeve rather than being fixed. A black
    // cover gets a ground a third as light as a white one does, and a cover
    // with no colour on it gets a near-neutral one instead of a wash of a
    // hue that is barely in the artwork.
    readonly property color ground: {
        const c = root.stopAt(0);
        // Light carries more of the hue at a shallower angle: at 90%
        // lightness a quarter-saturated tint is indistinguishable from
        // plain cream, and the point of the surface is that it is the
        // colour of the record.
        const sat = Math.min(c.hslSaturation, root.light ? 0.62 : 0.45)
                    * (root.light ? 0.42 + 0.58 * root.colourfulness
                                  : 0.30 + 0.70 * root.colourfulness);
        const l = root.light ? 0.86 + 0.07 * root.tone
                             : 0.03 + 0.07 * root.tone;
        return Qt.hsla(c.hslHue, sat, l, 1);
    }

    // How much of each field's declared opacity is actually used. A cover
    // with next to no colour on it should not have three colour fields at
    // full strength drifting across it; that is the other half of the black
    // sleeve with the red insect.
    //
    // Light gets a lighter touch at the same colourfulness: a saturated
    // field over a pale ground is a much louder mark than the same field
    // over a near-black one.
    readonly property real fieldStrength:
        root.light ? 0.42 + 0.50 * root.colourfulness
                   : 0.45 + 0.55 * root.colourfulness

    Rectangle {
        anchors.fill: parent
        color: root.ground

        // A long vertical lift under the fields, so the corners are not all
        // the same value. Cheap depth: one more gradient, no extra item.
        // It lifts the TOP in both variants - light from above is the one
        // thing that does not invert - which on the light ground means a
        // wash of white rather than the dark foot the dark one gets.
        Rectangle {
            anchors.fill: parent
            opacity: 0.55
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop {
                    position: 0.0
                    color: root.light ? Qt.rgba(1, 1, 1, 0.5) : Qt.rgba(1, 1, 1, 0.05)
                }
                GradientStop { position: 0.55; color: "transparent" }
                GradientStop {
                    position: 1.0
                    color: root.light ? Qt.rgba(0, 0, 0, 0.09) : Qt.rgba(0, 0, 0, 0.35)
                }
            }
        }
    }

    // One field. Declared three times rather than built by a Repeater,
    // because each wants its own size and timing - three drifts on one curve
    // with different offsets read as a single object sliding about, not as
    // weather.
    component Field: Item {
        id: field

        property color tint: "#ffffff"
        property real radius: 400
        property real peakOpacity: 0.5

        implicitWidth: field.radius * 2
        implicitHeight: field.radius * 2

        Shape {
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            // Scaled by how much colour the cover actually has - see
            // fieldStrength. A field is a statement about the record, and a
            // record with no colour on it has nothing to state.
            opacity: field.peakOpacity * root.fieldStrength

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: field.radius
                    centerY: field.radius
                    centerRadius: field.radius
                    focalX: field.radius
                    focalY: field.radius
                    // Four stops, declared. GradientStop is not an Item and
                    // draws nothing as a Repeater delegate - the same trap
                    // Music.qml's wave documents.
                    //
                    // The ramp is deliberately not linear. A straight
                    // colour-to-transparent fade leaves a visible disc edge;
                    // holding the colour to 25% and then falling away in a
                    // long tail is what makes it read as light rather than as
                    // a circle.
                    GradientStop { position: 0.0; color: Qt.rgba(field.tint.r, field.tint.g, field.tint.b, 0.85) }
                    GradientStop { position: 0.25; color: Qt.rgba(field.tint.r, field.tint.g, field.tint.b, 0.52) }
                    GradientStop { position: 0.6; color: Qt.rgba(field.tint.r, field.tint.g, field.tint.b, 0.16) }
                    GradientStop { position: 1.0; color: Qt.rgba(field.tint.r, field.tint.g, field.tint.b, 0.0) }
                }
                PathAngleArc {
                    centerX: field.radius
                    centerY: field.radius
                    radiusX: field.radius
                    radiusY: field.radius
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }
    }

    Field {
        id: fieldA
        tint: root.stopAt(0)
        radius: Math.max(root.width, root.height) * 0.42
        peakOpacity: 0.52
        x: root.width * 0.62 - radius
        y: root.height * 0.18 - radius

        // 54 and 67 seconds, deliberately not multiples of each other so the
        // pair never lines back up into an obvious diagonal.
        SequentialAnimation on x {
            running: root.animating
            loops: Animation.Infinite
            NumberAnimation { to: root.width * 0.74 - fieldA.radius; duration: 54000; easing.type: Easing.InOutSine }
            NumberAnimation { to: root.width * 0.62 - fieldA.radius; duration: 54000; easing.type: Easing.InOutSine }
        }
        SequentialAnimation on y {
            running: root.animating
            loops: Animation.Infinite
            NumberAnimation { to: root.height * 0.34 - fieldA.radius; duration: 67000; easing.type: Easing.InOutSine }
            NumberAnimation { to: root.height * 0.18 - fieldA.radius; duration: 67000; easing.type: Easing.InOutSine }
        }
    }

    Field {
        id: fieldB
        tint: root.stopAt(1)
        radius: Math.max(root.width, root.height) * 0.36
        peakOpacity: 0.44
        x: root.width * 0.14 - radius
        y: root.height * 0.76 - radius

        SequentialAnimation on x {
            running: root.animating
            loops: Animation.Infinite
            NumberAnimation { to: root.width * 0.28 - fieldB.radius; duration: 83000; easing.type: Easing.InOutSine }
            NumberAnimation { to: root.width * 0.14 - fieldB.radius; duration: 83000; easing.type: Easing.InOutSine }
        }
        SequentialAnimation on y {
            running: root.animating
            loops: Animation.Infinite
            NumberAnimation { to: root.height * 0.62 - fieldB.radius; duration: 71000; easing.type: Easing.InOutSine }
            NumberAnimation { to: root.height * 0.76 - fieldB.radius; duration: 71000; easing.type: Easing.InOutSine }
        }
    }

    Field {
        id: fieldC
        tint: root.stopAt(2)
        radius: Math.max(root.width, root.height) * 0.30
        peakOpacity: 0.36
        x: root.width * 0.86 - radius
        y: root.height * 0.88 - radius

        SequentialAnimation on y {
            running: root.animating
            loops: Animation.Infinite
            NumberAnimation { to: root.height * 0.70 - fieldC.radius; duration: 97000; easing.type: Easing.InOutSine }
            NumberAnimation { to: root.height * 0.88 - fieldC.radius; duration: 97000; easing.type: Easing.InOutSine }
        }
    }

    // Two jobs in one gradient: it pushes the left quarter away from the
    // fields so the cards always have something quiet to sit on whatever the
    // fields are doing, and it keeps the stage end from going flat.
    //
    // Away from, not down: in light that means washing the left with the
    // ground's own white rather than with black. Darkening it there would
    // put cream cards with near-black ink on the one dim patch of a pale
    // screen, which is the inversion this whole variant exists to undo.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: 0.0
                color: root.light ? Qt.rgba(1, 1, 1, 0.52) : Qt.rgba(0, 0, 0, 0.46)
            }
            GradientStop {
                position: 0.34
                color: root.light ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.12)
            }
            GradientStop {
                position: 1.0
                color: root.light ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(0, 0, 0, 0.06)
            }
        }
    }
}
