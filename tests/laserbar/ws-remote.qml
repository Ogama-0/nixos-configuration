import QtQuick
import Quickshell
import Quickshell.Wayland
import "laserbar"

// The strip with workspaces living on a SECOND output.
//
// One bar now shows every output's workspaces (see
// LaserBar.workspacesFor), and the ones that are elsewhere carry a tick
// along the bottom edge. Three states have to be distinguishable here:
//
//   1, 2  local, nothing under them
//   3     remote AND displayed on its own output - tick at full ink
//   5     remote but merely parked there - tick faint
//   7     local and focused, so the group washes it
//
// Numerically ordered on purpose: sway's IPC groups workspaces by output, so
// an unsorted strip would read 1 2 7 3 5 and the marks would be the only clue
// that anything was out of order.
Scope {
    PanelWindow {
        id: panel
        anchors { top: true; left: true; right: true }
        implicitHeight: 70
        color: "#FF2040A0"
        focusable: false
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        WlrLayershell.layer: WlrLayer.Overlay

        BarGroup {
            x: 100
            y: 34 - height / 2
            coverLeft: panel.width
            coverRight: panel.width
            panelWidth: panel.width
            active: true
            railColor: "#FF27D796"
            reservedBodyWidth: ws.reservedWidth
            WorkspaceWidget {
                id: ws
                pos: 1
                workspaces: [
                    { id: 1, number: 1, focused: false, remote: false, displayed: false, icon: "code" },
                    { id: 2, number: 2, focused: false, remote: false, displayed: false, icon: "code" },
                    { id: 3, number: 3, focused: false, remote: true,  displayed: true,  icon: "web" },
                    { id: 5, number: 5, focused: false, remote: true,  displayed: false, icon: "music" },
                    { id: 7, number: 7, focused: true,  remote: false, displayed: false, icon: "chat" }
                ]
            }
        }
    }
}
