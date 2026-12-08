import QtQuick
import QtQuick.Layouts

// The one card shape the standby column is made of, and it is the desktop's
// own: @cardBg@ at radius 40 behind a 2px @cardBorder@, exactly what
// Clock.qml and Calendar.qml draw. Nothing here is tinted by the music -
// the plate stays black so the ink's contrast never depends on which record
// is playing.
//
// What the music does colour is `accent`, which the column hands down one
// stop per card (see Standby.qml): the heading, and whatever the card's own
// contents choose to paint with it. Four flat black plates whose ink walks
// down the palette, rather than four coloured plates.
Item {
    id: root

    // This card's stop of the swept palette.
    property color accent: "@uiAccent@"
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
        color: "@cardBg@"
        border.width: 2
        border.color: "@cardBorder@"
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
