import QtQuick
import QtQuick.Shapes
import QtQuick.Effects

// The record. A spinning disc of the cover art, with the accent glowing out
// behind it and a fixed highlight across it.
//
// Three states it has to survive, and they are deliberately ONE code path:
// no art at all, art still downloading, and art that failed. All three draw
// the groove disc, and a cover dissolves in over it if and when one arrives.
// There is no state in which this is a black square or a broken-image box.
Item {
    id: root

    property string artUrl: ""
    property color accent: "@uiAccent@"

    // The glow behind the disc, separately from the accent the grooves are
    // cut in, and the two genuinely differ on the light variant: the glow is
    // thrown onto the screen's own pale ground and has to come down to be
    // seen there, while the grooves are cut into a near-black record and
    // would disappear if they did. Defaults to the accent, which is what
    // the dark variant passes.
    property color glowColor: root.accent
    property bool playing: true
    property bool active: true

    readonly property real radius: Math.min(width, height) / 2

    // Which of the two Images is showing. The other is loading the next
    // cover; they swap when it is ready, so a track change never shows a gap.
    property bool useA: true

    onArtUrlChanged: {
        if (root.artUrl === "") {
            // Straight back to the grooves. Keeping the last track's cover
            // under a new title is worse than showing no cover at all.
            imgA.source = "";
            imgB.source = "";
            return;
        }
        if (root.useA) imgB.source = root.artUrl;
        else imgA.source = root.artUrl;
    }

    // The slide. A skip brings the sleeve in from the side you pressed; the
    // words and the wave's swell ride the same gesture, so the whole thing
    // is one movement.
    property real offsetX: 0
    function skipFrom(dir) {
        slideAnim.stop();
        root.offsetX = dir * root.radius * 2.4;
        slideAnim.restart();
    }
    NumberAnimation {
        id: slideAnim
        target: root
        property: "offsetX"
        to: 0
        duration: 420
        easing.type: Easing.OutCubic
    }

    // The spin, and the one thing that happens when it stops: it settles on
    // a whole turn instead of freezing wherever it happened to be.
    property real spin: 0
    property real spinSpeed: 0

    Timer {
        interval: 33
        running: root.active
        repeat: true
        onTriggered: {
            root.spinSpeed += ((root.playing ? 0.62 : 0) - root.spinSpeed) * 0.05;
            root.spin += root.spinSpeed;
            if (!root.playing && root.spinSpeed < 0.07) {
                const target = Math.round(root.spin / 360) * 360;
                root.spin += (target - root.spin) * 0.06;
            }
        }
    }

    // The glow, drawn rather than blurred: a radial gradient behind the disc
    // costs one GPU pass, where a MultiEffect shadow on a moving item is
    // re-rendered every frame it moves. Same reasoning as AuroraBackground.
    Shape {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.offsetX
        width: root.radius * 3
        height: width
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: root.radius * 1.5
                centerY: root.radius * 1.5
                centerRadius: root.radius * 1.5
                focalX: root.radius * 1.5
                focalY: root.radius * 1.5
                GradientStop { position: 0.0; color: Qt.rgba(root.glowColor.r, root.glowColor.g, root.glowColor.b, 0.55) }
                GradientStop { position: 0.34; color: Qt.rgba(root.glowColor.r, root.glowColor.g, root.glowColor.b, 0.34) }
                GradientStop { position: 0.68; color: Qt.rgba(root.glowColor.r, root.glowColor.g, root.glowColor.b, 0.08) }
                GradientStop { position: 1.0; color: Qt.rgba(root.glowColor.r, root.glowColor.g, root.glowColor.b, 0.0) }
            }
            PathAngleArc {
                centerX: root.radius * 1.5
                centerY: root.radius * 1.5
                radiusX: root.radius * 1.5
                radiusY: root.radius * 1.5
                startAngle: 0
                sweepAngle: 360
            }
        }
    }

    // `clip: true` would NOT do this job: it clips to a bounding RECTANGLE,
    // so a square cover inside a round plate keeps its corners. The mask is
    // the arrangement Music.qml already uses for the same reason - an
    // invisible rounded Rectangle rendered to a layer, used as a maskSource.
    Rectangle {
        id: discMask
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.offsetX
        width: root.radius * 2
        height: width
        radius: width / 2
        visible: false
        layer.enabled: true
    }

    Item {
        id: disc
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.offsetX
        width: root.radius * 2
        height: width

        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: discMask
        }

        Rectangle {
            anchors.fill: parent
            color: "#07080b"
        }

        // The grooves. Under the art at all times, which is what makes
        // "still loading" and "there is no cover" the same picture.
        Item {
            anchors.fill: parent
            rotation: root.spin

            Repeater {
                model: 26
                delegate: Rectangle {
                    required property int index
                    anchors.centerIn: parent
                    width: parent.width * ((index + 1) / 26)
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: index % 4 === 0 ? 2.4 : 1
                    border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22)
                }
            }
        }

        Image {
            id: imgA
            anchors.fill: parent
            rotation: root.spin
            opacity: root.useA && status === Image.Ready ? 1 : 0
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            sourceSize.width: Math.round(root.radius * 2)
            sourceSize.height: Math.round(root.radius * 2)
            Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.InOutQuad } }
            // Ready means it is safe to show: flip to this one and let the
            // Behaviors cross the two over.
            onStatusChanged: {
                if (status === Image.Ready && source.toString() === root.artUrl) root.useA = true;
                // A cover that 404s must not leave the LAST track's art on the
                // record under a new title. Clearing both sources drops it
                // back to the grooves, which is the same picture as "this
                // track has no cover" - one path, as the header claims.
                else if (status === Image.Error) { imgA.source = ""; imgB.source = ""; }
            }
        }

        Image {
            id: imgB
            anchors.fill: parent
            rotation: root.spin
            opacity: !root.useA && status === Image.Ready ? 1 : 0
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            sourceSize.width: Math.round(root.radius * 2)
            sourceSize.height: Math.round(root.radius * 2)
            Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.InOutQuad } }
            onStatusChanged: {
                if (status === Image.Ready && source.toString() === root.artUrl) root.useA = false;
                else if (status === Image.Error) { imgA.source = ""; imgB.source = ""; }
            }
        }

        // The shine, and it deliberately does NOT turn with the record. A
        // highlight that rotates with the art reads as a mark on the sleeve;
        // one that stays put reads as light in the room.
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.20) }
                GradientStop { position: 0.38; color: Qt.rgba(1, 1, 1, 0.05) }
                GradientStop { position: 0.62; color: "transparent" }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: 1.5
            border.color: Qt.rgba(1, 0.98, 0.95, 0.14)
        }
    }

    // The spindle. Without it a circular cover is a circular cover, not a
    // record. Outside the mask, so its ring is never softened by it.
    Rectangle {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.offsetX
        width: root.radius * 0.17
        height: width
        radius: width / 2
        color: Qt.rgba(0, 0, 0, 0.85)
        border.width: 2
        border.color: Qt.rgba(1, 0.98, 0.95, 0.35)
    }

    TransportGlyph {
        id: glyph
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.offsetX
        tint: root.accent
        unit: root.radius * 0.22
    }

    function pulse(which) { glyph.play(which); }
}
