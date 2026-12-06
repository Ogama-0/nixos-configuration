import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.I3
import Quickshell.Networking

// The laser bar itself: battery-driven beams from each screen edge, a
// collision payoff where they meet, and whatever bar modules are listed at
// the bottom of PanelWindow. Beam/collision visuals live in BeamSide.qml
// and CollisionEffects.qml; each module is self-contained (see
// ClockWidget.qml for the shape they all take) - adding or removing one is
// a single block below, nothing elsewhere needs to change.
Scope {
    id: root

    property bool active: false
    property real batteryFraction: 0.5

    // Passed straight through to the music capsule. The bar runs no models
    // of its own for this one: shell.qml owns the MPRIS choice, because the
    // music card obeys the same one.
    property var mprisPlayer: null
    property bool mprisRemote: false
    property var mprisRemoteLevels: []

    // The one output the bar appears on, by name. shell.qml resolves it (see
    // its primaryScreen binding) and hands the resolved NAME down, so this
    // never has to deal with "configured but not plugged in".
    //
    // Empty means every screen, which is what the render fixtures get: they
    // instantiate LaserBar directly and never set this.
    //
    // Why one screen and not all of them: the bar is two continuously
    // animated layer surfaces with their own shaders while it is revealed,
    // and a second copy on a monitor you are not looking at is that cost
    // again for nothing. The workspace strip is the only part that was ever
    // per-output, and workspacesFor() still takes a screen name so that
    // stays correct if this is ever widened again.
    property string barOutput: ""

    readonly property var barScreens: {
        const all = Quickshell.screens;
        if (root.barOutput === "") return all;
        const match = all.filter(s => s.name === root.barOutput);
        return match.length > 0 ? match : [];
    }


    // Raised when the clock capsule is clicked. shell.qml owns the panel;
    // the bar only reports the click.
    signal panelRequested

    // Sway speaks the i3 IPC, so this is socket-driven: no swaymsg subprocess
    // and no polling. Sway destroys a workspace as soon as its last window
    // closes, so "the workspaces it reports" is already "the workspaces with
    // windows" - the swaybar question.
    //
    // EVERY workspace, on every output - not only this bar's. The bar used to
    // be replicated per screen and each copy showed its own output's
    // workspaces, which is why this takes a screen name at all. Now that it
    // is pinned to one output (see barOutput), filtering would simply hide
    // the workspaces living on the external screen: there is no second bar
    // left to show them. A workspace with windows in it that appears nowhere
    // in the shell is worse than a slightly longer strip.
    //
    // So nothing is dropped and the ones that are somewhere else are MARKED.
    // `screenName` is still the bar's own output, and it is what every flag
    // below is relative to.
    function workspacesFor(screenName) {
        const out = [];
        const all = I3.workspaces ? I3.workspaces.values : [];
        for (let i = 0; i < all.length; i++) {
            const w = all[i];
            const where = w.monitor ? w.monitor.name : "";
            out.push({
                // Keyed on id, not number: sway reports number -1 for every
                // named workspace, so two of those collide on one key and the
                // strip loses track of which cell is which.
                id: w.id,
                number: w.number,
                // `focused`, not `active`. This read `active` back when the
                // bar was per-output, because focused means active AND on the
                // focused monitor and a bar on a second screen would never
                // have highlighted anything. One bar showing every output
                // inverts that: `active` is true of one workspace PER OUTPUT,
                // so two cells claim the highlight at once - and the group's
                // accent wash takes the first match (see accentFromX), so the
                // second claim does not even show up as a visible bug, the
                // wash just lands on the wrong cell. `focused` is global and
                // singular, which is what one wash can express.
                focused: w.focused,
                // Lives on another output: the tick under the cell.
                remote: screenName !== "" && where !== "" && where !== screenName,
                // Displayed on its own output right now, as opposed to merely
                // open there. Drawn as the tick at full ink rather than
                // faint, so the strip distinguishes "that is on the other
                // screen in front of you" from "that is parked over there".
                displayed: w.active,
                icon: root.iconFor(w.number)
            });
        }
        // Sway's IPC lists workspaces grouped by output, so the external
        // screen's clump at the end and the strip reads "1 2 4 6 9 10 3".
        // Sorted by number it reads "1 2 3 4 6 9 10" with 3 marked, which is
        // the entire point of showing them. Named workspaces report number -1
        // and go last, keeping IPC order among themselves.
        out.sort((a, b) => {
            if (a.number <= 0 && b.number <= 0) return 0;
            if (a.number <= 0) return 1;
            if (b.number <= 0) return -1;
            return a.number - b.number;
        });
        return out;
    }

    // NetworkManager over DBus, signal-driven: no `iw` poll loop.
    readonly property var wifiState: {
        const blank = { ssid: "", strength: 0, connected: false };
        const devs = Networking.devices ? Networking.devices.values : [];
        for (let i = 0; i < devs.length; i++) {
            const d = devs[i];
            if (d.type !== DeviceType.Wifi) continue;
            const nets = d.networks ? d.networks.values : [];
            for (let j = 0; j < nets.length; j++) {
                const n = nets[j];
                if (!n.connected) continue;
                // Absent or NaN must not reach the bar arithmetic.
                let strength = n.signalStrength;
                if (strength === undefined || isNaN(strength)) strength = 0;
                return { ssid: n.name, strength: strength, connected: true };
            }
            return blank;
        }
        return blank;
    }

    function iconFor(n) {
        switch (n) {
        case 1: case 2: return "code";
        case 3: return "web";
        case 4: return "chat";
        case 5: return "music";
        case 10: return "term";
        default: return "plain";
        }
    }

    IpcHandler {
        target: "laserbar"
        function reveal(): void { root.active = true }
        function hide(): void { root.active = false }
    }

    // The bar follows the modifier key exactly, and nothing else touches it.
    //
    // sway tracks the modifier itself for a `bar { mode hide; modifier ... }`
    // block (see the sway config) and broadcasts the result as
    // bar_state_update with visible_by_modifier. That block draws nothing -
    // it exists purely as this signal.
    //
    // Key bindings cannot do this: sway stops firing a modifier's --release
    // binding once it has been used as a modifier, so mod+key would leave the
    // bar up with no hide ever sent. Subscribing to the compositor's own view
    // of the key is the only exact correspondence available.
    //
    // One long-lived subscription, idle on a socket until sway writes to it.
    Process {
        id: modifierWatch
        running: true
        command: ["@swaymsgBin@", "-t", "subscribe", "-m", "[\"bar_state_update\"]"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                // A line arriving means the subscription is healthy.
                watchRestart.attempt = 0;
                if (line.indexOf("visible_by_modifier") === -1) return;
                root.active = JSON.parse(line).visible_by_modifier === true;
            }
        }
        // If the subscription dies the bar would be stuck at whatever it was
        // last told, so it goes down with it - and comes straight back up.
        // `running: true` is a one-off assignment, not a binding, so without
        // this relaunch a single exit leaves the bar unreachable for the whole
        // session. That is a real risk here: the service is restarted from
        // sway's own startup and can beat SWAYSOCK into the user environment.
        onExited: {
            root.active = false;
            watchRestart.restart();
        }
    }

    Timer {
        id: watchRestart
        // Backs off so a swaymsg that cannot connect at all does not spin.
        property int attempt: 0
        interval: Math.min(8000, 250 * Math.pow(2, attempt))
        repeat: false
        onTriggered: {
            attempt = Math.min(attempt + 1, 5);
            modifierWatch.running = true;
        }
    }

    Process {
        id: batteryProc
        // LASERBAR_FAKE_BATTERY stands in for the capacity file, in the same
        // unit (percent), so a headless render collides the beams at a fixed
        // x instead of wherever this machine happens to be charged to. Only
        // scripts/laserbar-preview.sh sets it.
        command: ["bash", "-c", "if [ -n \"$LASERBAR_FAKE_BATTERY\" ]; then echo \"$LASERBAR_FAKE_BATTERY\"; else cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -n1; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const value = parseFloat(this.text.trim())
                root.batteryFraction = isNaN(value) ? 0.5 : value / 100
            }
        }
    }

    Timer {
        interval: 30000
        // Rule 1: nothing runs while the bar is shut. The capacity is read
        // for one purpose - placing the collision - and the collision is
        // only ever drawn while the bar is revealed, so this forked a shell
        // 2,880 times a day for a number nobody could see. triggeredOnStart
        // re-reads it on every reveal, which for a value that moves about a
        // percent per ten minutes is fresher than the old cadence managed.
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: batteryProc.running = true
    }

    Variants {
        model: root.barScreens

        PanelWindow {
            id: panel

            required property var modelData
            screen: modelData

            anchors {
                bottom: true
                left: true
                right: true
            }
            implicitHeight: 70 * uiScale
            color: "transparent"
            focusable: false
            exclusionMode: ExclusionMode.Ignore

            // The bar takes the pointer while it is revealed, and nothing
            // at all while it is not - that is what makes a widget's
            // BarButton clickable (see BarButton.qml).
            //
            // Deliberately the whole panel rather than a rect per button:
            // the regions would have to be mapped into panel coordinates
            // and kept in step with capsules that move as widgets resize,
            // for an input surface that is only alive while a key is held.
            // What it costs is that mod+click along the bottom 70px does
            // not drag a window while the bar is up, which is the same
            // trade any clickable bar makes.
            //
            // Keyboard focus is never taken (`focusable: false`), so the
            // held modifier keeps doing its job underneath.
            mask: Region {
                width: root.active ? panel.width : 0
                height: root.active ? panel.implicitHeight : 0
            }

            // Vertical centre of the whole bar. The beam band is 44px tall
            // (BeamSide draws it symmetrically about this line) and the
            // capsules are shorter than that, so the band's lower edge is
            // what sets the gap to the screen edge.
            readonly property real bottomPadding: 3 * uiScale

            // Everything on the bar is sized in 1080p-equivalent pixels and
            // multiplied by this. A compositor that scales a HiDPI output
            // hands us logical pixels and this stays 1; an unscaled 4K output
            // reports its full height, where without this the bar would be
            // correct but half the size it should be.
            //
            // Set LASERBAR_UI_SCALE to pin it, which is how the render tests
            // check a size without needing that display.
            readonly property real uiScale: {
                const forced = parseFloat(Quickshell.env("LASERBAR_UI_SCALE"));
                if (!isNaN(forced) && forced > 0) return forced;
                const h = screen ? screen.height : 1080;
                return Math.max(1, Math.min(3, h / 1080));
            }
            readonly property real beamY: implicitHeight - bottomPadding - 22 * uiScale

            // Every workspace, with the ones on other outputs marked.
            readonly property var workspaceList:
                root.workspacesFor(modelData ? modelData.name : "")

            // Where the two beams collide: the battery percentage.
            readonly property real batteryMeetX: root.batteryFraction * width


            // Current travel distance of each beam from its screen edge,
            // shared by the beams, the collision meeting point, and every
            // module's reveal-mask sync.
            property real leftExtent: root.active ? root.batteryFraction * width : 0
            property real rightExtent: root.active ? (1 - root.batteryFraction) * width : 0

            Behavior on leftExtent {
                NumberAnimation { duration: 90; easing.type: Easing.OutCubic }
            }
            Behavior on rightExtent {
                NumberAnimation { duration: 90; easing.type: Easing.OutCubic }
            }

            WlrLayershell.namespace: "laser-bar"
            WlrLayershell.layer: WlrLayer.Overlay

            BeamSide {
                side: "left"
                accentColor: "@greenColor@"
                active: root.active
                extent: panel.leftExtent
                panelWidth: panel.width
                beamY: panel.beamY
                uiScale: panel.uiScale
                pinchSpans: slots.moduleSpans
            }

            BeamSide {
                side: "right"
                accentColor: "@redColor@"
                active: root.active
                extent: panel.rightExtent
                panelWidth: panel.width
                beamY: panel.beamY
                uiScale: panel.uiScale
                pinchSpans: slots.moduleSpans
            }

            CollisionEffects {
                active: root.active
                meetX: root.batteryFraction * panel.width
                panelWidth: panel.width
                beamY: panel.beamY
                uiScale: panel.uiScale
            }

            // ── Modules ──────────────────────────────────────────────
            // Add or remove a module by adding/removing one block here. A
            // module says which side of the bar it belongs on and nothing
            // else: BarSlots places it on the beam and wires its reveal, so
            // size, position and the coverLeft/coverRight plumbing are not
            // the module's problem. See BarSlots.qml.

            BarSlots {
                id: slots
                panelWidth: panel.width
                beamY: panel.beamY
                uiScale: panel.uiScale
                coverLeft: panel.leftExtent
                coverRight: panel.rightExtent
                active: root.active
                leftRail: "@greenColor@"
                rightRail: "@redColor@"
                ink: "@capsuleInk@"
                meetX: panel.batteryMeetX

                // Three groups, each a capsule. A widget says which group it
                // is in and where in that group it sits, so adding one - a
                // DND button left of the clock, say - is a line here and a
                // file in components/.
                BarGroup {
                    slotSide: "left"
                    reservedBodyWidth: wsWidget.reservedWidth

                    WorkspaceWidget {
                        id: wsWidget
                        pos: 1
                        workspaces: panel.workspaceList
                    }
                }

                BarGroup {
                    slotSide: "centre"

                    ClockWidget {
                        pos: 1
                        onPanelRequested: root.panelRequested()
                    }
                }

                BarGroup {
                    slotSide: "right"

                    MusicWidget {
                        pos: 1
                        mprisPlayer: root.mprisPlayer
                        remote: root.mprisRemote
                        remoteLevels: root.mprisRemoteLevels
                    }

                    WifiWidget {
                        pos: 2
                        ssid: root.wifiState.ssid
                        strength: root.wifiState.strength
                        connected: root.wifiState.connected
                    }
                }
            }
        }
    }
}
