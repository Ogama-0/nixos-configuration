import QtQuick
import Quickshell
import "common"
import "standby"

// The standby screen with a stand-in player, because the real one needs an
// MPRIS source on the bus and the nested session has none.
//
// `remote: true` is not decoration either: it routes the wave off
// remoteLevels instead of cava, which cannot run here - there is no pipewire
// in the nested compositor, and a fixture that depended on one would render
// a flat wave and call it a pass.
Scope {
    id: fixture

    // Exactly the surface the shell instantiates, with `wanted` set rather
    // than waiting for swayidle's IPC.
    // The real shell hands this down from its one session-wide reader; the
    // fixture makes its own so the colour path is exercised rather than the
    // no-art fallback.
    //
    // Pointed at a real image, and at that one deliberately: it is three
    // quarters pure black with one warm patch in it, which is the whole
    // case the palette is built around. Sorted by coverage the four stops
    // come back black, near-black and two greys, and the screen is grey
    // whatever is on the sleeve. By weight the brown leads - and because the
    // biggest bucket keeps its seat, the black is still half the ramp, which
    // is what that cover actually looks like.
    ArtPalette {
        id: art
        artUrl: "file:///home/ogama/nixos-configuration/assets/firefox-assets/Laylow2.png"
    }

    // The real sequence component, driven by hand through record() - which is
    // why that function takes strings instead of reading the player back out
    // of scope. Five tracks deep with the cursor stepped BACK one, because
    // that is the only state in which the forward slot holds anything: the
    // track you came from is genuinely next, and a render with the cursor at
    // the end would show an empty right-hand slot and prove nothing about it.
    TrackHistory {
        id: history

        Component.onCompleted: {
            history.record("t1", "Harbour Lights", "Vesper Lines", "Low Tide Sessions");
            history.record("t2", "Cold Front", "Vesper Lines", "Low Tide Sessions");
            history.record("t3", "Salt", "Amber Hollow", "Second Winter");
            history.record("t4", "Pale Harbour", "Vesper Lines", "Low Tide Sessions");
            history.record("t5", "Nine Fathoms", "Eider", "Bathymetry");
            // Left, once: back onto t4, which puts t5 ahead of us for real.
            history.record("t4", "Pale Harbour", "Vesper Lines", "Low Tide Sessions");
        }
    }

    Standby {
        id: standby
        art: art
        trackHistory: history
        // Standby hands this to the Sleeve; the reader above is what colours
        // everything else. Both come from shell.qml in the real session.
        artUrl: art.artUrl

        activePlayer: QtObject {
            property bool isPlaying: true
            property string trackTitle: "Pale Harbour"
            property string trackArtist: "Vesper Lines"
            property string trackAlbum: "Low Tide Sessions"
            property real length: 257
            property string trackArtUrl: ""
            property var metadata: ({})
            property bool canGoNext: true
            property bool canGoPrevious: true
            property bool canTogglePlaying: true
            function next() {}
            function previous() {}
            function togglePlaying() {}
        }
        playerctlName: "fixture"
        remote: true
        // One frame of a plausible spectrum: loud in the bass, falling away
        // to the top, which is what the mirrored treads are laid out for.
        remoteLevels: [88, 81, 74, 70, 63, 58, 52, 47, 43, 38,
                       34, 30, 27, 23, 20, 17, 14, 11, 8, 6]
        tempC: 4
        place: "Le Kremlin-Bicetre"
        condition: "Light rain"
        weatherCode: 61
        weatherOk: true

        // Twelve, deliberately more than the card can hold: the overflow is
        // the case worth rendering. The plates must stop at the card's edge
        // and the heading must carry the real count - they used to spill out
        // of the card and draw over the one below it.
        notifications: QtObject {
            // The real server has this; Standby connects to it for the
            // arrival animation, and a Connections on a target without the
            // signal warns on every run.
            signal posted(var record)

            readonly property var notifications: {
                const out = [];
                const bodies = [
                    ["KDE Connect", "Maman", "tu rentres quand ce soir ?"],
                    ["Discord", "#proj-systeme", "lucas: j'ai push la correction du parser"],
                    ["GitHub", "Review requested", "nixos-configuration #42 - standby screen"],
                    ["Thunderbird", "EPITA - convocation", "Soutenance, salle 404"]
                ];
                for (let i = 0; i < 12; i++) {
                    const b = bodies[i % bodies.length];
                    out.push({
                        uid: "f" + i, key: "f" + i,
                        appName: b[0], summary: b[1], body: b[2],
                        appIcon: "", image: "", ts: 0
                    });
                }
                return out;
            }
        }

        Component.onCompleted: {
            standby.wanted = true;
            // playerctl cannot run in here, so the playhead is placed by
            // hand - at zero the braid is correctly invisible and the
            // render proves nothing about it.
            standby.livePosition = 104;
        }
    }
}
