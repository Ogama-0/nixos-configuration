import QtQuick

// The session's record of WHAT HAS PLAYED, in order, with a cursor on the
// track playing now. One of these in shell.qml, beside the MprisModel whose
// choice it follows.
//
// WHY THIS EXISTS AND WHY IT IS NOT AN MPRIS QUEUE
//
// It is called a queue on screen, and it is not one. MPRIS has a TrackList
// interface that would give a real queue, and nothing here can reach it:
//
//   - quickshell exposes no TrackList API at all (check the qmltypes:
//     MprisPlayer has next/previous/metadata and no tracklist of any kind)
//   - deezer_tui, the player this desktop actually runs, publishes
//     `HasTrackList: false` anyway, and no `xesam:trackNumber` either
//   - shuffle is usually on, so even album order would be the wrong answer
//
// So the UPCOMING track is genuinely unknowable, and inventing one - from
// album order, from a catalogue lookup - would be a confident lie on a
// surface whose whole job is to be glanceable.
//
// What IS knowable is the sequence this shell has watched go past. That makes
// the backward side always true, and the forward side true in exactly one
// case: you pressed Left, so the track you came from is now, really, next.
// The strip fills in forward only then, and never draws a slot it cannot
// fill (qml/standby/QueueStrip.qml).
//
// Costs nothing: no subprocess, no timer, no network. It is property changes
// on a player object something else already owns, which is why it is NOT
// gated on the standby screen being up - it has to have been listening long
// before that screen appears, or there would be no history to show.
Item {
    id: root

    // The session's chosen player, from MprisModel.
    property var player: null

    // { key, title, artist, album } oldest first, and `cursor` is the index
    // of the one playing. Both are plain JS values rather than a ListModel:
    // the consumer is a Repeater over at most five of them.
    property var entries: []
    property int cursor: -1

    // A sliding window. Nobody scrolls this and nobody remembers an album
    // ago, but an all-night playlist would otherwise grow an array forever.
    readonly property int capacity: 24

    readonly property var current:
        root.cursor >= 0 && root.cursor < root.entries.length
            ? root.entries[root.cursor] : null

    // What the strip draws either side. Null rather than an empty object, so
    // "there is no next" is one test at the call site.
    function at(offset) {
        const i = root.cursor + offset;
        return i >= 0 && i < root.entries.length ? root.entries[i] : null;
    }

    readonly property int behind: root.cursor < 0 ? 0 : root.cursor
    readonly property int ahead:
        root.cursor < 0 ? 0 : root.entries.length - 1 - root.cursor

    // -- identity ---------------------------------------------------------
    //
    // `mpris:trackid` when the player publishes one (deezer_tui does), because
    // it is the only field that distinguishes two different recordings with
    // the same title - and a playlist with a track twice on it from a track
    // that simply has not changed.
    //
    // The title triple is the fallback, and it is a real one: a local file
    // with no trackid has to land SOMEWHERE in the sequence rather than being
    // re-appended on every metadata refresh.
    function keyOf(p) {
        if (!p) return "";
        const id = p.metadata ? (p.metadata["mpris:trackid"] || "") : "";
        if (id) return "id:" + id;
        const title = p.trackTitle || "";
        const artist = p.trackArtist || "";
        const album = p.trackAlbum || "";
        if (title === "" && artist === "" && album === "") return "";
        return "meta:" + title + " " + artist + " " + album;
    }

    readonly property string trackKey: root.keyOf(root.player)

    // The player itself, not the track. A phone's queue and Deezer's are not
    // one sequence, and splicing them together would put a track you heard on
    // the sofa behind the one on the desk.
    readonly property string busName: root.player ? root.player.dbusName : ""

    onBusNameChanged: {
        root.entries = [];
        root.cursor = -1;
        // trackKey has not necessarily changed with the bus name (two players
        // can be on the same track), so the note below would not re-fire and
        // the sequence would stay empty until the next skip.
        root.note(root.trackKey);
    }

    onTrackKeyChanged: root.note(root.trackKey)

    // What the player is currently announcing, as the sequence sees it.
    function note(key) {
        if (!root.player) return;
        root.record(key,
                    root.player.trackTitle || "",
                    root.player.trackArtist || "",
                    root.player.trackAlbum || "");
    }

    // The whole decision, taking plain strings rather than reading the player
    // back out of scope - which is the only way a fixture can drive a sequence
    // without sitting through an album (tests/laserbar/standby.qml does
    // exactly that). MprisModel.noteBus is split for the same reason.
    function record(key, title, artist, album) {
        if (key === "") return;

        const list = root.entries.slice();

        // Already there, either side of us: a move along a sequence we have
        // seen, not a new track. Forward first - it is the ordinary case,
        // every track that simply ends.
        if (root.cursor + 1 < list.length && list[root.cursor + 1].key === key) {
            root.cursor = root.cursor + 1;
            return;
        }
        if (root.cursor - 1 >= 0 && list[root.cursor - 1].key === key) {
            root.cursor = root.cursor - 1;
            return;
        }
        // The same track again - loop-one, or a seek back to zero that the
        // player re-announced. Not a move.
        if (root.cursor >= 0 && list[root.cursor] && list[root.cursor].key === key)
            return;

        // Anything else is a jump: a new playlist, a search, a double skip.
        // Whatever was ahead of the cursor is no longer what comes next, and a
        // stale "next" is worse than no next at all - so it goes.
        list.length = root.cursor + 1;
        list.push({ key: key, title: title, artist: artist, album: album });

        // Trim from the front, and move the cursor with it: an index into an
        // array that has just lost its head is off by however much it lost.
        const drop = Math.max(0, list.length - root.capacity);
        root.entries = drop > 0 ? list.slice(drop) : list;
        root.cursor = root.entries.length - 1;
    }
}
