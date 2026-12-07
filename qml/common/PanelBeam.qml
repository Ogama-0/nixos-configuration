import QtQuick

// A zone divider: a hairline that fades out at both ends, so the panel reads
// as one sheet ruled into regions rather than a tray of cards.
//
// It is the accent, not a neutral grey, so the rules read as part of the
// panel's own colour rather than as borrowed furniture. Carried at low alpha
// - a full-strength rule every 300px would compete with the content it is
// separating.
//
// This used to be the BAR's green, on the argument that the panel comes out
// of the laser and the laser is what divides it. The green now stops at the
// bar: everything the bar feeds takes @uiAccent@ instead. The name
// `beamColor` below is left alone because every caller reads it.
Rectangle {
    id: root

    property bool horizontal: false
    property real uiScale: 1

    // @uiAccent@ is opaque; the divider wants the same hue at a fraction of
    // it, and there is no translucent-accent token to reach for.
    readonly property color beamColor: {
        const c = Qt.color("@uiAccent@");
        return Qt.rgba(c.r, c.g, c.b, 0.30);
    }

    implicitWidth: horizontal ? parent.width : 1
    implicitHeight: horizontal ? 1 : parent.height

    gradient: Gradient {
        orientation: root.horizontal ? Gradient.Horizontal : Gradient.Vertical
        GradientStop { position: 0.0; color: "transparent" }
        GradientStop { position: 0.14; color: root.beamColor }
        GradientStop { position: 0.86; color: root.beamColor }
        GradientStop { position: 1.0; color: "transparent" }
    }
}
