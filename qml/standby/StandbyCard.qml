import QtQuick
import QtQuick.Layouts

// The one card shape the standby column is made of, and it is the desktop's
// own: @cardBg@ at radius 40 behind a 2px @cardBorder@, exactly what
// Clock.qml and Calendar.qml draw. Nothing here is tinted by the music -
// the plate stays the palette's own ground so the ink's contrast never
// depends on which record is playing.
//
// What the music does colour is `accent`, which the column hands down one
// stop per card (see Standby.qml): the heading, and whatever the card's own
// contents choose to paint with it. Four flat plates whose ink walks down
// the palette, rather than four coloured plates.
Item {
    id: root

    // This card's stop of the swept palette - handed down already corrected
    // for the ground it will be read on (see Standby.qml's inkStops).
    property color accent: "@uiAccent@"

    // Which way up the desktop is, from @themeIsLight@.
    //
    // The plate is the same token in both variants; what is not the same is
    // the ground under it. On the dark one @cardBg@ is 70% black over a
    // near-black aurora and the card is a plate. On the light one it is 70%
    // cream over a PALE album ground, which lets the album's tint straight
    // through it - four tinted rectangles with a hairline round them rather
    // than four cards. So light gets more of the plate and a firmer edge.
    readonly property bool light: @themeIsLight@
    readonly property color plateBase: "@cardBg@"
    readonly property color edgeBase: "@cardBorder@"
    // Empty hides the heading row entirely rather than leaving its margin.
    property string heading: ""
    // The real total, when the card is showing fewer rows than exist. Shown
    // beside the heading so a list that does not fit still tells the truth.
    property string countLabel: ""
    property real padding: 18

    default property alias content: body.data
    property alias spacing: body.spacing

    implicitHeight: body.implicitHeight + root.padding * 2
                    + (headingRow.visible ? headingRow.height + 11 : 0)

    Rectangle {
        anchors.fill: parent
        radius: 40
        color: root.light ? Qt.rgba(root.plateBase.r, root.plateBase.g,
                                    root.plateBase.b, 0.93)
                          : root.plateBase
        border.width: 2
        border.color: root.light ? Qt.rgba(root.edgeBase.r, root.edgeBase.g,
                                           root.edgeBase.b, 0.42)
                                 : root.edgeBase
    }

    RowLayout {
        id: headingRow
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            leftMargin: root.padding + 4
            rightMargin: root.padding + 4
            topMargin: root.padding
        }
        visible: root.heading !== ""
        spacing: 8

        Text {
            text: root.heading
            color: root.accent
            font.family: "Inter"
            font.pixelSize: 11
            font.weight: Font.ExtraBold
            font.letterSpacing: 2.2
            font.capitalization: Font.AllUppercase
        }

        Item { Layout.fillWidth: true }

        Text {
            visible: root.countLabel !== ""
            text: root.countLabel
            color: "@mutedColor@"
            font.family: "Inter"
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }
    }

    ColumnLayout {
        id: body
        spacing: 10
        // A backstop, not the fix: the lists size themselves off this item
        // so they cannot overflow it in the first place. If one ever does
        // again, it gets cut off at the card edge instead of being drawn
        // over the card below.
        clip: true
        anchors {
            left: parent.left
            right: parent.right
            top: headingRow.visible ? headingRow.bottom : parent.top
            bottom: parent.bottom
            leftMargin: root.padding + 4
            rightMargin: root.padding + 4
            topMargin: headingRow.visible ? 11 : root.padding
            bottomMargin: root.padding
        }
    }
}
