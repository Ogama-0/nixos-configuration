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

    // A COLOUR, never the token string. Consumers read .r/.g/.b and
    // .hslHue off this; a string has none of them, so returning one draws
    // black and does it silently.
    readonly property color fallbackStop: "@uiAccent@"

    function stopAt(i) {
        if (!root.stops || root.stops.length === 0) return root.fallbackStop;
        return root.stops[i % root.stops.length];
    }

    // The ground. Not black: a black screen with three coloured fields on it
    // reads as a screensaver from 2003. Taking the cover's own hue down to 7%
    // lightness keeps the whole surface one colour family, which is most of
    // what makes it look designed rather than tinted.
    readonly property color ground: {
        const c = root.stopAt(0);
        return Qt.hsla(c.hslHue, Math.min(c.hslSaturation, 0.45), 0.07, 1);
    }

    Rectangle {
        anchors.fill: parent
        color: root.ground

        // A long vertical lift under the fields, so the corners are not all
        // the same value. Cheap depth: one more gradient, no extra item.
        Rectangle {
            anchors.fill: parent
            opacity: 0.55
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.05) }
                GradientStop { position: 0.55; color: "transparent" }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.35) }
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
            opacity: field.peakOpacity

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

    // Two jobs in one gradient: it darkens the left quarter so the cards
    // always have something to sit on whatever the fields are doing, and it
    // lifts the right so the stage does not go flat.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.46) }
            GradientStop { position: 0.34; color: Qt.rgba(0, 0, 0, 0.12) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.06) }
        }
    }
}
