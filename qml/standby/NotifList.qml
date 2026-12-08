import QtQuick
import QtQuick.Layouts
import "../notification"

// The notification centre's live list, drawn as toast plates.
//
// Not a new design: this is the plate the toasts and the centre already use -
// @sheetBg@ behind a 1px @glassBorder@, with BeamWire down the left edge and
// NotificationRow doing the text. Reusing NotificationRow rather than
// re-laying the fields out is what keeps the awkward cases working for free:
// a notification with no summary, KDE Connect's double-escaped markup, an
// icon that does not resolve.
//
// No life bar. On a toast that bar is how long is left before it leaves; here
// nothing is expiring, and a draining bar under a three-hour-old entry would
// be a lie.
ColumnLayout {
    id: root

    property color accent: "@uiAccent@"
    // The session's NotificationServer, handed down from shell.qml.
    property var server: null
    // Gated like every other repeating thing in the column. Without it the
    // 33ms wave timer inside each plate's BeamWire runs for the life of the
    // shell as soon as one notification exists - `root.visible` is this
    // LAYOUT's visibility, and a hidden PanelWindow does not clear it.
    property bool active: true
    property real uiScale: 1.15

    // The uid of whatever just arrived, so the plate that IS it can come
    // in gently rather than appearing between two frames. See the
    // delegate: with a JS array as the model every delegate is rebuilt
    // whenever anything arrives, so the animation has to be keyed on
    // identity - otherwise the whole column replays it together.
    property string arrivedUid: ""

    readonly property var items: root.server ? root.server.notifications : []
    readonly property int total: root.items.length

    // How much room the card gave us. The card is the elastic one in the
    // column, so this changes as the others grow.
    property real available: 0

    // The plates SHARE the card rather than each taking a fixed slice of it.
    //
    // A fixed height made the count a floor division, so a card with room
    // for 1.9 plates showed ONE and left half a card of nothing under it.
    // Now a minimum decides how many fit and they stretch to use what is
    // actually there: the card is always full, and the arithmetic still
    // cannot put half a plate at the cut.
    //
    // The cap is the other end of the same problem - one notification in a
    // tall card should not become a poster.
    readonly property real minPlate: Math.round(58 * root.uiScale)
    readonly property real maxPlate: Math.round(88 * root.uiScale)
    readonly property real gap: 10

    readonly property int fits:
        Math.max(1, Math.floor((root.available + root.gap) / (root.minPlate + root.gap)))
    readonly property int shown: Math.min(root.fits, root.items.length)

    readonly property real plateHeight: {
        if (root.shown <= 0) return root.minPlate;
        const share = (root.available - root.gap * (root.shown - 1)) / root.shown;
        return Math.max(root.minPlate, Math.min(root.maxPlate, share));
    }

    spacing: root.gap

    Repeater {
        model: root.items.slice(0, root.shown)

        delegate: Rectangle {
            id: plate
            required property var modelData

            Layout.fillWidth: true
            Layout.preferredHeight: root.plateHeight

            radius: 16
            color: "@sheetBg@"
            border.width: 1
            border.color: "@glassBorder@"
            clip: true

            // The arrival, and the whole reason toasts are suppressed while
            // this screen is up (see ControlPanel.onPosted). A toast flies in
            // from off-screen right in 170ms and overshoots - it is built to
            // interrupt. Here the same notification fades up over most of a
            // second and settles two pixels, because nothing on this screen
            // should be able to make you look away from it.
            property real arriveShift: 0
            transform: Translate { y: plate.arriveShift }

            ParallelAnimation {
                id: arriveAnim
                NumberAnimation {
                    target: plate; property: "opacity"
                    from: 0; to: 1; duration: 900; easing.type: Easing.InOutQuad
                }
                NumberAnimation {
                    target: plate; property: "arriveShift"
                    from: -10; to: 0; duration: 760; easing.type: Easing.OutCubic
                }
            }

            Component.onCompleted: {
                if (plate.modelData && plate.modelData.uid === root.arrivedUid)
                    arriveAnim.start();
            }

            BeamWire {
                id: wire
                width: 24 * root.uiScale
                // The plate's full height, with the wave tapering onto its
                // centreline at both ends so it stays inside the rounded
                // corners - see BeamWire.qml, which documents why the taper
                // is there rather than an inset.
                height: parent.height
                endRamp: plate.radius
                uiScale: root.uiScale
                wireColor: root.accent
                active: root.active
                reveal: 1
            }

            NotificationRow {
                anchors {
                    left: wire.right
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    leftMargin: 6 * root.uiScale
                    rightMargin: 14 * root.uiScale
                }
                uiScale: root.uiScale
                item: plate.modelData
                showApp: true
                showIcon: true
                expanded: false
            }
        }
    }
}
