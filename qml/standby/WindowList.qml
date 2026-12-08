import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Everything you left open: which workspace, which app, and what it is
// showing.
//
// TWO sources, each doing the thing it is good at. ToplevelManager - the
// compositor's own live list - says how many windows there are, because a
// count that waits on a subprocess is a card that disappears for fifteen
// seconds at a time. `swaymsg -t get_tree` fills the rows in, because the
// WORKSPACE a window sits on is not something the wayland toplevel protocol
// carries, and one tree query answers all four questions at once.
//
// It is deliberately a SNAPSHOT on a slow timer and not a live binding.
// Terminal titles follow the running command and a browser's follows the
// focused tab; bound live, this card would rewrite itself continuously on a
// screen whose whole job is to be still. Fifteen seconds is slow enough to
// read as static and fast enough that a window you opened before walking
// away is there when you come back.
ColumnLayout {
    id: root

    property color accent: "@uiAccent@"
    property bool active: true
    property real available: 0

    readonly property real rowHeight: 22
    readonly property real gap: 9

    // Four, and the card is sized for four. Past that the list stops
    // being something you read at a glance and becomes a window manager,
    // which the panel already is - the count beside the heading carries
    // the honest total.
    readonly property int maxRows: 4

    // What the CARD should ask the column for. Derived from the live
    // count and nothing else: ask it from `shown` instead and the card's
    // height depends on `fits`, which depends on the card's height.
    readonly property int wantRows:
        Math.min(root.maxRows, root.total + (root.total > root.maxRows ? 1 : 0))
    readonly property real wantHeight:
        root.wantRows * (root.rowHeight + root.gap) - root.gap

    // HOW MANY there are is live; WHAT THEY ARE CALLED is a snapshot.
    //
    // Those are two different kinds of fact and they were both on the timer,
    // which is what made this card disappear: the card is hidden when the
    // count is zero, the count came out of the last snapshot, and a snapshot
    // taken before the compositor had handed over its toplevel list left the
    // card hidden with windows plainly open behind it.
    //
    // A window opening or closing is a life event and there are a handful a
    // day - binding to it costs nothing. A title changes whenever you switch
    // browser tab or run a command, which is the thing that must NOT follow
    // the screen live.
    readonly property var live:
        ToplevelManager.toplevels ? ToplevelManager.toplevels.values : []
    readonly property int total: root.live.length

    property var rows: []

    // The COUNT stays bound whatever happens - that is what keeps the card
    // from disappearing - but the subprocess behind the rows does not. One
    // WindowList exists per output, so an ungated refresh here is a
    // `swaymsg -t get_tree` per screen every time any window opens or
    // closes, all day, whether or not this screen has ever been shown.
    onLiveChanged: if (root.active) root.refresh()

    // One row of arithmetic, same as the notification list: whole rows only,
    // and the last slot goes to "+N more" when there is an overflow to
    // announce.
    readonly property int fits:
        Math.max(0, Math.floor((root.available + root.gap) / (root.rowHeight + root.gap)))
    readonly property bool overflowing: root.total > root.shown
    readonly property int shown: {
        const room = Math.min(root.fits, root.maxRows);
        const trimmed = root.total > room ? Math.max(0, room - 1) : room;
        return Math.min(trimmed, root.rows.length);
    }

    spacing: root.gap

    // The DETAIL comes from sway's own tree, because the workspace a window
    // is on is not something the wayland toplevel protocol says. One query
    // gives app id, title, focus and workspace together, which is the whole
    // row; ToplevelManager stays as the live membership above, because a
    // count that waits for a subprocess is a card that disappears.
    function refresh() {
        treeProc.running = false;
        treeProc.running = true;
    }

    Process {
        id: treeProc
        command: ["@swaymsgBin@", "-t", "get_tree"]
        stdout: StdioCollector {
            onStreamFinished: root.adopt(this.text)
        }
    }

    function adopt(text) {
        const out = [];
        try {
            // Depth-first, carrying the workspace name down: a window's
            // workspace is its ancestor, not a field on the window.
            const walk = (node, ws) => {
                if (node.type === "workspace") ws = node.name || "";
                const isWindow = (node.app_id || node.window_properties)
                                 && node.type !== "workspace";
                if (isWindow) {
                    const appId = node.app_id
                        || (node.window_properties ? node.window_properties.class : "")
                        || "";
                    out.push({
                        appId: appId,
                        // A name a person recognises, not the reverse-DNS id.
                        // The desktop entry is the only thing that knows the
                        // difference between "org.pwmt.zathura" and "Zathura".
                        name: root.prettyName(appId),
                        title: node.name || "",
                        icon: root.iconFor(appId),
                        focused: node.focused === true,
                        workspace: ws
                    });
                }
                const kids = (node.nodes || []).concat(node.floating_nodes || []);
                for (const k of kids) walk(k, ws);
            };
            walk(JSON.parse(text), "");
        } catch (e) {
            // An unparseable tree leaves the last good list up rather than
            // emptying the card: a blank card is a worse lie than a stale one.
            return;
        }
        root.rows = root.interleave(out);
    }

    // Round-robin across apps, so the rows you can see are as many DIFFERENT
    // programs as possible.
    //
    // Sorting by focus alone put a second Alacritty above the only Discord,
    // and a list of four that is three terminals tells you less than a list
    // of four that is four applications. The focused window still leads -
    // its whole group does - and second copies queue up behind everyone's
    // first.
    function interleave(list) {
        const groups = [];
        const byApp = {};
        for (const w of list) {
            if (!byApp[w.appId]) {
                byApp[w.appId] = [];
                groups.push(byApp[w.appId]);
            }
            byApp[w.appId].push(w);
        }
        // The focused window's group goes first, and within a group the
        // focused one leads.
        for (const g of groups) g.sort((a, b) => (b.focused ? 1 : 0) - (a.focused ? 1 : 0));
        groups.sort((a, b) => (b[0].focused ? 1 : 0) - (a[0].focused ? 1 : 0));

        const out = [];
        for (let round = 0; out.length < list.length; round++) {
            let moved = false;
            for (const g of groups) {
                if (round < g.length) {
                    out.push(g[round]);
                    moved = true;
                }
            }
            if (!moved) break;
        }
        return out;
    }

    function entryFor(appId) {
        if (appId === "") return null;
        try {
            return DesktopEntries.heuristicLookup(appId);
        } catch (e) {
            return null;
        }
    }

    function prettyName(appId) {
        const e = root.entryFor(appId);
        if (e && e.name) return e.name;
        if (appId === "") return "Window";
        // Last segment of a reverse-DNS id, capitalised: "org.pwmt.zathura"
        // reads as "Zathura" rather than as a package name.
        const tail = appId.split(".").pop();
        return tail.charAt(0).toUpperCase() + tail.slice(1);
    }

    function iconFor(appId) {
        const e = root.entryFor(appId);
        if (!e || !e.icon) return "";
        // `true` checks the icon actually resolves in the theme. Without it
        // an unresolvable name renders as a broken-image box, which is worse
        // than the lettered chip below.
        return Quickshell.iconPath(e.icon, true);
    }

    Timer {
        interval: 15000
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Repeater {
        model: root.rows.slice(0, root.shown)

        delegate: RowLayout {
            id: row
            required property var modelData

            Layout.fillWidth: true
            Layout.preferredHeight: root.rowHeight
            spacing: 10

            // The focused window gets a dot. An empty slot of the same width
            // on the others keeps every row's text on one left edge.
            Rectangle {
                Layout.preferredWidth: 7
                Layout.preferredHeight: 7
                radius: 3.5
                color: row.modelData.focused ? root.accent : "transparent"
            }

            // Which workspace it is on. Right-aligned in a fixed column so
            // the icons line up whether the number is one digit or two, and
            // dim: it is how you would GET there, not what it is.
            Text {
                Layout.preferredWidth: 16
                horizontalAlignment: Text.AlignRight
                visible: row.modelData.workspace !== ""
                text: row.modelData.workspace
                color: "@mutedColor@"
                font.family: "Inter"
                font.pixelSize: 12
                font.weight: Font.Bold
                elide: Text.ElideRight
                textFormat: Text.PlainText
            }

            Item {
                Layout.preferredWidth: 20
                Layout.preferredHeight: 20

                Image {
                    anchors.fill: parent
                    visible: row.modelData.icon !== ""
                    source: row.modelData.icon
                    sourceSize.width: 20
                    sourceSize.height: 20
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                }

                // No desktop entry, or an icon name the theme does not have.
                Rectangle {
                    anchors.fill: parent
                    visible: row.modelData.icon === ""
                    radius: 6
                    color: root.accent

                    Text {
                        anchors.centerIn: parent
                        text: row.modelData.name.charAt(0).toUpperCase()
                        color: "@onAccentInk@"
                        font.family: "Inter"
                        font.pixelSize: 11
                        font.weight: Font.ExtraBold
                    }
                }
            }

            Text {
                // Capped and elided too: a verbose app_id must not be able to
                // push the title off the card.
                Layout.maximumWidth: 136
                text: row.modelData.name
                color: "@clockColor@"
                font.family: "Inter"
                font.pixelSize: 14
                font.weight: Font.ExtraBold
                elide: Text.ElideRight
                textFormat: Text.PlainText
            }

            // No dangling separator when a window has no title of its own.
            Text {
                visible: row.modelData.title !== ""
                text: "·"
                color: "@mutedColor@"
                font.family: "Inter"
                font.pixelSize: 14
                font.weight: Font.Bold
            }

            Text {
                Layout.fillWidth: true
                visible: row.modelData.title !== ""
                text: row.modelData.title
                color: "@mutedColor@"
                font.family: "Inter"
                font.pixelSize: 13
                elide: Text.ElideRight
                textFormat: Text.PlainText
            }
        }
    }

    Text {
        Layout.fillWidth: true
        Layout.preferredHeight: root.rowHeight
        visible: root.overflowing
        text: "+" + (root.total - root.shown) + " more"
        color: "@mutedColor@"
        font.family: "Inter"
        font.pixelSize: 13
        font.weight: Font.Bold
        font.letterSpacing: 0.4
        verticalAlignment: Text.AlignVCenter
    }
}
