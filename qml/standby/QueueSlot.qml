import QtQuick

// One track in the queue strip: a title and an artist, aligned toward the
// record in the middle. Three of these, and the only differences between them
// are which entry they hold, which way they lean and whether they are the one
// playing.
//
// A null entry draws nothing and takes no space in the eye - it fades out
// rather than vanishing, because the forward slot acquires and loses its
// track as you move along the sequence (see QueueStrip.qml for why it is
// empty most of the time).
Item {
    id: root

    // One of TrackHistory's entries, or null.
    property var entry: null

    // -1 leans right (the slot on the left, reading toward the record), 0
    // centres, 1 leans left.
    property int lean: 0

    // The one playing. Wears the album stop and the heavier weight; the
    // neighbours are muted, because a strip with three equal voices has no
    // centre and the whole point is to show where you are in it.
    property bool emphasis: false

    property color accent: "@uiAccent@"

    readonly property string title: root.entry ? (root.entry.title || "") : ""
    readonly property string artist: root.entry ? (root.entry.artist || "") : ""

    implicitHeight: body.implicitHeight

    opacity: root.entry ? (root.emphasis ? 1 : 0.58) : 0
    Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.InOutQuad } }

    readonly property int hAlign:
        root.lean < 0 ? Text.AlignRight
                      : root.lean > 0 ? Text.AlignLeft : Text.AlignHCenter

    Column {
        id: body
        width: parent.width
        spacing: 4

        Text {
            width: parent.width
            horizontalAlignment: root.hAlign
            text: root.title
            color: root.emphasis ? root.accent : "@clockColor@"
            font.family: "Inter"
            font.pixelSize: root.emphasis ? 22 : 18
            font.weight: root.emphasis ? Font.ExtraBold : Font.DemiBold
            // One line, always. Two tracks' worth of wrapping either side of
            // the record is a paragraph, not a strip.
            maximumLineCount: 1
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }

        Text {
            width: parent.width
            horizontalAlignment: root.hAlign
            visible: root.artist !== ""
            text: root.artist
            color: "@mutedColor@"
            font.family: "Inter"
            font.pixelSize: 14
            font.weight: Font.DemiBold
            maximumLineCount: 1
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }
    }
}
