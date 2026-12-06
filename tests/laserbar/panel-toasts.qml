import QtQuick
import Quickshell
import "common"
import "notification"

// Four notifications from two apps, pushed in directly: they must become
// TWO toasts, the Signal one carrying a count of 3. Not driven through the
// notification server: that needs something to actually send one.
//
// What this is for now is the header - icon, app, count, relative time, all
// in one row - and the wire down the edge. The count used to be pinned to
// the plate's corner, which is exactly where the timestamp now lives; if
// they collide again it shows up here first.
Scope {
    NowClock { id: clock; active: true }

    NotificationToasts {
        id: toasts
        uiScale: 1
        clock: clock
        // Stands in for ControlPanel's action table: Syncthing gets a button
        // on its open plate, Signal gets none. A pack would get none anyway -
        // the action belongs to one notification and a pack is several.
        actionLabel: r => r.appName === "Syncthing" ? "Open folder" : ""
        Component.onCompleted: {
            const now = Date.now();
            toasts.show({ appName: "Signal", summary: "Marie",
                          body: "On arrive dans 10 minutes",
                          appIcon: "", image: "", ts: now - 5 * 60000 });
            toasts.show({ appName: "Syncthing", summary: "Folder up to date",
                          body: "notes - 42 files",
                          appIcon: "", image: "", ts: now - 90 * 60000 });
            // Same app twice more: these must PACK into the Signal toast
            // with a count, not open two more toasts.
            toasts.show({ appName: "Signal", summary: "Marie",
                          body: "On est en bas",
                          appIcon: "", image: "", ts: now - 60000 });
            toasts.show({ appName: "Signal", summary: "Groupe projet",
                          body: "Reunion decalee",
                          appIcon: "", image: "", ts: now });
            // Both opened in place: a toast shows what it was eliding and
            // what a count was hiding without sending you to the centre.
            // The Syncthing one is open for its ACTION BUTTON, which only an
            // open plate carries; the Signal pack for its three rows.
            for (const t of toasts.live) toasts.toggle(t.id);
        }
    }
}
