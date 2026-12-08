import QtQuick
import QtQuick.Shapes

// The one confirmation a screen with no buttons can give: a glyph on the
// sleeve, scaling up and fading, when a transport key is pressed.
//
// Built the way PanelIcon.qml is, and for the reason that file documents: a
// ShapePath whose path data changes after load draws wrongly or not at all.
// `glyph` changes every time you press a different key, so the Shape is
// torn down and rebuilt by a Loader instead - every Shape here has constant
// data for its whole life.
Item {
    id: root

    // "play" | "pause" | "next" | "prev"
    property string glyph: ""
    property color tint: "@uiAccent@"
    // The animation drives these; see play() below.
    property real unit: 40

    signal finished()

    visible: opacity > 0.01
    opacity: 0

    function play(which) {
        root.glyph = which;
        anim.restart();
    }

    SequentialAnimation {
        id: anim
        ParallelAnimation {
            NumberAnimation { target: root; property: "opacity"; from: 0.92; to: 0; duration: 620; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "scale"; from: 0.86; to: 1.28; duration: 620; easing.type: Easing.OutCubic }
        }
        ScriptAction { script: root.finished() }
    }

    // A disc behind the glyph, so it reads over album art of any brightness.
    Rectangle {
        anchors.centerIn: parent
        width: root.unit * 3
        height: width
        radius: width / 2
        color: Qt.rgba(0, 0, 0, 0.72)
        opacity: 0.5
    }

    Loader {
        anchors.centerIn: parent
        active: root.glyph !== ""
        sourceComponent: root.glyph === "pause" ? pauseGlyph
                       : root.glyph === "play" ? playGlyph
                       : root.glyph === "next" ? nextGlyph
                       : prevGlyph
    }

    Component {
        id: pauseGlyph
        Row {
            spacing: root.unit * 0.38
            Rectangle { width: root.unit * 0.34; height: root.unit * 1.6; radius: 2; color: root.tint }
            Rectangle { width: root.unit * 0.34; height: root.unit * 1.6; radius: 2; color: root.tint }
        }
    }

    Component {
        id: playGlyph
        Shape {
            width: root.unit * 1.4
            height: root.unit * 1.6
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: root.tint
                strokeColor: "transparent"
                startX: 0; startY: 0
                PathLine { x: root.unit * 1.3; y: root.unit * 0.8 }
                PathLine { x: 0; y: root.unit * 1.6 }
                PathLine { x: 0; y: 0 }
            }
        }
    }

    Component {
        id: nextGlyph
        Shape {
            width: root.unit * 1.9
            height: root.unit * 1.6
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: root.tint
                strokeColor: "transparent"
                startX: 0; startY: 0
                PathLine { x: root.unit * 0.85; y: root.unit * 0.8 }
                PathLine { x: 0; y: root.unit * 1.6 }
                PathLine { x: 0; y: 0 }
            }
            ShapePath {
                fillColor: root.tint
                strokeColor: "transparent"
                startX: root.unit * 0.7; startY: 0
                PathLine { x: root.unit * 1.55; y: root.unit * 0.8 }
                PathLine { x: root.unit * 0.7; y: root.unit * 1.6 }
                PathLine { x: root.unit * 0.7; y: 0 }
            }
            ShapePath {
                fillColor: root.tint
                strokeColor: "transparent"
                startX: root.unit * 1.62; startY: 0
                PathLine { x: root.unit * 1.9; y: 0 }
                PathLine { x: root.unit * 1.9; y: root.unit * 1.6 }
                PathLine { x: root.unit * 1.62; y: root.unit * 1.6 }
                PathLine { x: root.unit * 1.62; y: 0 }
            }
        }
    }

    Component {
        id: prevGlyph
        Shape {
            width: root.unit * 1.9
            height: root.unit * 1.6
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: root.tint
                strokeColor: "transparent"
                startX: root.unit * 1.9; startY: 0
                PathLine { x: root.unit * 1.05; y: root.unit * 0.8 }
                PathLine { x: root.unit * 1.9; y: root.unit * 1.6 }
                PathLine { x: root.unit * 1.9; y: 0 }
            }
            ShapePath {
                fillColor: root.tint
                strokeColor: "transparent"
                startX: root.unit * 1.2; startY: 0
                PathLine { x: root.unit * 0.35; y: root.unit * 0.8 }
                PathLine { x: root.unit * 1.2; y: root.unit * 1.6 }
                PathLine { x: root.unit * 1.2; y: 0 }
            }
            ShapePath {
                fillColor: root.tint
                strokeColor: "transparent"
                startX: 0; startY: 0
                PathLine { x: root.unit * 0.28; y: 0 }
                PathLine { x: root.unit * 0.28; y: root.unit * 1.6 }
                PathLine { x: 0; y: root.unit * 1.6 }
                PathLine { x: 0; y: 0 }
            }
        }
    }
}
