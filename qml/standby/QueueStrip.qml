import QtQuick

// Where you are in the session's run of tracks: what came before, what is
// playing, and - when it is actually known - what comes next.
//
// THE FORWARD SIDE IS USUALLY EMPTY, AND THAT IS THE DESIGN
//
// There is no queue to read. qml/common/TrackHistory.qml says why at length:
// no TrackList on the bus, none in quickshell, no track number, shuffle on.
// So this draws the sequence it has watched, and the slot to the right of
// `now` holds a track only when one genuinely IS next - which happens when
// you have pressed Left and the thing you came from is ahead of you again.
//
// A permanently dimmed "up next --" placeholder was the other candidate and
// is the one thing this must not be: the standby screen removes empty cards
// rather than emptying them (docs/standby-screen.md), and a slot that is
// blank nine times out of ten teaches you to stop reading it.
//
// With nothing either side the whole strip is gone, because one track with no
// neighbours is not a sequence - it is the thing already written across the
// bottom of the screen in 54px.
Item {
    id: root

    // qml/common/TrackHistory.qml, handed down through Standby.
    property var history: null

    // This strip's stop of the swept palette, already corrected for the
    // ground it is read on (Standby.inkStops). Only the current track wears
    // it; the neighbours stay the palette's own ink.
    property color accent: "@uiAccent@"
    property real uiScale: 1

    readonly property var nowEntry: root.history ? root.history.current : null
    readonly property var prevEntry: root.history ? root.history.at(-1) : null
    readonly property var nextEntry: root.history ? root.history.at(1) : null

    // Opacity rather than `visible`, so a sequence that acquires its second
    // track while the screen is up arrives as a fade instead of appearing
    // between two frames - movement in response to an event is the one thing
    // this surface rations.
    readonly property bool populated:
        root.nowEntry !== null
        && (root.prevEntry !== null || root.nextEntry !== null)

    opacity: root.populated ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 520; easing.type: Easing.InOutQuad } }

    implicitHeight: 78 * root.uiScale

    // Three equal columns: the filmstrip reading. The side slots are not
    // narrower than the centre - what marks the centre is weight and colour,
    // because a narrower slot would elide a neighbour's title harder than the
    // one you can already read in full underneath the sleeve.
    //
    // Explicit x arithmetic rather than a Row: this item carries a Translate
    // on every skip (see Standby.qml), and positioners are forbidden for
    // anything that animates - docs/adding-a-bar-widget.md rule 5.
    readonly property real slotW: root.width / 3
    readonly property real inset: 22 * root.uiScale

    QueueSlot {
        x: 0
        width: root.slotW - root.inset
        entry: root.prevEntry
        lean: -1
        accent: root.accent
    }

    QueueSlot {
        x: root.slotW
        width: root.slotW
        entry: root.nowEntry
        lean: 0
        emphasis: true
        accent: root.accent
    }

    QueueSlot {
        x: root.slotW * 2 + root.inset
        width: root.slotW - root.inset
        entry: root.nextEntry
        lean: 1
        accent: root.accent
    }

    // -- the position track -----------------------------------------------
    //
    // One mark per track the session has seen, the current one filled and
    // wide. It is the only part of the strip that says how FAR in you are,
    // which is the question the three slots cannot answer - and it is what
    // keeps the strip meaningful on the ordinary run where the forward slot
    // is empty, because a growing line of marks behind you is itself the
    // shape of an evening.
    //
    // Windowed, not scaled: the history's capacity is 24, and 24 marks across
    // a third of the screen is a dotted line. Eleven, centred on the cursor,
    // so the marks keep their spacing and the window slides under them.
    readonly property int windowSize: 11

    readonly property int total: root.history ? root.history.entries.length : 0
    readonly property int cursor: root.history ? root.history.cursor : -1

    // AN INT MODEL, NOT AN ARRAY OF FLAGS, and that is the difference between
    // a mark that travels and one that teleports.
    //
    // With a JS array as a Repeater's model every delegate is destroyed and
    // rebuilt whenever anything in it changes - the trap NotificationToasts.qml
    // documents - so the Behaviors below would have had nothing to animate
    // FROM on a track change: the old delegates would be gone and the new ones
    // would arrive already at their final width. An int model only adds and
    // removes at the tail, so the eleven marks live for the whole screen and
    // which of them is lit is an ordinary binding on `index`.
    readonly property int markCount:
        root.total < 2 ? 0 : Math.min(root.total, root.windowSize)

    readonly property int windowFrom: {
        if (root.markCount === 0) return 0;
        const from = root.cursor - Math.floor(root.windowSize / 2);
        return Math.max(0, Math.min(from, root.total - root.windowSize));
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 58 * root.uiScale
        spacing: 7 * root.uiScale

        Repeater {
            model: root.markCount

            Rectangle {
                required property int index

                readonly property bool here: root.windowFrom + index === root.cursor

                width: (here ? 16 : 4) * root.uiScale
                height: 4 * root.uiScale
                radius: height / 2

                // The album stop at both ends, faded rather than swapped for
                // @dividerColor@. That token is #22base03 - on the dark
                // aurora it is a faint grey mark, and on the light one it is
                // a faint grey mark over cream, which is nothing at all: the
                // unlit marks simply vanished and the track read as one dash
                // floating in space. The accent is already polarity-corrected
                // (Standby.inkStops), so taking it down in alpha is legible
                // in both variants without a second token to keep in step.
                color: root.accent
                opacity: here ? 1 : 0.26

                // The mark travelling rather than two marks swapping shape is
                // what makes a track change read as movement along a line.
                Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 320 } }
            }
        }
    }
}
