import QtQuick

// Small shared color helper, instantiated where needed (see BeamSide.qml,
// ClockModule.qml) instead of duplicating the function in each file.
QtObject {
    // Blends an "#AARRGGBB" color toward white by `amt` (0-1), so strands
    // drawn in a side's accent color can read as a lighter tint against the
    // (same-hue, more saturated) glow behind them instead of blending in.
    function lightenColor(argb, amt) {
        const a = argb.substr(1, 2)
        const r = parseInt(argb.substr(3, 2), 16)
        const g = parseInt(argb.substr(5, 2), 16)
        const b = parseInt(argb.substr(7, 2), 16)
        const nr = Math.round(r + (255 - r) * amt)
        const ng = Math.round(g + (255 - g) * amt)
        const nb = Math.round(b + (255 - b) * amt)
        const hex = v => v.toString(16).padStart(2, "0")
        return "#" + a + hex(nr) + hex(ng) + hex(nb)
    }

    // An album-art stop as a MARK on the ground it is drawn on - a wave
    // strand, a glow, a braid: something that has to be SEEN, not read.
    // `light` is the ground, not the colour.
    //
    // A no-op on the dark ground. The ramp is laid out for that ground
    // already and the stops are right there; anything done to them here is
    // damage.
    //
    // On the pale one the trap is HSL darkening. The obvious move - take the
    // colour down until it contrasts with cream - is what mud is: dropping
    // lightness without adding chroma walks a colour toward grey, and a
    // sleeve that is one vivid orange (#F95C06, 98% of the frame) came out
    // of it as brown. The same orange at 45% lightness and full saturation
    // is still the orange on the record.
    //
    // So lightness barely moves - 0.9 of what it was, floored so a pastel
    // does not stay a pastel on cream, capped so nothing goes muddy - and
    // the saturation is pushed hard. Neutrals are left neutral: the black of
    // a sleeve on a pale ground is a strong mark already, and the boost
    // below would invent a hue for it.
    function mark(c, light) {
        if (!light) return c
        if (c.hslSaturation < 0.05) {
            return Qt.hsla(0, 0, Math.min(Math.max(c.hslLightness, 0.12), 0.72), c.a)
        }
        return Qt.hsla(c.hslHue,
                       Math.min(1, c.hslSaturation * 1.3 + 0.12),
                       Math.min(Math.max(c.hslLightness * 0.9, 0.34), 0.56),
                       c.a)
    }

    // An album-art stop as INK on the ground it will be read on - a heading,
    // an artist line, a temperature: something that has to be READ. `light`
    // is that GROUND, not the colour: true for a pale surface, false for a
    // dark one.
    //
    // The difference from mark() is the one thing text needs and decoration
    // does not: contrast against the plate it sits on. That costs some of
    // the colour, which is why the two are separate functions rather than
    // one compromise used for both - a wave strand pulled down far enough to
    // be legible as 11px type is the muddy wave this file documents above.
    //
    // ArtPalette's ramp is the cover's own colours at the cover's own tones,
    // which is what makes a record look like itself (see characterise()) -
    // and it means a stop can perfectly well be the sleeve's black or its
    // white. Decoration wants exactly that. TEXT does not: the standby
    // column's headings are painted in a stop, and the black of a sleeve on
    // a black card is a heading nobody can read.
    //
    // So each end is pushed away from its ground, hue intact:
    //
    //   dark ground   anything under 0.46 lightness comes up to 0.46-0.60,
    //                 with a little saturation added back so a lifted dark
    //                 red is a red and not a dusty pink.
    //   pale ground   everything comes down. A stop laid out for a dark
    //                 screen is a pastel on cream - a heading in it measures
    //                 under 2:1, and five translucent strands of it read as
    //                 a smudge rather than as a wave.
    //
    // A caller hands every colour through this unconditionally rather than
    // writing `light ? x : y` at thirty call sites, where the one that gets
    // forgotten is invisible until someone switches theme at sunrise.
    function ink(c, light) {
        if (light) {
            // Saturation first, lightness second: a deep orange rather than
            // a brown one. It is still darker than mark() would leave it,
            // because 11px of uppercase has to clear a contrast floor that
            // a 6px stroke does not.
            return Qt.hsla(c.hslHue,
                           Math.min(1, c.hslSaturation * 1.35 + 0.1),
                           Math.max(0.24, Math.min(c.hslLightness * 0.62, 0.38)),
                           c.a)
        }
        if (c.hslLightness >= 0.46) return c
        return Qt.hsla(c.hslHue,
                       Math.min(1, c.hslSaturation * 1.15),
                       0.46 + c.hslLightness * 0.3,
                       c.a)
    }
}
