# Multiple outputs

Two separate things: who decides the *layout* (kanshi), and which outputs the
shell's surfaces appear on (one Nix option, read in `qml/shell.qml`).

## The layout: kanshi

`modules/features/desktop/kanshi.nix`, enabled by default with sway. It speaks
`wlr-output-management`, watches hotplug, and applies the first profile whose
outputs are all present. Plugging the screen in is the whole interaction.

The profiles live in that file. Today:

| profile      | layout                                                  |
| ------------ | ------------------------------------------------------- |
| `docked-aoc-hdmi-a-1` | AOC on HDMI at 144Hz, at the origin; laptop centred below it |
| `docked-aoc-dp-{1..4}` | same layout, 180Hz, when it arrives over DisplayPort |
| `undocked`   | laptop alone at the origin                              |

Five things about it that are easy to get wrong:

- **Positions are logical pixels, after scale.** `eDP-1` is 2880x1800 at
  scale 2, so it is 1440x900 wide as far as `position` is concerned. Centring
  it under a 2560-wide screen is `x = (2560 - 1440) / 2 = 560`, not
  `(2560 - 2880) / 2`.
- **State the mode, or you get the EDID's preferred one.** The AOC's preferred
  mode is 60Hz. A 60Hz screen next to a 120Hz one is most of what "the second
  monitor feels laggy" turns out to be. `mode` is not cosmetic.
- **The refresh ceiling belongs to the cable, not the monitor.** The
  Q27G42XE's panel does 180Hz, but 2560x1440@180 at 8bpc exceeds HDMI 2.0's
  usable bandwidth, so the EDID it presents over HDMI offers **144.001Hz max**
  — `wlr-randr` lists no 180 mode there at all, and asking for one makes
  kanshi fail the whole profile rather than round down. 180 needs
  DisplayPort, which on this laptop means USB-C into a Thunderbolt port (DP
  alt mode). Hence one profile per port, each with the rate that port can
  carry: `docked-aoc-hdmi-a-1` at 144, `docked-aoc-dp-{1..4}` at 180.
  `eDP-1` tops out at 120 and is already there.
- **The DP connector index is not fixed.** Which `DP-n` a USB-C cable shows up
  as depends on the port and what else is attached, so all four are covered
  and exactly one can match at a time. Check which one actually fired with
  `journalctl --user -u kanshi`.
- **Criteria are output names.** wlroots builds a description as
  `"<make> <model> (<name>)"` — it carries the connector too, so matching on
  the description buys nothing over the name and is longer to get wrong. Cost:
  moving the screen to another port needs another profile. Add one rather than
  widening the existing criteria.

Order matters: the first profile whose outputs are *all* connected wins, so the
laptop-only profile has to be last or it would always match.

`wdisplays` is still installed and still works for trying a layout out by hand
— but whatever it does is gone at the next hotplug, because kanshi reapplies.
Settle on a layout there, then write it into the profile.

### `swaymsg reload` wipes the layout

Reloading sway re-runs the config, and because nothing in it describes the
outputs, sway resets every head to its default: all of them in a row along the
x axis in connection order. The AOC drops from *above* the laptop to its
*left*. kanshi does not react - nothing was plugged or unplugged, so its
matched profile has not changed - and the layout stays wrong until the next
hotplug.

The fix is to re-apply it by hand after any reload:

```
kanshictl reload
```

`$mod+Shift+r` does both (and also kicks the wallpaper sync — see
`docs/wallpaper-pool.md`), so the only way to hit this is reloading from a
terminal. `systemctl --user restart kanshi` works too, and is what to reach
for if kanshi itself is the thing you changed.

## The workspace strip, with two screens

`LaserBar.workspacesFor()` returns **every** workspace with windows, on every
output — not just the bar's own. It used to filter, which was right when the
bar was replicated per screen; with the bar pinned to `eDP-1` that same filter
made workspaces living on the external monitor appear *nowhere at all*.

So nothing is dropped and the ones elsewhere are marked, with a rounded tick
along the bottom edge of the cell:

| cell                       | mark                      |
| -------------------------- | ------------------------- |
| on this bar's output       | nothing                   |
| on another output, shown there | tick at full ink      |
| on another output, parked  | tick at 45%               |
| focused (one, globally)    | the group's accent wash   |

Three things that are easy to get wrong here:

- **`focused`, not `active`.** The strip read `w.active` back when it was
  per-output, because `focused` means active *and* on the focused monitor and
  a bar on a second screen would never have highlighted anything. One bar
  showing every output inverts that: `active` is true of one workspace **per
  output**, so two cells claim the highlight — and `accentFromX` takes the
  first match, so it doesn't even look like a bug, the wash just lands on the
  wrong cell.
- **Sort by number.** Sway's IPC lists workspaces grouped by output, so the
  external screen's clump at the end and the strip reads `1 2 4 6 9 10 3`.
  Named workspaces report number `-1` and go last.
- **Don't call a delegate role `visible`.** That's `Item`'s own property; a
  `required property bool visible` on the cell shadows it and hides every cell
  the role says false for. The role is `displayed`.

`tests/laserbar/ws-remote.qml` is the render fixture for all three tick
states. Note the harness needs `python3` on PATH, which the profile does not
install — `nix shell nixpkgs#python3 -c ./scripts/laserbar-preview.sh ...`.

The tick's y is **measured, not guessed**: the number sits at y 21 with a 12px
face and bottoms out around 32, and the capsule's black outline eats the cell
from about 37. The first attempt at `bodyHeight - 3.4` merged into that outline
and read as a thicker border under one cell. `bodyHeight - 4.8` is clear of
both.

Two outputs is all this encoding carries. A third screen would need something
that distinguishes *which* elsewhere — a per-output glyph, or colour, which the
strip currently avoids on purpose (it is monochrome ink on the plate, and a
second hue reads as a status light rather than a location).

## Which output the shell is on

`ogama.desktop.laserbar.primaryOutput`, set in the host's `_toggles.nix`
(`"eDP-1"` on `personal`). It is substituted into `qml/shell.qml` as
`@primaryOutput@`, which resolves it against the live `Quickshell.screens` once
and hands the result down:

- the resolved `ShellScreen` to `Clock`, `Music`, `Calendar`, `StatusPanel` and
  the wallpaper *picker*, each of which binds it to its `PanelWindow.screen`;
- the resolved **name** to `LaserBar.barOutput` and
  `ControlPanel.targetScreen`, which filter their own `Variants` over
  `Quickshell.screens` — both are per-screen internally and need a name, not an
  object.

An empty value, or a name that is not currently connected, falls back to
`Quickshell.screens[0]`. That is what the render fixtures in `tests/laserbar/`
get (they instantiate the components directly and set none of this), and it is
why unplugging the laptop panel moves the shell instead of leaving it on a
surface that no longer exists. The resolution is a plain binding, so hotplug
re-resolves it for free.

**Two things ignore `primaryOutput`, deliberately.**

- `Wallpaper`'s background does its own `Variants` over `Quickshell.screens`.
  A screen with no wallpaper is a black rectangle, so it is worth the second
  layer surface. Everything the image needs — `pathA`/`pathB`, the transition
  type, the picker's choice — lives on the `Scope` above the `Variants`, so the
  copies stay in step by property binding: same image, same wipe, same moment.
  Its *picker* does not replicate: it takes keyboard focus exclusively, and
  two of them would fight over it.
- `Lock` covers every output, because `WlSessionLock` is per-output by protocol
  and a lock that missed a screen would not be a lock.

Everything else is pinned on purpose. The bar is two continuously animated
layer surfaces with their own shaders while it is revealed, and a second copy
on a monitor you are not looking at is that cost again for nothing. The
workspace strip is the only part that was ever genuinely per-output, and
`LaserBar.workspacesFor()` still takes a screen name, so widening this later
stays correct.
