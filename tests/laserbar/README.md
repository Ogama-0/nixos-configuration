# Laser bar render fixtures

This repo has no unit-test framework. The laser bar is verified instead by
rendering it for real and asserting on pixels:

    scripts/laserbar-preview.sh tests/laserbar/<fixture>.qml /tmp/out.png [battery]
    scripts/laserbar-probe.sh /tmp/out.png <x> <y> <w> <h> --dominant g 18

`laserbar-preview.sh` evaluates the themed `widgets-dark` tree out of the
**working tree** with `nix eval` (not the installed `~/.config` copy, which is
whatever the last home-manager switch produced), drops the fixture in as
`shell.qml`, runs nested sway on the wlroots headless backend, reveals the bar
over its IPC, and screenshots with `grim`.

Each fixture instantiates as little as possible, so a probe failure points at
one component.

Battery is pinned through `LASERBAR_FAKE_BATTERY` so the beams always collide
at the same x; without it the collision moves with the real charge and every
probe becomes machine-dependent.

## The other half: logic fixtures

Pixels cannot answer every question. Whether `normalize()` folds
`+33 6 76 72 48 57` onto `076-724-8570` can only be seen on screen by drawing
the answer as text and probing a glyph, which asserts on the font as much as
on the code.

Quickshell runs under `QT_QPA_PLATFORM=offscreen` and `console.log` reaches
stdout, so a fixture can simply say what it found:

    scripts/qml-logic-test.sh tests/laserbar/<fixture>.qml <SENTINEL>

The fixture prints the sentinel only when every case passed. The runner kills
quickshell the moment it appears, so a green run costs a fraction of a second;
a fixture that never prints costs the full timeout, which is the right way
round — failure is the slow path.

On failure the whole captured output is printed. A fixture that failed to load
prints no sentinel either, and that output is where the QML import error is.

## Surfaces that are not the bar

`standby.qml` renders the idle now-playing screen (`docs/standby-screen.md`).
It hands `Standby` a stand-in player object rather than an MPRIS source,
because the nested session has no bus to put one on, and sets `remote: true`
so the wave reads `remoteLevels` instead of `cava` — there is no pipewire in
there, and a fixture that depended on one would render a flat wave and call
it a pass.

Its `artUrl` points at a real image in `assets/`, and at that one
deliberately: three quarters of it is pure black with one warm patch. Sorted
by coverage its four stops come back black, near-black and two greys, which
is the whole case `ArtPalette.weigh()` exists for — so a grey render of this
fixture is a regression, not a dark cover. Run it in **both** variants
(`LASERBAR_VARIANT=light`): light is a different picture here, not the same
one in other colours.

Two things on that screen are animations a single screenshot cannot see — the
fade and the collapse. Both can still be rendered by giving the fixture its
own clock: `laserbar-preview.sh` reveals one second after the shell loads and
grims one second after that, so a `Timer { interval: 1900 }` that calls
`standby.takeDown()` puts the screenshot about 100ms into the fade-out. That
is how "focus mode must not unwind under the fade" was checked.

It is also worth running the entry the script calls `real`:

    scripts/laserbar-preview.sh real /tmp/out.png

That renders the GENERATED `shell.qml` instead of a fixture, which is the
only way to find out whether the thing that actually runs loads at all. It
is how the standby screen's first three load errors were found — a
fractional `font.pixelSize` (it is an int), a property shadowing a FINAL one,
and an unqualified write inside a signal handler. `qmllint` reported none of
the three.
