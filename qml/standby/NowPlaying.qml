import QtQuick
import QtQuick.Layouts
import "../common"

// What is playing, under the sleeve: title, artist, album, and how far
// through it is.
ColumnLayout {
    id: root

    property color accent: "@uiAccent@"
    property var player: null
    property bool remote: false
    property real position: 0
    // The cover's colours, for the braid. Shuffled rather than the
    // ramp: the strands want four distinguishable colours, not four
    // steps of one.
    property var strands: []
    property bool playing: false
    property real uiScale: 1

    readonly property string title: root.player ? (root.player.trackTitle || "") : ""
    readonly property string artist: root.player ? (root.player.trackArtist || "") : ""
    readonly property string album: root.player ? (root.player.trackAlbum || "") : ""
    readonly property real length: root.player ? root.player.length : 0

    // A stream has no length to be a fraction of. A bar that can never fill
    // is worse than no bar, so it goes and a LIVE chip takes its place.
    readonly property bool live: root.length <= 0

    // The title steps down a size rather than wrapping to three lines. Two
    // lines of 54px is already most of the stage.
    readonly property int titleSize:
        root.title.length > 52 ? 34 : root.title.length > 28 ? 42 : 54

    function clock(sec) {
        if (!sec || sec < 0 || !isFinite(sec)) return "0:00";
        const total = Math.floor(sec);
        const m = Math.floor(total / 60);
        const s = total % 60;
        return m + ":" + (s < 10 ? "0" + s : s);
    }

    spacing: 0

    Text {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: root.title
        color: "@clockColor@"
        font.family: "Inter"
        font.pixelSize: root.titleSize
        font.weight: Font.ExtraBold
        font.letterSpacing: -1.4
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        textFormat: Text.PlainText
        Behavior on font.pixelSize { NumberAnimation { duration: 220; easing.type: Easing.OutQuad } }
    }

    // Missing fields are REMOVED, never filled with "Unknown". A local file
    // with no tags should look like a short record, not a broken one.
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 10
        visible: root.artist !== ""
        spacing: 12

        Item { Layout.fillWidth: true }

        Text {
            text: root.artist
            color: root.accent
            font.family: "Inter"
            font.pixelSize: 25
            font.weight: Font.Bold
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }

        // The phone marker. kdeconnect hands over the metadata and the
        // controls but not one sample of the audio, and every surface that
        // draws the stand-in spectrum also says so.
        RowLayout {
            visible: root.remote
            spacing: 7

            RemoteBadge {
                tint: "@mutedColor@"
                glyphHeight: 17
            }

            Text {
                text: "phone"
                color: "@mutedColor@"
                font.family: "Inter"
                font.pixelSize: 14
                font.weight: Font.DemiBold
            }
        }

        Item { Layout.fillWidth: true }
    }

    Text {
        Layout.fillWidth: true
        Layout.topMargin: 5
        horizontalAlignment: Text.AlignHCenter
        visible: root.album !== ""
        text: root.album
        color: "@mutedColor@"
        font.family: "Inter"
        font.pixelSize: 16
        font.weight: Font.DemiBold
        font.letterSpacing: 0.3
        elide: Text.ElideRight
        textFormat: Text.PlainText
    }

    Item {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 16
        visible: root.live
        implicitWidth: liveText.implicitWidth + 28
        implicitHeight: liveText.implicitHeight + 10

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: "transparent"
            border.width: 2
            border.color: "@dividerColor@"
        }

        Text {
            id: liveText
            anchors.centerIn: parent
            text: "LIVE"
            color: "@mutedColor@"
            font.family: "Inter"
            font.pixelSize: 13
            font.weight: Font.ExtraBold
            font.letterSpacing: 2
        }
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 28
        Layout.preferredWidth: 660
        visible: !root.live
        spacing: 16

        Text {
            Layout.preferredWidth: 48
            text: root.clock(root.position)
            color: "@mutedColor@"
            font.family: "Inter"
            font.pixelSize: 15
            font.weight: Font.Bold
        }

        // The music card's braid, not a filled bar: four strands in the
        // cover's own colours growing to the playhead. Same component, so
        // the two surfaces cannot disagree about what progress looks like.
        BraidProgress {
            Layout.fillWidth: true
            Layout.preferredHeight: 34 * root.uiScale

            progress: root.length > 0
                      ? Math.max(0, Math.min(1, root.position / root.length))
                      : 0
            strands: root.strands
            fallback: root.accent
            running: root.playing
            uiScale: root.uiScale
        }

        Text {
            Layout.preferredWidth: 48
            horizontalAlignment: Text.AlignRight
            text: "-" + root.clock(Math.max(0, root.length - root.position))
            color: "@mutedColor@"
            font.family: "Inter"
            font.pixelSize: 15
            font.weight: Font.Bold
        }
    }
}
