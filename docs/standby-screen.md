# The standby screen

What the desktop becomes **thirty seconds into being left alone, while music
is playing**. An ambient now-playing surface: the record, a wave drawn from the
spectrum, and a column of the things you would have glanced at anyway — the
time, the weather, what is next in the diary, what notifications arrived, and
what you left open.

It is **not a lock**. The lock is five minutes and is a different surface
(`docs/greeter.md` and `qml/lockscreen/Lock.qml`). This one shows while the
lock is being *skipped*, which is the whole reason it exists: swayidle does
not lock while a player is playing, so for the length of an album the machine
would otherwise sit on an untouched desktop.

```
qml/standby/Standby.qml          the surface, the state and the key handling
qml/standby/AuroraBackground.qml three drifting colour fields and the ground
qml/standby/HorizonWave.qml      the staircase wave
qml/standby/Sleeve.qml           the spinning record, its glow and its shine
qml/standby/TransportGlyph.qml   the ⏮ ⏯ ⏭ that confirms a keypress
qml/standby/NowPlaying.qml       title, artist, album, progress
qml/standby/StandbyCard.qml      the column's card chrome
qml/standby/StandbyClock.qml     time, date, weather
qml/standby/EventList.qml        the next two from khal
qml/standby/NotifList.qml        the centre's list, as toast plates
qml/standby/WindowList.qml       open windows, from ToplevelManager
qml/common/ArtPalette.qml        THE album-art colour reader (shared)
```

## When it appears, and what takes it away

`modules/features/desktop/sway-idle.nix` gains one timeout:

| | |
|---|---|
| **30s**, only if a player is playing, and only if the idle-inhibit flag is absent | `quickshell ipc -c widgets call standby reveal` |
| **300s** | the lockscreen — *skipped while playing*, unchanged |
| **600s** | screens off — *skipped while playing*, unchanged |

**The dismissal contract:**

> **Pointer movement, or any key that is not an arrow, space or escape.**

A few pixels of pointer slop first, so a desk bump does not end the album; a
press of any button counts immediately.

It also goes when the lock engages underneath it, and ten seconds after the
player leaves the bus entirely — ten, because the gap between two tracks is
not the end of anything. **Pausing with space keeps it up**: you pressed a
key on this screen, you did not come back to the machine.

## Keys

| Key | |
|---|---|
| `←` `→` (and the media keys) | previous / next |
| `space` | play / pause |
| `escape` | collapse the column, give the whole screen to the record, and back |
| anything else | dismiss |

### The surface holds NO keyboard focus, and that is the second design

It took `WlrKeyboardFocus.Exclusive` at first, which is the obvious way to get
four keys. **An exclusive layer surface receives every key, and sway stops
dispatching its own bindings while it is up.** With this screen appearing
every thirty seconds, the volume keys, the brightness keys and every `Mod`
binding on the machine stop working — and nothing about the symptom points at
an idle screen. It reads as the laptop breaking.

So the transport comes from **`modes.standby`** in the sway config, the same
mechanism the control panel uses for its one Escape. The mode copies every
normal binding, so nothing stops working while standby is up, and adds the
four keys it wants. `Standby.qml` enters the mode when the surface appears and
returns to `default` when it goes — by *any* route, because a mode left behind
is a keyboard that behaves oddly until you notice.

Dismissal then needs two sources, because neither is sufficient alone:

- **swayidle's `resumeCommand`** catches the first input after going idle,
  whatever it was. It also catches the transport keys, which would dismiss the
  screen on the first press of `→` — so a transport press makes `hide()` a
  no-op for half a second (`armGuard()`).
- **The dismissal keys in `modes.standby`** catch everything after that.
  swayidle only reports the *first* input; once you have touched the machine
  it considers you active and goes quiet until the next idle period.

It is a **layer surface and not a session lock**, so unlike the lockscreen a
wedged one can always be clicked away — there is no equivalent here of sway's
abandoned-lock red screen.

## Colour

Everything on screen is drawn from the cover that is playing.
`qml/common/ArtPalette.qml` is the one reader, shared with the music card:
imagemagick quantises the cover to six buckets, the top four are pushed into
a usable range by `vibrant()`, and then `harmonise()` folds them into **one
family** —

- every hue folded to within **26°** of the dominant, keeping its direction,
- lightness laid out as a deliberate 0.50 → 0.70 ramp,
- saturation eased off toward the light end.

Four raw buckets are four unrelated hues, and a surface wearing all of them
is a swatch book rather than a record. The dominant keeps its own hue exactly;
the other three become its shades.

### The sweep

A track change does **not** cross-fade the palette as a block. Each stop
reaches its new colour slightly after the one before it (`spread`, 0.62) over
2.4 seconds, so the palette *travels*: the old colour is still leaving one end
as the new one arrives at the other.

`ArtPalette.adopt()` is the only way the stops move. A consumer that also
wrote the final colour somewhere would be fighting that animation for the
whole 2.4 seconds — which is exactly the bug that made the first version snap.

### What the colour actually touches

The aurora, the wave, the sleeve's glow — and in the column, **only the ink**.
The cards stay `@cardBg@` black behind the 2px `@cardBorder@`, the same plate
the desktop clock and calendar widgets use, so text contrast never depends on
how bright a cover is. Each card takes a different stop as its accent, so the
headings, the temperature, the event times and the icons walk down the palette
from top to bottom: the column is a ramp without anything being painted.

## The wave

A staircase, mirrored about the sleeve: the centre is the bass, the ends are
the top of the spectrum, one flat tread per cava band with a real vertical
riser between them.

It began as a sampling artefact — twenty bands held flat across a thousand
pixels — and it looked better than the smooth carrier that replaced it, so it
is drawn deliberately now, on real band boundaries. Each of the five layers
takes its own palette stop, so the stack *is* the ramp and a track change
travels through the layers.

Geometry is rebuilt on one 33ms tick, the beat `Music.qml` already uses. The
span is measured from the sleeve, not from the screen: with the column up the
wave is symmetric about the stage and dies away before the cards, and Escape
opens it out to the full width on the same curve the column leaves on.

## Reading the room

| | |
|---|---|
| Spectrum | its own `cava`, gated on the surface being up — as the music card and the bar capsule each run their own. A phone track has no local audio, so `RemoteSpectrum` stands in. |
| Position | polled with `playerctl`, because `MprisPlayer.position` goes stale across a skip |
| Calendar | the **desktop calendar widget's** `CalendarModel`, handed down through `shell.qml`. One khal poller for the session. |
| Notifications | the **control panel's** `NotificationServer`. It has to stay there: it owns the bus name and its DND comes from that panel's own toggle. |
| Weather | the session's one `WeatherModel` |
| Album art | the session's one `ArtPalette`, shared with the music card. Both used to run their own `curl | convert` - two downloads and two imagemagick passes per track, whether or not this screen had ever been shown. |
| Windows | `ToplevelManager`, snapshotted every 15s — see below |

## Degradation

Every one of these has to land without a clipped glyph or an empty box: the
screen is up for an entire album and nobody is there to fix it.

- **Overflow.** Clock and events are fixed; notifications and windows are the
  two elastic cards. Both show *whole* rows only — the plate height is fixed
  precisely so the count is arithmetic rather than a measuring pass — and the
  heading carries the real total. Windows sort focused-first and end in
  `+N more`.
- **Absence.** Empty cards are *removed*, not emptied. No weather row without
  a reading (and never a guessed city). No artist or album line rather than
  "Unknown". No length → the progress bar is replaced by a `LIVE` chip.
- **Art.** Still downloading, 404'd, and "this track has no cover" are one
  path: the groove disc, with the cover dissolving in over 400ms if one
  arrives. There is no state in which the sleeve is a black square.
- **Long strings.** Event titles get two lines then elide; everything else
  gets one. The track title steps 54 → 42 → 34px before wrapping. An app name
  caps at 148px so a verbose `app_id` cannot push the title off the card.
- **Churn.** Window titles follow the running command and the focused tab, so
  the list is a snapshot on a 15s timer rather than a live binding. Text
  changing by itself is movement, and movement is the one thing this surface
  is not for.
- **Multi-monitor.** Every output is covered — a lit desktop beside the
  standby screen defeats it — but only the primary gets the column and the
  stage.
- **Narrow outputs.** Under ~1100 logical px the column is dropped and the
  stage takes the screen. Escape still works there: a default, not a lockout.
- **Burn-in.** The screens never blank while music plays, so this can be up
  for hours on the OLED panel. The whole content layer creeps a few pixels
  over three minutes and comes back, and every repeating timer is gated on
  the surface being visible.

## Traps already paid for

- `ArtPalette`'s ramp is called `ramp`, not `palette`: **`QQuickItem` already
  has a `palette`**, and shadowing it is the kind of thing that works until it
  does not.
- `HorizonWave`'s per-strand index is `layerIndex`, not `layer`: **`Item.layer`
  is FINAL** and a property shadowing it is refused at load time.
- The sleeve's skip rides `anchors.horizontalCenterOffset`, not `x`. An item
  with `anchors.centerIn` ignores `x` outright, so the slide silently did
  nothing.
- A `ShapePath` cannot be a `Repeater` delegate (rule 4 in
  `docs/adding-a-bar-widget.md`). The wave's delegate is an `Item` that owns a
  `ShapePath` and pushes it into the `Shape`, the same arrangement
  `Music.qml`'s wave ring uses.

## `reveal`, not `show`

The IPC function is called `reveal`, and that is not a style choice.

```
quickshell ipc -c widgets call standby show
```

prints the target's function list and **calls nothing** — `show` is one of
`quickshell ipc`'s own subcommands and the CLI takes it before the function
name is ever looked up. It exits 0 while doing it, so swayidle would have
fired the timeout every minute forever, written a help listing to its stderr,
and never put the screen up once.

`hide`, `toggle` and `isShown` are all fine. It is that one name, and the
failure is completely silent.

```
quickshell ipc -c widgets call standby reveal     # put it up now
quickshell ipc -c widgets call standby hide
quickshell ipc -c widgets call standby isShown
```

## The pointer area lives outside the drift

Both the background and the pointer area are siblings of the drifting content
layer rather than children of it, and the second one is not cosmetic.

`content` creeps a few pixels for the OLED. A `MouseArea` inside it sees a
**perfectly still mouse travel twenty-odd pixels** in its own coordinates as
the layer slides underneath, crosses the movement threshold, and dismisses the
screen about a second after it appears.

That failure is invisible from the outside: swayidle fires, the surface comes
up, it takes itself down before anyone looks at it, and the symptom reported
is "nothing happens when I go idle". `isShown` answers `true` immediately
after `reveal` and `false` a second later — which is how it was found, and the
quickest way to tell this apart from swayidle never firing at all:

```
quickshell ipc -c widgets call standby reveal; quickshell ipc -c widgets call standby isShown
```

## What it tells the rest of the shell

It is a full-bleed opaque surface that can be up for hours, which makes it
everyone else's business too.

| | |
|---|---|
| **Toasts** | Silenced. `ControlPanel` gates `onPosted` on `standbyActive`. |
| **The control panel** | Dismissed, exactly as it is on the lock — an open panel under an opaque screen is a surface nobody can see or reach, still polling. |
| **The music card** | Hidden, which stops `cava`, the 30Hz wave ring, the spin and the position poll. Every timer on that card is already gated on `visible`; taking the window down takes all of them with it. A card animating behind something nobody can see through is pure heat. |
| **The lock** | Wins. Standby hides itself when the lock engages. |
| **darkman** | Takes it down before restarting the shell at sunrise/sunset, and puts `mode default` and `hide_cursor 0` back itself. |

The toast one is a design decision rather than a technical one. Both are
overlay surfaces, so a toast would be perfectly visible — but a toast flies in
from off-screen right in 170ms and overshoots, because it is built to
interrupt, and that is the opposite of what this screen is for. The thing it
would be announcing is already on screen: the column lists the centre.

So the arrival moves into the column instead. The plate fades up over 900ms
and settles ten pixels, and it is the only thing on the screen allowed to move
in response to an event.

That animation is keyed on the notification's `uid` and not on "the list
changed". With a JS array as a `Repeater`'s model **every delegate is
destroyed and rebuilt whenever anything arrives** — the trap
`NotificationToasts.qml` documents at length — so an animation that ran on
creation would replay for the whole column every time. Only the plate whose
uid matches the one that just posted plays it.

## The pointer is hidden by sway, not by the surface

`Qt.BlankCursor` on the surface's own `MouseArea` looks like the obvious
answer and does nothing, for a circular reason: a cursor shape only takes
effect once Qt has processed a hover event, a hover event needs the pointer
to **move**, and any movement dismisses the screen. A pointer already sitting
on screen when standby appears keeps whatever arrow the window underneath
gave it for the whole time it is up.

So the same `swaymsg` that enters the mode also sets `seat - hide_cursor 200`,
and puts it back to `0` (sway's "never hide") when the screen goes. The
`BlankCursor` stays as the belt to that braces — it is what covers the pointer
that *does* move, in the frame before the dismissal lands.

## The fade needs the window to outlive `shown`

`visible: root.shown` on the `PanelWindow` makes the fade-out unwatchable:
unmapping the layer surface cuts the content mid-animation, so the screen
does not dissolve, it vanishes. The window tracks `surfaceUp` instead —
`shown` OR a short linger timer — which is the same dance `Lock.qml` does
with `unlocking`.

The two directions are deliberately different lengths:

| | |
|---|---|
| **in** | 900ms, `InOutQuad` — the screen appearing is something that happens to a room you have left, and it should drift in |
| **out** | 320ms, `OutQuad` — the screen leaving is an answer to your hand on the mouse, and anything that lingers there reads as lag |

The aurora, the wave and the sleeve are gated on `surfaceUp` rather than
`shown`, so they keep moving *through* the fade. Stopping them when `shown`
flips freezes the picture and then dissolves a still, which is a different
and worse gesture than fading something alive.

## darkman restarts the shell, and this screen leaves state in sway

`modules/features/desktop/darkman.nix` restarts `quickshell-widgets` on every
sunrise and sunset. That script already guards on the lock, for a reason its
own comment explains at length — killing the process holding an
ext-session-lock paints sway's red screen and costs a reboot.

Standby is not that dangerous, but it is not free either. While it is up, sway
is in **`mode standby`** with **`hide_cursor`** set, and both are *sway's*
state, not the shell's. A restart from under it leaves a binding mode whose
dismiss keys all call a process that no longer exists, and an invisible
pointer. Recoverable — but only by knowing to type `swaymsg mode default`,
which is not a thing anyone should have to know at sunrise.

So the script takes the screen down first and then puts the mode and the
cursor back **itself**, rather than trusting the shell to do it on the way
out: `dismiss` makes quickshell spawn its own `swaymsg`, and the restart can
kill that child before it ever runs.

`Standby.qml` also resets both in `Component.onCompleted`, because a fresh
process starts with `shown` false and would otherwise never touch them. That
covers a crash or a hand-rolled `systemctl restart`; the darkman half covers
the window in between.
