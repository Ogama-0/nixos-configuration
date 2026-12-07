# The wallpaper pool

The desktop wallpaper is picked at random from a *pool* of images, re-rolled
every ten minutes and on demand (`Super+w` opens the picker,
`quickshell ipc -c widgets call wallpaper next` skips). Which pool depends on
the darkman variant, so a dark wallpaper never shows up under the light theme.

The pool used to be `assets/wallpaper/{dark,light,both}`, committed into the
flake. It is now a mirror of three Immich albums on `oserv`, kept locally by a
user timer. Adding a wallpaper is adding a photo to an album in the Immich web
UI — no commit, no rebuild, no binary in git history.

## The picker

`Super+w` opens a **deck**: the pool fanned across the bottom of the screen,
nine or so images deep, each tucked behind its inner neighbour, with the
candidate drawn full bleed above it. The point of the full-bleed copy is that
a wallpaper cannot be judged at thumbnail size — these are photographs, and at
200×130 every sunset is the same sunset.

| Key | What it does |
|---|---|
| `←` `→` (or `↑` `↓`) | move the cursor; wraps at both ends |
| `Tab` / `Shift+Tab` | the same, forwards and back |
| `Home` / `End` | first / last image in the pool |
| `Enter`, or a click on any card | keep what is on screen and close |
| `Esc` | close and change nothing |
| click anywhere else | same as `Enter` |

Things that are deliberate:

- **Browsing is not changing.** The picker draws its own copy of the
  candidate and never touches the desktop until you commit, so `Esc` is just
  closing a window — there is nothing to wind back, and a shell that died
  mid-pick cannot leave the wrong wallpaper up. The flip side is that
  clicking away **keeps** the pick rather than reverting it: by then you have
  been looking at the result full size for as long as you liked.
- **The commit does not transition.** You have already seen the image, so the
  background is swapped straight to it. Running the 1200 ms transition on
  commit instead flashes the *old* wallpaper the moment the picker closes and
  then crossfades away from it, which reads as the pick having failed.
- **The crossfade between candidates is a plain fade**, where the ambient
  change picks randomly between fade, wipe and iris. Those are right once
  every ten minutes and wrong on every keypress.
- **The ten-minute re-roll is suspended while the picker is open**, or it
  would swap the desktop out from under a deck whose cursor is elsewhere.
- **Only the neighbourhood is decoded.** Cards more than ~6 from the cursor
  have no `source` at all, and the rest decode at the size they are drawn.
  A pool of fifty 4K images decoded on open would stall the compositor.
- **The counter is the only orientation available.** The sync names files
  `<uuid>.jpg`, so there is no title to show; the badge beside it is the album
  the image came from, read back off its directory.

There is no line, rail or beam under the deck, and that is a decision rather
than an omission — three versions had one and each was a liability. See the
header comment in `qml/desktopwidgets/Wallpaper.qml`.

## The shape of it

```
Immich albums on oserv            immich-wallpaper-sync.timer (every 6h)
  "Wallpaper Dark"      ──┐
  "Wallpapers Light"    ──┼──►  ~/.local/share/wallpapers/{dark,light,both}
  "Wallpapers"          ──┘                    │
                                               │  @wallpaperRoots@
                                               ▼
                           qml/desktopwidgets/Wallpaper.qml  (find, at startup)
```

Three pieces, and the seam between them is one option:

- **`modules/features/desktop/immich-wallpaper.nix`** owns the sync: the album
  names, the cache directory, the systemd user service and timer. It sets
  `ogama.desktop.laserbar.wallpaperRoots`.
- **`modules/features/desktop/laserbar/default.nix`** declares that option and
  renders it into `@wallpaperRoots@` per variant. Its *default* is the old
  in-repo tree, so with `immichWallpaper.enable = false` the pool goes back to
  `assets/wallpaper/` and nothing else changes.
- **`qml/desktopwidgets/Wallpaper.qml`** scans those absolute paths with
  `find`. It has no idea Immich is involved, which is the point.

Each variant scans **two** roots: its own and `both`. So `Wallpapers` is the
album for images that work under either theme, and it is unioned into both
pools rather than being a third one.

## The API key

In `sops/laptop.yaml` as `immich_api_key`, decrypted to
`~/.config/sops-nix/secrets/immich_api_key` by the home-manager `sops-nix.service`.
It needs **four** permissions, all read-only:

| Permission | Endpoint | Why |
|---|---|---|
| `album.read` | `GET /api/albums` | resolve album names to UUIDs |
| `asset.read` | `POST /api/search/metadata` | enumerate an album's assets |
| `asset.download` | `GET /api/assets/:id/original` | the image bytes |
| `asset.view` | `GET /api/assets/:id/thumbnail` | the preview fallback |

`asset.read` is the non-obvious one and it is **version-dependent**. Older
Immich embedded the asset list in `GET /api/albums/:id`, so `album.read` alone
was enough; on 3.4.2 that key is gone from the response and enumeration has to
go through the search endpoint, which is guarded by `asset.read`. If this ever
starts failing with `jq: Cannot iterate over null`, that is the regression
coming back the other way.

`album.download` sounds relevant and is not — even the bulk zip route
(`POST /api/download/archive`) is guarded by `asset.download`.

Nothing on that list can write. A leaked laptop key reads the library and
cannot alter a single photo.

## Running it by hand

```
systemctl --user start immich-wallpaper-sync      # sync now
systemctl --user status immich-wallpaper-sync     # did the last one work
journalctl --user -u immich-wallpaper-sync -n 50  # why not
systemctl --user list-timers immich-wallpaper-sync
```

`$mod+Shift+r` runs the first of those as its last step, after
`swaymsg reload && kanshictl reload` — so the key that reloads the session
also pulls anything new out of the albums without waiting for the six-hour
timer. It is chained with `;` rather than `&&` so it still runs on a machine
where kanshi is not up, and it *blocks* while the sync works, which is a few
seconds with nothing new and longer with a fresh album.

## Things that are deliberate

**Asset ID is the filename.** `<uuid>.jpg`, not the original name. That makes
the diff a set operation on names: what to download is "ids in the album with
no file", what to prune is "files with no id in the album". No checksum store,
and renaming a photo in Immich does not re-download it.

**Everything is converted to JPEG on the way in.** Immich serves whatever the
camera produced, and `Wallpaper.qml`'s `find` only matches
jpg/jpeg/png/webp — so a HEIC original would download successfully and then be
invisible to the scan, which is a maddening failure to debug. One `magick` pass
normalises the format, downscales to `maxGeometry` (default 4K, shrink-only),
and `-strip`s EXIF — which for phone photos includes the GPS tag of wherever
the picture was taken.

**A failed album never prunes.** Rename an album in Immich and the sync logs a
warning and leaves that directory exactly as it was. The alternative —
treating "album not found" as "album is empty" — would delete the whole local
pool on the next tick, and the first symptom would be a black desktop hours
later with nothing to point at. Same for a failed enumeration.

**But the unit still goes red.** A missing album or a bad key sets a failure
flag and exits non-zero *after* trying every album. Without that the sync
would report success while syncing nothing, and the desktop would look fine
because it is still showing the last pool that worked — the kind of silent
breakage you find weeks later.

**The enumeration is paginated** even though these albums hold a few dozen
images. `size` is capped server-side, so an album that grew past the cap would
sync only its first page and then prune everything else as "no longer in the
album" — a data-deleting bug that looks like a working sync.

**`curl` is not `-f`.** `-f` discards the response body, and for this API the
body is the only thing that names the missing permission; the status code alone
is an unexplained 403.

**The sync pokes the shell, but only when something changed.**
`quickshell ipc -c widgets call wallpaper rescan` re-runs the `find`.
`Wallpaper.qml` scans once at startup and never again, so without this a newly
synced album is invisible until the shell restarts. `rescan` does not change
the image on screen — except in two cases it handles on purpose: a pool that
was empty gets seeded, and an image that was pruned out from under the shell
transitions away instead of sitting there as a stale decoded frame.

**The cache is in `.local/share`, not `.cache`.** A cache is by definition safe
to delete; this is the only copy of the pool when the laptop is off the
tailnet.

## Changing it

Add or remove a wallpaper: do it in the Immich album, then either wait up to
six hours or `systemctl --user start immich-wallpaper-sync`.

Rename the albums, point at a different Immich, or change the downscale target:
`ogama.desktop.immichWallpaper.{albums,host,maxGeometry,interval}` in
`modules/hosts/personal/_toggles.nix`. The `albums` **attribute names** are
load-bearing — they are the cache subdirectory names, and `dark`/`light` are
what the darkman variant resolves to.

Go back to in-repo wallpapers: `immichWallpaper.enable = false` and put files
back in `assets/wallpaper/{dark,light,both}`.
