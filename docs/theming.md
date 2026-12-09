# Theming: one palette, two variants, darkman

Every colour on the `personal` desktop comes from **one file**,
`lib/palette.nix`, and gets rendered twice — once dark, once light.
`darkman` picks which rendering is live and swaps it at sunrise and sunset.

There is no Stylix. It used to generate all of this from a wallpaper; it was
removed deliberately (`docs/superpowers/specs/2026-10-14-drop-stylix-runtime-theming-design.md`
says why). Nothing in the repo derives colours from an image any more, so a
colour you want changed is a colour you edit by hand, in one place.

## Where everything lives

| File | Job |
|---|---|
| `lib/palette.nix` | **THE place to change colours.** Plain `#RRGGBB`, three groups per variant: `ui`, `terminal`, `status` |
| `lib/theme-colors.nix` | Shim that strips the leading `#` from `ui`, because QML wants `#AARRGGBB` and consumers prepend their own alpha byte |
| `lib/qml-theme.nix` | The `@token@` → colour substitution table for all Quickshell QML |
| `lib/alacritty-colors.nix` | Renders `terminal` as the two `colors.toml` files |
| `lib/helix-auto-theme.nix` | The two `auto.toml` bodies — helix is the one app that does *not* follow ANSI |
| `lib/zellij-theme.nix` | The two zellij themes, which need true colour rather than ANSI slots |
| `lib/quickshell-tree-link.nix` | Repoints `~/.config/quickshell/widgets` at one of the two trees |
| `modules/features/desktop/darkman.nix` | The switch itself: six dark/light script pairs, plus the timezone sync |
| `modules/features/desktop/gtk.nix` | GTK plumbing, with the keys darkman owns deliberately left unset |
| `lib/timezone-coords.nix` | Lat/lng per timezone, shared with the greeter |

## Who follows what

Not everything reads the same group, and that split is the thing most likely
to surprise you:

- **`ui`** → the Quickshell bar, widgets, control panel and lockscreen, the
  greeter, SwayOSD, vicinae. Via `theme-colors.nix`. Follows the base16 slot
  convention (`base00` darkest ground → `base07` lightest text,
  `base08`–`base0F` accents), and consumers assume those *roles*. Changing a
  slot's value is fine; swapping its role will look wrong everywhere.
- **`terminal`** → alacritty, and through alacritty most TUIs (bat, yazi, …),
  because they draw with the terminal's own ANSI colours.
- **`status`** → the oserv status widget's up/degraded/down/muted semantics.
  Deliberately *not* base16 slots: the two palettes disagree about where each
  hue lives, and several light slots fail their contrast floors outright.
- **`accent`** → **the desktop's second colour, everywhere except the bar.**
  The panel's zone dividers, the notification wire and the toasts, the
  calendar's selected day, a toggle that is on, the messages you sent, the
  clock's temperature. One value per variant, and `lib/qml-theme.nix` fans it
  out to `@uiAccent@`, `@tempColor@`, `@msgAccent@` and `@accentLineColor@` —
  so this is the single line that recolours the chrome.

  Deliberately *not* a base16 slot, for the same reason `status` is not: the
  accent is `base0D` in dark (`#008DF8`, the blue the mako border and vicinae
  already use) and Horizon light puts a **crimson** at `base0D`. It is the one
  slot whose hue flips between the variants, and red on a control reads as an
  error rather than as chrome. Light instead takes `#0B3D91`, which is
  `light.terminal.normal.blue` reused rather than invented — already measured
  at 9.0:1 on the cream ground, and 8.1:1 on the composited sheet.

  Note it is **dark where dark's is bright**, which is why `@onAccentInk@` is
  `base00` in *both* variants: black on the bright blue, cream on the navy.

- **`@greenColor@` (base0B) is the BAR, and only the bar.** The two beams, the
  collision and the capsules. It is read straight from `ui` and does not come
  through `accent`, so recolouring the desktop leaves the bar alone — which is
  the point. Do not reach for it in a panel or a notification; use
  `@uiAccent@`.

- **`accentLine`** → the accent drawn as a **stroke** rather than a fill: the
  notification wire, the toast's life bar, the centre's group edge, the
  SwayOSD level. Reaches QML as `@accentLineColor@` and GTK via
  `swayosd-style.nix`. **Equal to `accent` in both variants now**, and kept as
  its own name because its consumers are named for it.

  It was a genuinely different value while the accent was green, and that is
  worth knowing before you collapse it: thin-line contrast is a different
  measurement from filled-badge contrast, and light failed the first. base0B
  there is `#94E1B0`, fine behind dark ink on a badge and **1.24:1** as a 3px
  line on the sheet — the wire and the life bar were painted correctly and
  could not be seen. Blue clears the 3:1 stroke floor in both variants
  (5.8:1 dark, 8.1:1 light), so the split is no longer needed. Reintroduce it
  the moment the accent becomes a colour that cannot do both.

  The light value is measured against `#F0E4E1`, the composited sheet. If you
  change `base00` or the `@sheetBg@` alpha, this is one of the numbers that
  has to be re-measured; `LASERBAR_VARIANT=light scripts/laserbar-preview.sh
  tests/laserbar/panel-toasts.qml` is the render that shows it.
- **helix** is the exception to "TUIs follow the terminal" — it gets real
  themes (`horizon-dark` / `onelight`), because `term16_*` only reaches the 16
  ANSI slots and loses all syntax nuance.
- **zellij** is the other exception — it paints its chrome in true colour, so
  it has to be told explicitly, and it takes its ground from `ui` but its
  light accents from `terminal`.

Not covered at all: the swaylock module keeps its own hardcoded colours and
does not switch.

## How a switch actually happens

1. `darkman` decides the mode from lat/lng. It does **not** use geoclue —
   `usegeoclue: false`, and `darkman.nix`'s `darkmanTimezoneSync` activation
   script derives coordinates from `/etc/localtime` instead, writing
   `~/.config/darkman/config.yaml` on every switch. That makes the mode follow
   `time.timeZone`, which is what you actually change when you travel.
2. On transition it runs six scripts per direction:
   - **alacritty** — `install` the right `colors.toml`. Alacritty live-reloads.
   - **helix** — `install` the right `auto.toml`, then `pkill -USR1` helix.
   - **zellij** — `install` the right `auto.kdl` (for *new* sessions) **and**
     `zellij action set-<mode>-theme` for every *running* one.
   - **gtk-theme** — three `dconf write`s: `color-scheme`, `gtk-theme`,
     `icon-theme`.
   - **swayosd** — `install` the right `style.css`, then `try-restart`
     `swayosd.service`: GTK reads its stylesheet once, at startup. Safe to
     restart bluntly, unlike quickshell-widgets below - this daemon holds no
     session lock and nothing worth keeping.
   - **quickshell-theme** — repoint the `widgets` symlink at
     `widgets-dark`/`widgets-light`, then restart `quickshell-widgets.service`
     **unless the session is locked**.

     The restart is gated, and the gate is not optional. `quickshell-widgets`
     hosts the session lock, so restarting it while that lock is up destroys
     the lock surface; `ext-session-lock-v1` forbids sway from unlocking when
     the client dies, so sway paints a solid red screen that takes no input
     and the machine needs a power cycle. It used to do exactly that on every
     resume that crossed sunrise or sundown. The script asks
     `quickshell ipc -c widgets call lock isLocked` and restarts only on an
     exact `false` — fail closed, because an un-restarted shell costs a stale
     palette and a wrong guess costs a reboot. The relink still happens, and
     the lock restarts the shell itself 500ms after a successful unlock, so
     the deferred case fixes itself. See
     `docs/superpowers/specs/2026-11-23-session-lock-robustness.md`.

Force a mode by hand while testing:

```
darkman get          # current mode
darkman set dark     # or light
darkman toggle
```

## The rule that explains most of this code

**Anything darkman rewrites at runtime must NOT be managed by
`xdg.configFile`.** A managed path is a read-only symlink into the Nix store,
and darkman cannot replace it. Every module that participates has a comment
saying so, because each one learned it separately:

- `alacritty.nix` seeds `colors.toml` **only when missing**, from an
  activation script rather than `xdg.configFile`.
- `helix.nix` does the same for `themes/auto.toml`.
- `zellij/default.nix` leaves `themes/` unmanaged for the same reason.
- `swayosd.nix` seeds `swayosd/style.css` only when missing, and points
  `services.swayosd.stylePath` at that unmanaged path rather than at a store
  file - the path is baked into the unit at build time, so it has to be one
  darkman can keep rewriting underneath it.
- `darkman.nix` keeps `services.darkman.settings = { }` **on purpose** —
  home-manager's own darkman module manages `darkman/config.yaml` via
  `mkIf (cfg.settings != {})`, so a single setting there would turn the file
  darkman must write into a store symlink.
- `gtk.nix` declares neither `gtk.theme` nor `gtk.iconTheme`, and never sets
  `color-scheme`: home-manager's gtk module writes both `settings.ini` and the
  dconf keys, so every activation would stomp whatever mode darkman last
  selected. darkman owns all three keys.
- The `quickshell/widgets` symlink is made by an activation script, not
  `xdg.configFile`, and only *when it is not already a symlink* — darkman owns
  which tree it points at, and relinking unconditionally would drop a daytime
  desktop onto the dark tree and force a second restart on every switch.

The mirror-image rule: seeding must be conservative. Seeding
unconditionally (rather than only-when-missing) hands a daytime desktop the
dark theme on every `switch` until darkman's next run corrects it.

## Changing a colour

1. Edit `lib/palette.nix`. Nothing else.
2. `nix flake check` — then see *Validating a change* below, because that
   check is much weaker than it looks.
3. `home-manager switch`, then `darkman toggle` twice to see both variants.

## Adding a new app to the theme

1. Render its colour file from `palette.nix` in a new `lib/<app>-*.nix`.
   Take the values from the palette; never re-type a hex code.
2. Seed it from the app's own module with an activation script, **only if the
   file is missing**, and leave the path unmanaged.
3. Add a `darkModeScripts.<app>` / `lightModeScripts.<app>` pair in
   `darkman.nix` that installs the right file.
4. If the app caches the theme in memory, add a reload. Check what signal it
   actually honours — and see the `comm` trap below before writing a `pkill`.

## Adding a QML token

Add it to **both** lists in `lib/qml-theme.nix`, and give it a
default. `modules/features/desktop/greeter.nix` and the lockscreen variant call the
same function and render almost none of these components, so a *required*
argument breaks both callers.

Two token rules that cost real time:

- **`replaceStrings` takes the first match, so a duplicated token name is
  silently dead.** `@sheetBg@` is named that and not `@panelBg@` precisely
  because `@panelBg@` already existed for `StatusPanel`; the sheet quietly
  inherited the older token's value for one commit.
- **Several values cannot be derived from `colors` alone** and are passed
  per-variant from `quickshell/default.nix` instead: `capsuleFill`/
  `capsuleInk`, `onAccentInk`, `sheetBg`, the status colours. The reason is
  always the same — `base00` is pure black in dark but the *cream ground* in
  light, so "ink" is `base00` in one variant and `base07` in the other. One
  fixed slot cannot mean the same thing in both.

### `@themeIsLight@`, the one token that is not a colour

It substitutes the QML literal `true` or `false`, and it exists for exactly
one surface: **the standby screen builds its own ground out of the album art**
(`qml/standby/AuroraBackground.qml`) rather than taking one from the palette,
so no colour it is handed can tell it which way up the desktop is. Light is
not a different palette there, it is a different picture: a pale ground, the
album's colours brought *down* onto it instead of lifted off a near-black
one, and a near-black wave core where dark has a near-white one.

**It is not a general escape hatch, and reaching for it is almost always the
wrong answer.** A surface whose polarity shows up only in its colours takes
polarity-correct colours and asks nothing — that is the whole design of this
file, and `@onAccentInk@` and `@capsuleFill@` are what it looks like when
done properly. Use this only where a surface genuinely has to be two
*designs*, as the lockscreen already is with `LockDark`/`LockLight`.

The conversions that *are* shared live in `qml/common/ColorUtils.qml`:
`mark(colour, light)` and `ink(colour, light)` take an album stop and put it
on the ground it will be seen (decoration) or read (text) against. A caller
hands every colour through one of them unconditionally rather than writing
`light ? x : y` at thirty call sites and forgetting one.

They are two functions on purpose. Text needs contrast, which on a pale
ground means darkening — and HSL darkening without added chroma is exactly
how a vivid orange becomes brown. Decoration needs none of that, so it keeps
the cover's own lightness and gains saturation instead. One compromise used
for both is a muddy wave or illegible headings, depending which way it
leans.

## Gotchas already paid for

**A green `nix flake check` does not mean your QML evaluates.** `flake check`
only shallow-checks `homeConfigurations` — it never forces the generated
`xdg.configFile` *text*, which is where every `@token@` substitution happens.
Force it explicitly:

```
nix eval --raw .#homeConfigurations.personal.activationPackage.drvPath
```

**An un-`git add`ed file makes that check green against a tree without it.**
Flakes copy only tracked files into the store. A new `lib/*.nix` you
have not staged is simply absent from the evaluation, so the check passes by
testing the old tree. `git add` before you believe a result.

**`pkill -x <name>` silently matches nothing when the comm is truncated or
wrapped.** darkman's helix reload matches `'(\.hx-wrapped|hx)'` because the
nixpkgs wrapper means `comm` is *not* `hx` — a bare `pkill -x hx` matches
nothing and reports success. Same trap as the process-exporter matchers in
`docs/adding-a-server-service.md`. Every such reload also ends in `|| true`:
"no instance running" is the normal case and must not surface as a failed
transition.

**Qt apps that never read `QT_QPA_PLATFORMTHEME` stay dark forever.** Without
it the app never asks the portal for the colour scheme, so it ignores darkman
entirely. `display/vicinae.nix` sets `QT_QPA_PLATFORMTHEME=gnome` on its
systemd service for exactly this; it needs no darkman script, because Qt then
follows the portal's `SettingChanged` live.

**zellij needs telling twice.** `auto.kdl` only decides what a *new* session
starts in — and zellij picks that by asking the terminal for its background
over OSC 11, falling back to its built-in radioactive-green theme when no
answer arrives. Running sessions need the separate `zellij action
set-<mode>-theme` call, one per session. A session started before the last
switch still holds the old config and will refuse, hence `|| true`.

**`ln -sfn` is not enough for the widgets symlink.** Against a *real*
directory it creates the link *inside* it (`widgets/widgets-dark`), leaving
`quickshell -c widgets` unable to find `shell.qml` — which is exactly the
state a machine is in the first time the dark/light split is applied.
`quickshell-tree-link.nix` handles that, and *moves aside* rather than deletes
anything that is not a symlink.

**"Failed to create wl_display" after a switch is a stale systemd user
environment, not a QML bug.** The user manager is still holding the old
session's `WAYLAND_DISPLAY`. Fix the environment, don't debug the QML.

## Contrast: measured, but not enforced

The light values were picked against a measured floor — `>= 7:1` (WCAG AAA)
for `light.terminal` against its own ground, `3:1` for filled status bands and
`4.5:1` for the 11px latency column. Every ratio in `palette.nix`'s comments
was computed by hand at the time.

**Nothing re-checks them.** This repo has no test suite (see
`tests/laserbar/README.md`), so a low-contrast pick ships silently. If you
change a light value, re-measure it by hand.

Why the alphas are what they are, since they interact with contrast: the
control-panel sheet is nearly opaque in both variants because at 80% a bright
window underneath read straight through and sat behind the notification text.
In dark it uses `base01` rather than `base00` — a 94%-black sheet on a black
wallpaper has no edges, and the panel vanished leaving its own dividers
floating in space.

## Validating a change

```
# 1. stage the files you touched - flakes ignore untracked ones.
#    Name them; this tree usually holds unrelated in-progress work,
#    so `git add -A` would sweep that in too.
git add lib/palette.nix

# 2. the real check: forces the generated configFile text
nix eval --raw .#homeConfigurations.personal.activationPackage.drvPath

# 3. switch, then see both variants
darkman toggle
darkman toggle
```

For the bar and panel specifically, render them rather than eyeballing the
live desktop — `tests/laserbar/README.md` and `docs/adding-a-bar-widget.md`
cover the headless harness, which evaluates the themed tree out of the
**working tree** instead of whatever the last switch produced.

## Related

- `docs/superpowers/specs/2026-10-14-drop-stylix-runtime-theming-design.md` —
  why Stylix went away and what replaced each thing it did.
- `docs/superpowers/specs/2026-09-29-auto-theme-switch-design.md` — the
  original darkman design.
- `docs/adding-a-bar-widget.md` — the token table from a widget author's side.
- `docs/greeter.md` — the greeter renders the same QML through the same
  `qml-theme.nix`, but with store paths, because the greeter user cannot read
  `/home`.
