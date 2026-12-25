import QtQuick

// The toggle block: four columns, as many rows as the items need, one tile
// per cell.
//
// `items` is a plain list of { key, icon, name, active, action } so the grid
// can be rendered from a stub in a render fixture without the real backends
// being anywhere near it. ToggleModel.qml produces the real one.
//
// Explicit x/y arithmetic rather than a Grid: positioners are forbidden for
// anything that animates, and this sits inside a sheet that animates on
// every summon.
Item {
    id: root

    property var items: []
    property real uiScale: 1
    property real gap: 9

    signal activated(string key)
    signal tileHovered(string key, real centreX, real topY, bool entered)

    readonly property real tileW: (width - 3 * gap * uiScale) / 4

    // Derived from the slots, NOT a constant 2.
    //
    // It was `(height - gap) / 2`, with a comment warning that a ninth tile
    // would squash all three rows. It does exactly that, and the squash is
    // the point: the toggle zone is 322x168 in 1080p units inside a sheet
    // whose every zone boundary is hand-arithmetic (ControlPanel.qml), so
    // there is no height to be had without moving the calendar, the disks and
    // the notification list down with it. Three rows of shorter tiles is the
    // cheap half of that trade - the tiles are icon-only and centred, so what
    // changes is the plate's proportions and not whether anything fits.
    //
    // The ninth tile spans all four columns for the same reason: nine tiles in
    // four columns leaves a hole, and a full-width switch at the foot of the
    // block reads as deliberate where one lonely square does not.
    readonly property int rows:
        root.slots.length === 0 ? 1 : root.slots[root.slots.length - 1].row + 1

    readonly property real tileH:
        (height - (root.rows - 1) * gap * uiScale) / root.rows

    // Column and row per item, accumulated rather than derived from the
    // index, so a tile that asks for `span: 2` pushes everything after it
    // along instead of landing on top of its neighbour.
    //
    // The lock tile used to span two columns off `action: true`; the idle
    // toggle took the freed cell, and `action` is styling only now -
    // ToggleTile still reads it.
    readonly property var slots: {
        const out = [];
        let col = 0, row = 0;
        for (let i = 0; i < items.length; i++) {
            const span = items[i].span || 1;
            if (col + span > 4) { col = 0; row++; }
            out.push({ col: col, row: row, span: span });
            col += span;
        }
        return out;
    }

    Repeater {
        model: root.items

        ToggleTile {
            required property var modelData
            required property int index

            readonly property var slot: root.slots[index]

            x: slot.col * (root.tileW + root.gap * root.uiScale)
            y: slot.row * (root.tileH + root.gap * root.uiScale)
            width: slot.span * root.tileW + (slot.span - 1) * root.gap * root.uiScale
            height: root.tileH

            uiScale: root.uiScale
            iconName: modelData.icon
            label: modelData.name
            active: modelData.active === true
            isAction: modelData.action === true

            onActivated: root.activated(modelData.key)
            onHoverEntered: entered =>
                root.tileHovered(modelData.key, x + width / 2, y, entered)
        }
    }
}
