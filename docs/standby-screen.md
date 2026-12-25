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
qml/standby/QueueStrip.qml       where you are in the session's run of tracks
qml/standby/QueueSlot.qml        one track in that strip
qml/common/TrackHistory.qml      THE sequence (shared, session-wide)
qml/standby/StandbyCard.qml      the column's card chrome
qml/standby/StandbyClock.qml     time, date, weather
qml/standby/EventList.qml        the next two from khal
qml/standby/NotifList.qml        the centre's list, as toast plates
qml/standby/WindowList.qml       open windows, from ToplevelManager
qml/common/ArtPalette.qml        THE album-art colour reader (shared)
qml/common/ColorUtils.qml        ink()/mark(): an album stop as text, or as
                                 decoration, on the ground it lands on
```

## When it appears, and what takes it away

`modules/features/desktop/sway-idle.nix` gains one timeout:

| | |
|---|---|
| **5s**, the same conditions **plus** the quick-standby flag — see below | `quickshell ipc -c widgets call standby reveal` |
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

## Quick standby — the five-second fuse

The ninth tile in the control panel's toggle block, the wide one across the
foot of it wearing a record.

Thirty seconds is right for an idle screen and wrong for a stereo. When the
machine is playing music **in a room** — you press play, you put the laptop
down on the side — half a minute of an untouched desktop is half a minute of
looking at a text editor. With the tile on, the screen is up by the time you
have let go of the lid.

It is a **second timeout beside the 30s one**, not a change to it:

```
ogama.desktop.swayIdle.quickStandbySeconds    5, the short fuse
ogama.desktop.swayIdle.quickStandbyFlagName   laserbar-standby-quick
```

and the tile is which one is in force. Five seconds of stillness happens
constantly while you are reading something, so this cannot be the default, and
thirty is the wrong answer for the case it exists for — so it is a toggle.

The mechanism is the **idle tile's, with the polarity reversed**. The panel
writes `$XDG_RUNTIME_DIR/laserbar-standby-quick` and nothing else does;
`sway-idle.nix` tests for it in front of the short timeout. A flag file rather
than a swayidle restart, for the same reason the idle tile uses one. Presence
means on, which is the kinder direction for a name that drifts: a missing flag
reads as "quick standby is off", so a rename leaves a tile that appears to do
nothing rather than a machine that stops locking.

Both timeouts stay armed. With the flag present the 5s one fires and the 30s
`reveal` lands on a screen that is already up, which is a no-op.

**Its `resumeCommand` is guarded on the flag too, and that is not symmetry.**
Unguarded, it spawns a `quickshell ipc` on the first input after *every* five
seconds of stillness for the whole life of the session — and it would take
down a screen summoned by hand with `Mod+Shift+Escape` five seconds after you
asked for it.

The tile reports the idle inhibit when one is in force (`Quick standby on, but
idle is held off`) for the reason the idle tile names its two causes: a toggle
that is on and doing nothing is the state that wastes an afternoon of guessing.
`skipIfInhibited` wraps this timeout like every other one.

**That report lives in the name and NOT in `active`**, and the difference is a
bug already paid for. `active` was `quickStandbyOn && !idleHeldOff`, copied off
the idle tile — so with the idle inhibit set, which is a perfectly normal thing
to leave on, the tile could never light however many times it was pressed. It
wrote its flag correctly every time and drew itself as off, which reads as a
dead button rather than as a toggle whose effect is suspended.

The idle tile can fold its inhibit into `active` because `idleOn` *is* what it
governs. This one governs a timeout, and whether that timeout is allowed to
fire is somebody else's state. A tile's fill is its own switch; what it cannot
do is reported in words.

### Nine tiles means three rows, and the block got shorter

`ToggleGrid.qml` derived its row count from a constant `2` and carried a
comment saying a ninth tile would need a third row *and the height to put it
in*. It now derives the count from the slots — and there is no height to be
had. The toggle zone is 322x168 in 1080p units inside a sheet whose every zone
boundary is hand-arithmetic in `ControlPanel.qml`, so the only way to grow it
is to push the calendar, the disks and the notification list down.

Three rows of shorter tiles is the cheap half of that trade: the tiles are
icon-only and centred, so what changes is the plate's proportions, not whether
anything fits. The ninth tile carries `span: 4` and takes the third row
whole — nine tiles in four columns leaves a hole wherever it goes, and a
full-width switch at the foot of the block reads as deliberate where one lonely
square does not.

## The queue strip

Across the top of the stage: what came before, what is playing, and — when it
is actually known — what comes next, over a row of marks saying how far into
the session you are.

### There is no queue, and this does not pretend there is one

Every forward-looking source is closed:

| | |
|---|---|
| MPRIS `TrackList` | the interface that would give a real queue. **quickshell exposes none of it** — check `quickshell-service-mpris.qmltypes`: `MprisPlayer` has `next`, `previous`, `metadata` and no tracklist of any kind |
| the player | `deezer_tui` publishes `HasTrackList: false` anyway |
| album order | no `xesam:trackNumber` in its metadata, and shuffle is usually on, so album order would be the wrong answer even if it were there |

So the **upcoming track is genuinely unknowable**, and a catalogue lookup or an
album-order guess would be a confident lie on a surface whose whole job is to
be glanceable.

What *is* knowable is the sequence the shell has watched go past.
`qml/common/TrackHistory.qml` records it with a cursor on the track playing,
and the cursor moves rather than the list being rebuilt:

| the new track is | |
|---|---|
| the entry **after** the cursor | the ordinary case — a track ended. Cursor forward. |
| the entry **before** the cursor | you pressed `←`. Cursor back, **and the track you came from is now really next** |
| the entry **at** the cursor | loop-one, or a seek the player re-announced. Not a move. |
| anything else | a jump: a new playlist, a search, a double skip. Everything ahead of the cursor is truncated, because a stale "next" is worse than no next. |

That second row is the whole forward side of the strip. It fills in exactly
when it is true and is empty the rest of the time — and the empty slot draws
**nothing**, not a dimmed `up next —`. This surface removes empty cards rather
than emptying them, and a slot that is blank nine times out of ten teaches you
to stop reading it.

The marks underneath are what keeps the strip worth having on the ordinary run
where the forward slot *is* empty: a growing line of them behind you is itself
the shape of an evening.

### Where it lives, and why not under the words

Owned by **`shell.qml`**, not by the standby surface, and that is the load-
bearing part. The strip's entire content is the sequence that went past while
nobody was looking at an idle screen; a copy owned by the surface would come up
empty every time and fill in one track per skip. It is free to leave running —
no process, no timer, no request, just property changes on a player object the
`MprisModel` already owns.

Drawn at the **top** of the stage, which was the one empty part of this screen,
and not above `NowPlaying`: the strip repeats the current title, and
immediately above the 54px copy of it that would read as a duplicate rather
than as a position in a list.

### Two traps already paid for

- **The marks take an `int` model, not an array of flags.** With a JS array as
  a `Repeater`'s model every delegate is destroyed and rebuilt whenever
  anything changes (the trap `NotificationToasts.qml` documents), so the
  `Behavior`s would have had nothing to animate *from*: the lit mark would
  teleport instead of travelling. An int model only adds and removes at the
  tail, so the eleven marks live for the whole screen and which one is lit is
  an ordinary binding on `index`.
- **The unlit marks are the accent at low alpha, not `@dividerColor@`.** That
  token is `#22base03` — a faint grey mark on the dark aurora, and nothing at
  all on the light one, where the unlit marks vanished and the track read as a
  single dash floating in space. The accent arrives already polarity-corrected
  through `Standby.inkStops`, so fading it is legible in both variants without
  a second token to keep in step.

`TrackHistory.record()` takes plain strings rather than reading the player back
out of scope, which is what lets `tests/laserbar/standby.qml` drive a five-deep
sequence — stepped back one, so the forward slot actually holds something —
without sitting through an album.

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
`qml/common/ArtPalette.qml` is the one reader, shared with the music card.
imagemagick quantises the cover to six buckets, and three steps turn those
into the four-colour ramp everything wears:

| | |
|---|---|
| `weigh()` | which buckets are worth having — **not** the four largest |
| the seat | the biggest bucket gets a slot anyway, and two of them when it is most of the sleeve |
| `characterise()` | each bucket as a colour you can paint with, keeping its own hue **and its own tone** |

**The ramp is four colours off the cover, not four shades of one.** There
used to be a fourth step, `harmonise()`, which folded every stop to within
26° of the dominant and laid them out on a fixed 0.50 → 0.70 lightness ramp,
on the argument that four unrelated hues are a swatch book rather than a
record. It cost more than it bought: a sleeve that is black with an electric
blue slash came back as four blues, and the thing that makes that sleeve
*that sleeve* — the black — had been thrown away before anything was drawn.

The discipline that replaced it is tonal rather than chromatic. The stops
carry the cover's own distribution, so they hold together because they **are**
the cover, not because they were folded onto one hue.

### Which four, and why not the four biggest

`weigh()` is the answer to a screen that kept coming out grey off covers that
are not.

The obvious rule — the four buckets covering the most of the frame — breaks
on most sleeves, because the colour of a record is usually a *minority* of
its pixels. A white sleeve with a fire on it quantises to 52% white, 24% grey
and 6% orange; a black one with a blue glow to 48% black, 29% near-black and
2.5% blue. Coverage gives every slot to the achromatic buckets and **throws
the only colour on the cover away**. Three covers in a row rendered as
greyscale screens that way.

So each bucket is scored, and the four best win:

| | |
|---|---|
| coverage | square-rooted — a colour covering a tenth of the frame is worth a third of one that fills it, not a tenth |
| chroma | max-minus-min on the raw channels, **not** HSL saturation: `#020101` is 33% saturated by that measure and black to the eye |
| lightness | a window that collapses at both ends, so near-white and near-black lose to anything with colour in it and still sort sensibly against each other |

The 0.05 chroma floor is what keeps a genuinely monochrome sleeve ordered by
coverage rather than by rounding noise; such a cover still comes out as four
greys, because `characterise()` leaves a neutral bucket neutral.

### The seat: what the cover is *made of*

Weight answers "what colour is this record". The other half of the question
is "and what is it mostly made of", and the blue sleeve above is where that
shows: weight alone returns four blues — correct about the colour, nothing
like looking at the cover, which is half pure black.

So the biggest bucket takes one of the four slots whatever its weight, and
**two of them past 55% coverage**. That second seat is the only way a
four-colour ramp can express proportion: a sleeve nine tenths of one tone
takes half the ramp with it, so half of whatever is drawn is that tone. The
same stop appearing twice is deliberate, not a bug.

| cover | ramp |
|---|---|
| black with a blue slash | blue, pale blue, slate, **black** |
| 90% black with a red insect | red, orange-red, **black, black** |
| white with a fire on it | orange, tan, dark brown, **near-white** |
| a greyscale photograph | four greys |

### `characterise()`: hue kept, tone kept, colour boosted

Each chosen bucket becomes a paintable colour without losing what it was:

- a **near-neutral** bucket (raw chroma under 0.09) stays neutral and stays
  where it is on the scale — only the last few percent at each end are
  clamped off, so `#000000` is still a mark on a wallpaper and `#FFFFFF` is
  still a surface. Inventing a hue for it would be a colour that is not in
  the artwork; lifting it to a mid-grey would be a different record.
- a **colourful** bucket keeps its hue exactly and gets its saturation pushed
  up — more so for the leading one. That boost is what lets a blue covering
  2% of the frame hold its own against the half of the sleeve that is black.
  Its tone is kept too, inside 0.30–0.78 so a 2px stroke in it still reads.

  The boost is the better of a multiple of what the bucket had and a floor
  that climbs with **chroma squared**. The floor is what a *second* colour
  needs: a cover with a cyan sky and a red shirt quantises the red to 66%
  saturation against the sky's 71%, and a multiplier alone left it visibly
  duller than the cyan beside it. Squaring keeps that same floor from
  inflating a sepia photograph into an orange one — the evidence of colour
  has to be strong before it climbs at all.

**A stop can therefore be near-black or near-white, and a consumer has to
know what it is doing with it.** `qml/common/ColorUtils.qml` holds the two
conversions, and the difference between them is the difference between
*seen* and *read*:

| | |
|---|---|
| `mark(c, light)` | decoration — a wave strand, a glow, the braid. A no-op on dark. On pale: saturation pushed hard, lightness barely moved. |
| `ink(c, light)` | text — a heading, the artist line, the temperature. On dark: lifted clear of the plate. On pale: deepened, because 11px of uppercase has a contrast floor to clear. |

Standby maps both once, into `markStops` and `inkStops`, rather than at each
of the dozen bindings. The aurora's fields and the music card's rings take
the raw stops and convert nothing: the dark ground is what the ramp is laid
out for.

**The light variant's mud came from using the text conversion for both.**
HSL darkening is what mud *is*: dropping lightness without adding chroma
walks a colour toward grey. A sleeve that is one vivid orange — `#F95C06` at
98% coverage — came out of it brown, and the wave off that record looked
nothing like the record. The same orange at 45% lightness and full
saturation still reads as a mark on cream; it just cannot be used for 11px
type, which is why there are two functions and not one compromise.

### How much colour, and how dark — `chromaMass` and `tone`

Two numbers alongside the ramp, summed over **all six** buckets and not just
the four that are kept: coverage-weighted chroma and coverage-weighted
lightness. 0.02 and 0.04 for a black sleeve with a red insect on it; 0.29 and
0.31 for a gold one.

Only the aurora reads them, and they are the difference between a screen that
is red and a screen that is **red and dark**. The dominant being red says
nothing about how much red is on the sleeve, so taken alone it painted a
90%-black cover as a wash of red across the whole screen. `tone` sets where
the ground sits in its range, and `chromaMass` how much of the fields'
declared opacity is actually spent — so a cover with almost no colour on it
gets a near-black ground with a small amount of red in it, and a poster gets
the picture it always had.

They are deliberately *not* part of the sweep. The stops travel across the
screen on a track change because there is a ramp for them to travel along; a
single number has nowhere to go, so the aurora eases its own copy over the
same 2.4 seconds.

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
The cards stay `@cardBg@` behind the 2px `@cardBorder@`, the same plate the
desktop clock and calendar widgets use, so text contrast never depends on how
bright a cover is. Each card takes a different stop as its accent, so the
headings, the temperature, the event times and the icons walk down the palette
from top to bottom: the column is a ramp without anything being painted.

### The light variant is a different picture, not a different palette

This is the one surface in the shell that cannot be themed by handing it
polarity-correct colours, because **it does not take a ground from the
palette at all** — it paints one out of the record. So it reads
`@themeIsLight@` (see `docs/theming.md`) and inverts:

| | dark | light |
|---|---|---|
| ground | the dominant hue at 3–10% lightness | the same hue at 88–95% |
| the three fields | full strength | a lighter touch at the same `chromaMass` |
| the left wash | black, so the cards have something quiet to sit on | **white**, same job |
| the wave | the stops as they are | the stops brought down by `ColorUtils.ink()` |
| the wave's lit core | near-white | near-black |
| the cards | `@cardBg@` at 70% | 93%, with a firmer edge — 70% cream over a pale album ground is a tinted rectangle, not a card |
| the column's ink, the artist line, the braid | the stops | `ink()` again, once, in `Standby.inkStops` |
| the sleeve's glow | the accent | `ink()` — but the grooves keep the raw accent, because they are cut into a record that is near-black in both variants |

Left alone, light was the worst of both: a near-black screen wearing
near-black ink, because `@clockColor@` is `base05` and `base05` in light is
`#403C3D`. The title of the track was invisible on it.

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
| **The music card** | Hidden for as long as the surface is UP (`surfaceUp`, not `shown` — see below), which stops `cava`, the 30Hz wave ring, the spin and the position poll. Every timer on that card is already gated on `visible`; taking the window down takes all of them with it. A card animating behind something nobody can see through is pure heat. |
| **The lock** | Wins. Standby hides itself when the lock engages. |
| **darkman** | Takes it down before restarting the shell at sunrise/sunset, and puts `mode default` and `hide_cursor 0` back itself. |

`surfaceUp` and not `shown` for the music card, and the distinction is the
same one the fade is built on: `shown` means *this screen owns the keyboard
and sway's mode*, `surfaceUp` means *this screen is on the glass*. `shown`
flips the instant you touch the mouse, which used to put the card's window
back up — a map, a `cava`, a 30Hz ring and a spin, all starting at once —
inside the 320ms the screen above it was still dissolving. The control panel
stays on `shown`, deliberately: its gate is about who owns the mode, and
standby gives that back at `shown`.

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

### The surface goes up before the picture does

Mapping a 2880x1800 layer surface costs two spikes, and neither of them
belongs in a dissolve. Measured with `QSG_RENDER_TIMING=1` over the render
fixture at panel resolution, against 14ms for an ordinary frame:

| | |
|---|---|
| at the map | ~55ms, nearly all `sync` — the scene graph for the whole screen, the column's glyph atlases, the album texture |
| ~120ms later | ~50ms, nearly all `render` — the pipeline for every material on the surface, built the first time that material is drawn |

Both used to land inside the first fifth of the fade-in. A 900ms animation
that begins by dropping half a dozen frames reads as lag for its whole
length, however smooth the rest of it is — which is exactly what "the fade is
a bit laggy" was.

So the window is raised at once and the picture is held at `warmOpacity` for
**320ms** before the fade starts. Both spikes land against a window nobody
can see through, and the fade then runs at a flat 2–3ms of render per frame.

`warmOpacity` is 5% and **not zero, nor nearly zero**: Qt skips a subtree
whose *effective* opacity is under 0.001, and effective is the trap — the
opacities multiply, so a warm frame at a thousandth puts the aurora's fields
(0.2 of their parent) under the line and leaves their pipelines to be built
in the fade after all. The spike then moves later and grows: 50ms at 5%,
100ms at 1.2%.

### Focus mode is cleared as a reset, not as a movement

`takeDown()` does not clear it. Clearing focus mode starts a 620ms layout
animation — the sleeve, the wave's span and the words all travelling back to
where they sit with the column up — underneath a 320ms dissolve. In full
view, that reads as the picture collapsing rather than as the screen leaving:
dismiss the screen while the record has the whole width and it would **walk
back to the widget position as it faded**.

So the reset happens when the linger expires and nobody can see the surface,
with the `Behavior on focusT` disabled (`clearFocus()`), and again on the way
back up — which covers the one race between them, a reveal landing inside the
third of a second the last surface is still fading.

The two fade directions are deliberately different lengths:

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
