import QtQuick
import Quickshell.Io

// THE album-art colour reader. One per surface that wants to be coloured by
// what is playing - the music card, the standby screen - and one
// implementation of the extraction behind both.
//
// imagemagick quantises the cover to six buckets and prints a histogram; four
// of them become the ramp. Three steps, and the ramp is FOUR COLOURS OFF THE
// COVER rather than four shades of one:
//
//   weigh()        decides which buckets are worth having. Not the four
//                  largest: coverage alone hands a sleeve that is 52% white
//                  and 6% orange to the white, and the orange - the only
//                  thing anyone would call that record's colour - is thrown
//                  away.
//   the seat       the biggest bucket gets a slot anyway, and two of them
//                  when it is most of the sleeve. A cover that is 90% black
//                  with a red insect on it is BLACK AND RED, and a palette
//                  with no black in it is not that cover.
//   characterise() each bucket as a colour you can paint with, keeping its
//                  own hue AND its own tone: the black stays black, the
//                  near-white stays near-white, and whatever is colourful
//                  gets boosted so it still carries against them.
//
// There was a fourth step, harmonise(), which folded all four onto the
// dominant's hue on the argument that four unrelated hues are a swatch book
// rather than a record. It cost more than it bought: every cover came out as
// one colour in four lightnesses, so a sleeve that is black with a blue
// slash rendered as four blues, and the thing that made it that record - the
// black - was gone. The discipline that replaced it is tonal rather than
// chromatic: the ramp carries the cover's own distribution, so the colours
// hold together because they ARE the cover, not because they were folded.
//
// What this means for a CONSUMER: a stop can legitimately be near-black or
// near-white now. Anything painting TEXT with one wants ColorUtils.ink(),
// which lifts (or lowers) a stop onto the ground it is read on. Decoration -
// the rings, the wave, the aurora's fields - takes the stops as they are,
// which is the whole point.
//
// The fetch is `curl | convert`, not an Image + grabToImage: trackArtUrl is
// usually an http(s) URL on someone else's CDN, and the art is already being
// downloaded by the Image elements showing it - one more GET per track is
// cheaper than keeping a pixel buffer around to scan.
Item {
    id: root

    // The cover to read.
    //
    // A new URL does NOT clear what is up: the sweep wants the previous
    // track's colours as its starting point, and clearing them would make
    // every track change a jump to the fallback and back. Only an EMPTY url
    // clears, because then there is nothing coming.
    property string artUrl: ""

    // What `accent` is before any art has been read, and after art that could
    // not be read. Every consumer passes its own theme token.
    property color fallback: "@uiAccent@"

    // The four colours, in weight order: the cover's strongest colour first,
    // then down to its quietest - which on most sleeves is their black or
    // their white, and is meant to be. NEVER reordered - see `shuffled` for
    // the consumer that wants that.
    //
    // It may legitimately hold the SAME colour twice: that is how a sleeve
    // which is nine tenths one tone says so (see the seat, below).
    //
    // Named `ramp` and not `palette`: QQuickItem already has a `palette`
    // property, and shadowing it is the kind of thing that works until the
    // day it does not.
    property var ramp: []

    // The dominant bucket, immediately. NOT palette[0] in spirit: this is the
    // destination, and `stops` below is where it is on the way there.
    property color accent: root.fallback

    readonly property bool ready: root.ramp.length > 0

    // What the cover is like as a WHOLE, summed over every bucket and not
    // just the four that are kept. The ramp says what colour the record is;
    // these two say how much of it there is and how dark the sleeve it came
    // off is, which is the difference between a screen that is red and one
    // that is red and dark.
    //
    //   chromaMass  coverage-weighted chroma. 0.02 for a black-and-white
    //               sleeve, 0.04 for a black one with a red insect on it,
    //               0.29 for a gold one.
    //   tone        coverage-weighted lightness. 0.04 for that black sleeve,
    //               0.84 for a white one.
    //
    // Plain properties and not part of the sweep: a consumer that wants them
    // eased animates its own copy (AuroraBackground does), because unlike the
    // stops there is no travelling to stage - they are one number each.
    property real chromaMass: 0
    property real tone: 0.5

    // ── the sweep ────────────────────────────────────────────────────────
    //
    // A track change does not cross-fade the palette as a block. Each stop
    // reaches its new colour slightly after the one before it, so the palette
    // TRAVELS across whatever is drawn with it - the old colour is still
    // leaving one end as the new one arrives at the other. `spread` is how
    // much of the transition is spent on that lag; at 0 this is an ordinary
    // dissolve.
    property int sweepMs: 2400
    property real spread: 0.62

    property var fromStops: []
    property var toStops: []
    property real mix: 1

    NumberAnimation {
        id: sweepAnim
        target: root
        property: "mix"
        to: 1
        duration: root.sweepMs
        easing.type: Easing.InOutQuad
    }

    // What everything actually paints with. Four colours, each at its own
    // point in the transition.
    readonly property var stops: {
        const from = root.fromStops.length ? root.fromStops : [root.fallback];
        const to = root.toStops.length ? root.toStops : [root.fallback];
        const n = Math.max(from.length, to.length);
        const out = [];
        for (let i = 0; i < n; i++) {
            const pos = n > 1 ? i / (n - 1) : 0;
            const t = Math.max(0, Math.min(1, root.mix * (1 + root.spread) - pos * root.spread));
            out.push(root.lerpColor(from[i % from.length], to[i % to.length], t));
        }
        return out;
    }

    // The head of the sweep: what a single accented thing takes, so the
    // accent leads the ramp rather than lagging behind it.
    readonly property color sweptAccent: root.stops.length ? root.stops[0] : root.fallback

    // Hue takes the SHORT way round the wheel. Interpolating 350 to 10 the
    // long way sweeps the whole spectrum, and a red-to-red track change
    // flashes green on the way.
    function lerpColor(a, b, t) {
        const ah = a.hslSaturation < 0.02 ? b.hslHue : a.hslHue;
        const bh = b.hslSaturation < 0.02 ? ah : b.hslHue;
        let dh = bh - ah;
        if (dh > 0.5) dh -= 1;
        if (dh < -0.5) dh += 1;
        let h = ah + dh * t;
        if (h < 0) h += 1;
        if (h > 1) h -= 1;
        return Qt.hsla(h,
                       a.hslSaturation + (b.hslSaturation - a.hslSaturation) * t,
                       a.hslLightness + (b.hslLightness - a.hslLightness) * t,
                       1);
    }

    // A reordering of the ramp, re-rolled on demand. The music card sweeps a
    // gradient across it, and reshuffling per track is what keeps a long
    // album from looking like one static image for forty minutes. The ramp
    // itself is never shuffled: its order is the cover's colour first and
    // its quietest tone last, and two consumers depend on that.
    property var shuffled: []
    property real angle: 0

    function shuffle() {
        if (root.ramp.length === 0) return;
        const next = root.ramp.slice();
        for (let i = next.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            const tmp = next[i];
            next[i] = next[j];
            next[j] = tmp;
        }
        root.shuffled = next;
        root.angle = Math.random() * Math.PI * 2;
    }

    // How much a bucket deserves to BE the colour of the record.
    //
    // Three covers in a row came out of the top-four-by-coverage rule with
    // no colour in them at all - a white sleeve with a fire on it, a black
    // one with a blue glow, a black one with a red insect - because the
    // achromatic buckets filled the frame and took every slot. Each term
    // below exists to stop one of those:
    //
    //   coverage   square-rooted, so a colour covering a tenth of the frame
    //              is worth a third of one that fills it rather than a tenth.
    //              A dominant hue is usually a minority of the pixels.
    //   chroma     max-minus-min on the raw channels, NOT HSL saturation:
    //              #020101 is 33% saturated by that measure and black to the
    //              eye. The 0.05 floor is what keeps a genuinely monochrome
    //              cover ordered by coverage rather than by rounding noise.
    //   lightness  a window that collapses at both ends, so near-white and
    //              near-black lose to anything with colour in them and still
    //              sort sensibly against each other.
    function weigh(frac, chroma, l) {
        const lw = 1 - Math.pow(Math.abs(2 * l - 1), 3);
        return Math.sqrt(frac) * (0.05 + chroma) * lw;
    }

    // One bucket as a colour you can paint with.
    //
    // The job is NOT to prettify it. It is to keep what the bucket IS while
    // making it survive being drawn: hue kept, tone kept, and saturation
    // pushed up when there is any to push.
    //
    //   near-neutral  stays neutral, and stays where it is on the scale. The
    //                 black of a sleeve is the black of that sleeve - a hue
    //                 invented for it is a colour that is not in the
    //                 artwork, and lifting it to a mid-grey is a different
    //                 record. Only the last few percent at each end are
    //                 clamped off, so a pure #000000 is still a mark on a
    //                 wallpaper and a pure #FFFFFF is still a surface.
    //   colourful     hue kept exactly and saturation boosted. This is the
    //                 half that lets a blue covering 2% of the frame hold
    //                 its own against the half of it that is black, which is
    //                 what "boost the remarkable colours" means in practice.
    //                 Tone is kept too, inside a band wide enough to stay
    //                 honest about a dark cover and narrow enough that a
    //                 2px stroke in it is visible on either ground.
    //
    // `lead` is the strongest bucket and gets a little more of the boost: it
    // is the one colour anybody would name if asked what colour the record
    // is.
    //
    // This replaced vibrant() + harmonise(). The pair of them forced every
    // stop into 0.50-0.70 lightness and then onto one hue, which is why a
    // sleeve that is black with a blue slash came out as four blues: the
    // tonal range of the cover - the thing that made it that cover - was
    // flattened out before anything was ever drawn with it.
    function characterise(r, g, b, lead) {
        r /= 255; g /= 255; b /= 255;
        const max = Math.max(r, g, b), min = Math.min(r, g, b);
        const l = (max + min) / 2;
        const d = max - min;
        let h = 0, s = 0;
        if (d !== 0) {
            s = d / (1 - Math.abs(2 * l - 1));
            if (max === r) h = ((g - b) / d) % 6;
            else if (max === g) h = (b - r) / d + 2;
            else h = (r - g) / d + 4;
            h *= 60;
            if (h < 0) h += 360;
        }
        // Raw chroma, the same measure weigh() sorts on, and NOT the HSL
        // saturation: #020101 is 33% saturated by that and black to the eye.
        if (d < 0.09) return Qt.hsla(0, 0, Math.min(Math.max(l, 0.07), 0.94), 1);
        // Two routes to the same place, whichever gives more: a multiple of
        // what the bucket had, and a floor that rises with how much chroma
        // is actually there.
        //
        // The floor is the half that matters for a SECOND colour. A cover
        // with a cyan sky and a red shirt quantises the red to #A62225 -
        // 66% saturated against the sky's 71% - and the multiplier alone
        // left it visibly duller than the cyan beside it, which is not what
        // the sleeve looks like. Scaling the floor by chroma SQUARED is
        // what keeps that from also inflating a sepia photograph into an
        // orange one: evidence of colour has to be strong before the floor
        // climbs, and a faintly tinted bucket is left where it was.
        const t = Math.min(1, d / 0.35);
        const floor = (lead ? 0.38 : 0.30) + 0.60 * t * t;
        const sat = Math.min(1, Math.max(s * (lead ? 1.45 : 1.25), floor));
        return Qt.hsla(h / 360, sat, Math.min(Math.max(l, 0.30), 0.78), 1);
    }

    // The four slots: three by weight plus a seat for the sleeve's own mass,
    // or two and two when that mass is most of the cover.
    //
    // weigh() on its own answers "what colour is this record", and that is
    // not the whole question - the second half is "and what is it mostly
    // made of". On the sleeve that prompted this, 48% pure black and 2.5%
    // electric blue, weight alone returns four blues: correct about the
    // colour, and nothing like looking at the cover. The seat puts the black
    // back, and the ramp reads black AND blue, which is what the artwork is.
    //
    // Two seats past 55%, and that is where a stop can repeat: a sleeve
    // nine tenths of one tone says so by taking half the ramp, so half of
    // whatever is drawn with it is that tone. Proportion, by the only
    // mechanism a four-colour ramp has for expressing it.
    //
    // `found` arrives sorted by weight; the result is re-sorted the same way
    // so `ramp[0]` is still the record's colour and not its background.
    function choose(found) {
        const biggest = found.reduce((a, b) => (b.frac > a.frac ? b : a));
        const seats = biggest.frac >= 0.55 ? 2 : 1;
        const slots = [];
        for (const c of found) {
            if (slots.length >= 4 - seats) break;
            if (c === biggest) continue;
            slots.push(c);
        }
        for (let i = 0; i < seats; i++) slots.push(biggest);
        slots.sort((a, b) => b.score - a.score);
        return slots;
    }

    // Hand the sweep a new destination. Deliberately the ONLY way the stops
    // move: a consumer that also wrote the final colour somewhere would be
    // fighting this animation for the whole 2.4 seconds.
    function adopt(list) {
        root.fromStops = root.stops.slice();
        root.toStops = list;
        root.mix = 0;
        sweepAnim.restart();
    }

    onArtUrlChanged: {
        if (root.artUrl === "") {
            root.accent = root.fallback;
            root.ramp = [];
            root.shuffled = [];
            root.chromaMass = 0;
            root.tone = 0.5;
            root.adopt([root.fallback]);
            return;
        }
        proc.running = false;
        proc.command = ["bash", "-c",
            "curl -sL \"$1\" | convert - -resize 100x100 -colors 6 +dither -format '%c' histogram:info:-",
            "bash", root.artUrl];
        proc.running = true;
    }

    Process {
        id: proc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const re = /(\d+):\s*\([^)]*\)\s*#([0-9A-Fa-f]{6})/g;
                const found = [];
                let m;
                while ((m = re.exec(this.text)) !== null) {
                    found.push({ count: parseInt(m[1]), hex: m[2] });
                }
                // No histogram: curl failed, the URL 404'd, or imagemagick is
                // not on PATH. All three are the same case as "this track has
                // no cover", and all three keep the fallback.
                if (found.length === 0) {
                    root.accent = root.fallback;
                    root.ramp = [];
                    root.shuffled = [];
                    root.chromaMass = 0;
                    root.tone = 0.5;
                    root.adopt([root.fallback]);
                    return;
                }

                const total = found.reduce((n, c) => n + c.count, 0) || 1;
                for (const c of found) {
                    const r = parseInt(c.hex.substring(0, 2), 16) / 255;
                    const g = parseInt(c.hex.substring(2, 4), 16) / 255;
                    const b = parseInt(c.hex.substring(4, 6), 16) / 255;
                    const mx = Math.max(r, g, b);
                    const mn = Math.min(r, g, b);
                    c.frac = c.count / total;
                    c.chroma = mx - mn;
                    c.lightness = (mx + mn) / 2;
                    c.score = root.weigh(c.frac, c.chroma, c.lightness);
                }

                // Measured over ALL six buckets, including the two that are
                // about to be dropped: how dark the sleeve is and how much
                // colour is on it are facts about the cover, not about the
                // four colours kept from it.
                root.chromaMass = found.reduce((n, c) => n + c.frac * c.chroma, 0);
                root.tone = found.reduce((n, c) => n + c.frac * c.lightness, 0);

                // By weight, not by coverage - the whole point of weigh() -
                // and then choose() hands one or two of the four slots back
                // to the sleeve's own mass, so the ramp is what the cover
                // looks like and not only what colour it is.
                found.sort((a, b) => b.score - a.score);
                const slots = root.choose(found);
                const lead = slots[0];

                root.ramp = slots.map(c => {
                    const r = parseInt(c.hex.substring(0, 2), 16);
                    const g = parseInt(c.hex.substring(2, 4), 16);
                    const b = parseInt(c.hex.substring(4, 6), 16);
                    return root.characterise(r, g, b, c === lead);
                });
                root.accent = root.ramp[0];
                root.adopt(root.ramp);
                root.shuffle();
            }
        }
    }
}
