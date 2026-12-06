import Quickshell
import "common"
import "desktopwidgets"
import "laserbar"
import "lockscreen"
import "panel/mainpanel"

Scope {
    id: shell

    // THE output the shell lives on.
    //
    // Everything below except Wallpaper and Lock is a single-screen surface,
    // and which screen that is is decided here rather than inside each one -
    // a widget that resolved its own output could disagree with the bar about
    // where "the" screen is, and the control panel has to open on the same
    // output the bar it came from is on.
    //
    // The output name below is substituted from
    // ogama.desktop.laserbar.primaryOutput. Empty, or a name that is not
    // currently connected, falls back to the first screen
    // Quickshell lists - so unplugging a monitor moves the shell rather than
    // leaving it on a surface that no longer exists, and the render fixtures
    // (which theme with the token's "" default) behave as they always did.
    //
    // A plain binding, not a cached lookup: Quickshell.screens is reactive,
    // so this re-resolves on every hotplug for free.
    readonly property string primaryOutput: "@primaryOutput@"
    readonly property var primaryScreen: {
        const all = Quickshell.screens;
        if (all.length === 0) return null;
        if (shell.primaryOutput !== "")
            for (let i = 0; i < all.length; i++)
                if (all[i].name === shell.primaryOutput) return all[i];
        return all[0];
    }

    // The name actually in use, which is not the same string as
    // primaryOutput when that one is empty or absent. This is what the
    // per-screen Variants inside LaserBar and ControlPanel filter on.
    readonly property string primaryScreenName:
        shell.primaryScreen ? shell.primaryScreen.name : ""

    // ONE weather reader for the whole session, and the only one that knows
    // where the laptop actually is.
    //
    // The desktop clock, the lock surface and the panel each used to run
    // their own curl on their own timer, and all but the panel's hardcoded
    // 48.8566/2.3522 - they printed "Paris" from Lyon, from a train, from
    // anywhere. Everything below is one process (this Scope), so sharing is
    // a property binding; no daemon and no cache file is involved.
    //
    // The greeter keeps its own, unavoidably: it runs as the greetd user and
    // cannot read /home, so it can share nothing of ours.
    //
    // Not gated on anything. The desktop clock shows weather at all times,
    // so there is no window in which this would be idle - and WeatherModel
    // only actually fetches when its reading has aged past fetchTtlMs, so
    // "always on" is still one request per ten minutes for all three.
    WeatherModel { id: weather; active: true }

    // ONE MPRIS choice for the whole session: the music card, the bar
    // capsule and the progress poll all obey this, so a button on the bar
    // cannot address a different player than the card is showing. See
    // MprisModel.qml for why the choice has to remember anything at all.
    MprisModel { id: mpris }

    // The phone's audio never reaches this machine, so when the phone is the
    // player the wave gets generated bands instead of cava's - see
    // RemoteSpectrum.qml. One generator, so the card and the bar capsule
    // move together rather than drifting a frame apart.
    RemoteSpectrum { id: remoteWave; running: mpris.remote && mpris.playing }

    // The background is per-output by design and does its own Variants over
    // Quickshell.screens; only its modal picker is pinned.
    Wallpaper { primaryScreen: shell.primaryScreen }
    Clock {
        screen: shell.primaryScreen
        tempC: weather.tempC
        place: weather.place
        weatherOk: weather.ok
    }
    Music {
        screen: shell.primaryScreen
        activePlayer: mpris.player
        playerctlName: mpris.playerctlName
        remote: mpris.remote
        remoteLevels: remoteWave.levels
    }
    Calendar { screen: shell.primaryScreen }
    Lock {
        id: lock
        activePlayer: mpris.player
        playerctlName: mpris.playerctlName
        tempC: weather.tempC
        place: weather.place
        weatherOk: weather.ok
    }
    LaserBar {
        id: bar
        barOutput: shell.primaryScreenName
        mprisPlayer: mpris.player
        mprisRemote: mpris.remote
        mprisRemoteLevels: remoteWave.levels
        onPanelRequested: controlPanel.summon()
    }
    StatusPanel { screen: shell.primaryScreen }
    // An open panel must not survive into the lock screen.
    ControlPanel {
        id: controlPanel
        targetScreen: shell.primaryScreenName
        lockActive: lock.locked
        barVisible: bar.active
        weatherTempC: weather.tempC
        weatherCondition: weather.condition
        weatherPlace: weather.place
        weatherOk: weather.ok
        weatherFailure: weather.failure
        // lock.locked, not lock.lock(). That function is defined on Lock's
        // IpcHandler and not on Lock itself, so calling it threw TypeError
        // every time and the tile did nothing. Its whole body is
        // `root.locked = true`, which is this - and without a subprocess.
        onLockRequested: lock.locked = true
    }
}
