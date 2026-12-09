# Single implementation of the @token@ substitution used to theme the
# Quickshell QML. Called by the home-manager quickshell module (passing home
# paths) and by modules/nixosconf/greetd.nix (passing Nix store paths, because
# the greeter user cannot read /home).
#
# `colors` is one base16 palette attrset out of lib/theme-colors.nix -
# the same source for the bar, the lock and the greeter surfaces.
{
  colors,
  laserColor,
  lockscreenImage,
  systemctlBin,
  corptaFontPath,
  # THE accent, and the one knob a caller needs to turn to recolour every
  # surface but the bar: @uiAccent@, @tempColor@, @msgAccent@ and
  # @accentLineColor@ all default to it, so passing this one value moves the
  # panel's dividers, the notification wire, the toasts, the calendar and the
  # messages together.
  #
  # Defaulted to base0D because that is what it IS in dark, and because the
  # greeter and the lock variants then need to pass nothing. The quickshell
  # module passes a polarity-correct value from lib/palette.nix: light's
  # base0D is a crimson, so the default is wrong for exactly one caller and
  # that caller overrides it.
  accent ? "#FF${colors.base0D}",
  # The accent as a plain fill - what @greenColor@ used to be for everything
  # that is not the bar. Named for its role and not its hue, which is the
  # lesson @greenColor@ taught: a token called "green" cannot change colour.
  uiAccent ? accent,
  # The desktop clock's temperature, the calendar's today ring, the music
  # card's progress. base0D in dark, which is the accent; the parameter
  # exists so light does not inherit base0D's crimson there.
  tempColor ? accent,
  # Status-widget tokens. Defaulted so greetd.nix and the lockVariant helper,
  # which never render StatusPanel.qml, do not have to pass them - a required
  # argument here would break both callers. The colour defaults are the Horizon
  # dark values; the quickshell module always passes explicit
  # polarity-correct ones, because Horizon puts teal at base0C in dark but
  # base0E in light, so no single base16 slot means "up" in both schemes.
  statusApiUrl ? "",
  metricsApiUrl ? "",
  upColor ? "#FF24A8B4",
  degradedColor ? "#FFEFB993",
  downColor ? "#FFE93C58",
  # base04 is legible on the dark ground (6.5:1) but only 2.5:1 on the light
  # one, which is too low for the 11px latency column. The quickshell module
  # passes a polarity-correct value; this default preserves the dark-ground
  # behaviour for callers that never render these tokens.
  mutedColor ? "#FF${colors.base04}",
  # Space-separated ABSOLUTE directory paths the wallpaper pool is the union
  # of, substituted into Wallpaper.qml's find. Paths and not names-under-a-
  # fixed-root, because the pool moved out of the repo: the Immich sync owns
  # ~/.local/share/wallpapers/{dark,light,both} and nothing in the QML should
  # know which root an image came from. Set from
  # ogama.desktop.laserbar.wallpaperRoots.
  #
  # Word-split by the shell, so a path containing a space would break the
  # find into two. Every producer is Nix-generated, so that is a constraint
  # on the option rather than a bug here.
  #
  # Defaulted EMPTY, not to a plausible directory: greetd.nix and the
  # lockVariant helper render no Wallpaper.qml, and a default that happened
  # to exist would hide a missing pass-through behind a working desktop.
  # Empty makes listProc skip the scan outright - see Wallpaper.qml.
  wallpaperRoots ? "",
  # Output name the bar, the desktop widgets, the control panel and the
  # toasts appear on; "" means Quickshell.screens[0]. Set from
  # ogama.desktop.laserbar.primaryOutput. Defaulted so greetd.nix and the
  # lockVariant helper, which render none of those surfaces, need no change -
  # and so the render fixtures keep their single-screen behaviour.
  primaryOutput ? "",
  # Bar-module capsule colours. Not a single base16 slot: the plate is the
  # light one and the outline the dark one, and those swap between the
  # variants (dark base05 is near-white, light base05 is near-black). The
  # quickshell module passes polarity-correct values; these defaults are the
  # dark ones, for the callers that render no bar.
  # Absolute path to swaymsg. PATH is not dependable inside the systemd user
  # service, which is why @systemctlBin@ exists too.
  swaymsgBin ? "swaymsg",
  capsuleFill ? "#F2${colors.base05}",
  capsuleInk ? "#FF${colors.base00}",
  # Messages' per-contact identity colours, comma-separated. Not a single slot
  # and not derivable here: the pool differs by variant because Horizon light's
  # base0A is #FBE0D9, near-white, and initials painted in it disappear into
  # the cream sheet. The quickshell module passes the polarity-correct list;
  # this default is the dark one, for the callers that render no Messages.
  msgHues ? builtins.concatStringsSep "," (
    map (c: "#FF${c}") [
      colors.base08
      colors.base09
      colors.base0A
      colors.base0B
      colors.base0C
      colors.base0D
      colors.base0E
      colors.base0F
    ]
  ),
  # Messages' store. Mutable state, so it lives in ~/.local/state and not the
  # store; what is declarative is the shape of it - the name, how much a page
  # is, and how long a conversation keeps its bodies after you last opened it.
  msgDbName ? "quickshell-messages",
  msgPageSize ? 30,
  msgRetentionDays ? 30,
  # The outgoing bubble, and the same accent as everything else now. It was
  # already base0D while the rest of the panel was green, on the argument
  # that a green bubble would make every message you sent read as a status
  # light; the rest of the panel has since come to it rather than the other
  # way round.
  msgAccent ? accent,
  msgAccentInk ? onAccentInk,
  # Ink on an accent fill. base00 in BOTH variants, which is not the symmetry
  # it looks like: dark's accent is a bright blue wanting black on it, and
  # light's is a deep navy wanting the cream ground on it. The two grounds
  # happen to be the two inks.
  #
  # It was base07 in light while the accent was a pale mint - near-black on
  # pale green. Against the navy that is near-black on near-black, so this
  # moved when the accent did. Still passed per variant rather than computed,
  # for the same reason capsuleFill/capsuleInk are.
  onAccentInk ? "#FF${colors.base00}",
  # The accent as a STROKE. Equal to `accent` now and kept as its own
  # parameter because its consumers (the notification wire, the toast's life
  # bar, the SwayOSD level) are named for it and because the two were
  # genuinely different values until recently: a 3px line of light's base0B
  # measured 1.24:1 on the sheet and was invisible, so light carried a
  # darkened green of its own. Blue clears the 3:1 stroke floor in both
  # variants, so the split is gone - see lib/palette.nix.
  accentLineColor ? accent,
  # geoclue's own CLI. PATH is not dependable inside the systemd user
  # service, which is why @systemctlBin@ exists too.
  whereAmIBin ? "where-am-i",
  # The control panel sheet's ground. Named @sheetBg@ and not @panelBg@
  # because that token already exists for StatusPanel - replaceStrings takes
  # the FIRST match, so a duplicate name is silently dead and the sheet
  # inherits whatever the older token resolves to. It did, for one commit.
  #
  # Not @glassBg@ either - that one is the bar's
  # capsule material at 40%, which works in dark (darkening only helps
  # near-white text) and fails in light, where 40% cream over a saturated
  # wallpaper leaves base05 text floating on a mid-tone. Same lesson
  # @cardBg@'s consumers learned at 90%. Passed per variant.
  sheetBg ? "#CC${colors.base01}",
  # Which polarity this tree is, as a QML boolean literal - "true" or
  # "false", substituted into a `property bool` and NOT into a string
  # comparison.
  #
  # The one token that is not a colour, and it exists because two surfaces
  # genuinely have to be two designs rather than one design in two palettes.
  # The standby screen is the worked example: it paints its own ground from
  # the album rather than taking one from the palette, so "which way up is
  # this variant" is not answerable from any colour it is handed. Everything
  # else here stays the rule - a surface whose polarity shows up only in its
  # colours takes polarity-correct colours and asks nothing.
  #
  # Defaulted to the dark answer, so the greeter and the lock variants - which
  # render their own per-variant components anyway - need no change.
  themeIsLight ? "false",
  # Basename, under $XDG_RUNTIME_DIR, of the file whose presence suspends the
  # idle timeouts. Declared by ogama.desktop.swayIdle.inhibitFlagName and
  # consumed by the control panel's idle tile, which is the only thing that
  # writes it; sway-idle.nix builds the matching `[ -e ... ]` guard. Defaulted
  # so the greeter and the lock variants, which render no toggle grid, need no
  # change - the same reason every token below carries one.
  idleInhibitFlag ? "laserbar-idle-inhibit",
}:
builtins.replaceStrings
  [
    "@cardBg@"
    "@cardBorder@"
    "@clockColor@"
    "@dateColor@"
    "@dividerColor@"
    "@tempColor@"
    "@lockBg@"
    "@systemctlBin@"
    "@lockscreenImage@"
    "@laserColor@"
    "@greenColor@"
    "@uiAccent@"
    "@accentLineColor@"
    "@redColor@"
    "@glassBg@"
    "@glassBorder@"
    "@corptaFontPath@"
    "@statusApiUrl@"
    "@metricsApiUrl@"
    "@upColor@"
    "@degradedColor@"
    "@downColor@"
    "@unknownColor@"
    "@panelBg@"
    "@panelBorder@"
    "@nameColor@"
    "@mutedColor@"
    "@wallpaperRoots@"
    "@primaryOutput@"
    "@swaymsgBin@"
    "@capsuleFill@"
    "@capsuleInk@"
    # Panel tokens. @onAccentInk@ is the one derived value in the whole
    # scheme: text and icons sitting ON an accent fill, which is base00 in
    # dark but base07 in light - base00 there is the cream ground and would
    # vanish. @plateBg@ is the faint resting plate a toggle tile sits on.
    "@onAccentInk@"
    "@plateBg@"
    "@whereAmIBin@"
    "@sheetBg@"
    "@themeIsLight@"
    "@idleInhibitFlag@"
    # Messages tokens. @msgHues@ is a comma-separated list, not a colour -
    # MessageHue.qml splits it. Named msg* and not hues/accent because this
    # list is matched in order and a short, generic name is the one most
    # likely to collide with a token added later.
    "@msgHues@"
    "@msgAccent@"
    "@msgAccentInk@"
    "@msgDbName@"
    "@msgPageSize@"
    "@msgRetentionDays@"
  ]
  [
    "#B3${colors.base00}"
    "#33${colors.base05}"
    "#FF${colors.base05}"
    "#CC${colors.base04}"
    "#22${colors.base03}"
    tempColor
    "#FF${colors.base00}"
    systemctlBin
    lockscreenImage
    laserColor
    "#FF${colors.base0B}"
    uiAccent
    accentLineColor
    "#FF${colors.base08}"
    "#66${colors.base00}"
    "#59${colors.base05}"
    corptaFontPath
    statusApiUrl
    metricsApiUrl
    upColor
    degradedColor
    downColor
    "#FF${colors.base03}"
    # More opaque than @cardBg@'s #B3, and for a different reason than that
    # token's consumers need. The clock and calendar render 26-64px type, so
    # 70% over wallpaper is fine for them; this panel's latency column is
    # 11px muted text needing 4.5:1. Wallpaper brightness is not fixed - it
    # is user-switchable via the picker - so the alpha is chosen for the
    # worst case rather than the current image: 90% keeps that column legible
    # even over a white backdrop (4.70:1), where 85% drops to 3.93:1.
    "#E6${colors.base00}"
    "#33${colors.base05}"
    "#FF${colors.base05}"
    mutedColor
    wallpaperRoots
    primaryOutput
    swaymsgBin
    capsuleFill
    capsuleInk
    onAccentInk
    "#12${colors.base05}"
    whereAmIBin
    sheetBg
    themeIsLight
    idleInhibitFlag
    msgHues
    msgAccent
    msgAccentInk
    msgDbName
    (toString msgPageSize)
    (toString msgRetentionDays)
  ]
