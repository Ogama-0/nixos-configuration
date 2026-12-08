import QtQuick
import Quickshell.Io

// THE album-art colour reader. One per surface that wants to be coloured by
// what is playing - the music card, the standby screen - and one
// implementation of the extraction behind both.
//
// imagemagick quantises the cover to six buckets and prints a histogram; the
// buckets are sorted by how much of the frame they cover and the top four are
// pushed toward a usable screen colour. Two steps do that, and both matter:
//
//   vibrant()   keeps the hue and forces saturation and lightness into a band
//               that reads on a dark ground. An album cover's literal
//               dominant colour is usually a muddy near-black, and a UI
//               painted in it is a grey screen that happens to be 3% blue.
//   harmonise() folds the four into ONE family. Four buckets off a cover are
//               four unrelated hues and a surface wearing all of them is a
//               swatch book, not a record.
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

    // The four harmonised colours, in ramp order: dominant first, then its
    // shades. NEVER reordered - see `shuffled` for the consumer that wants
    // that.
    //
    // Named `ramp` and not `palette`: QQuickItem already has a `palette`
    // property, and shadowing it is the kind of thing that works until the
    // day it does not.
    property var ramp: []

    // The dominant bucket, immediately. NOT palette[0] in spirit: this is the
    // destination, and `stops` below is where it is on the way there.
    property color accent: root.fallback

    readonly property bool ready: root.ramp.length > 0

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

    // A reordering of `palette`, re-rolled on demand. The music card sweeps a
    // gradient across it, and reshuffling per track is what keeps a long
    // album from looking like one static image for forty minutes. The ramp
    // itself is never shuffled: its order IS the shading.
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

    // An 8-bit RGB triple, pushed into the band that reads as a colour on a
    // dark surface. Near-greys pass through as greys - forcing saturation
    // onto a black-and-white cover invents a hue that is not in the artwork.
    function vibrant(r, g, b) {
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
        if (s < 0.08) return Qt.hsla(0, 0, Math.min(Math.max(l, 0.12), 0.85), 1);
        return Qt.hsla(h / 360, Math.max(s, 0.7), Math.min(Math.max(l, 0.5), 0.72), 1);
    }

    // How far a shade may wander from the dominant hue. 26 degrees keeps a
    // gold next to a pink warmer than the pink without letting it be a
    // different colour.
    readonly property real hueSpread: 26 / 360

    // One family, laid out as a ramp. The dominant keeps its own hue exactly
    // - it is still the colour of the record - and the rest become its
    // shades: folded toward it, lightened in even steps, and desaturated
    // toward the light end so a pale stop does not read as a highlighter.
    function harmonise(list) {
        if (list.length === 0) return list;
        const base = list[0];
        // A black-and-white cover comes out of vibrant() as greys ON PURPOSE,
        // and the saturation floor below would hand all four stops back as
        // hue 0 at 28% - a monochrome record painting the whole screen red.
        // An achromatic base stays achromatic; only the lightness ramp
        // applies.
        if (base.hslSaturation < 0.02) {
            return list.map((c, i) => Qt.hsla(0, 0,
                0.46 + (list.length > 1 ? i / (list.length - 1) : 0) * 0.26, 1));
        }
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const c = list[i];
            let dh = c.hslHue - base.hslHue;
            if (dh > 0.5) dh -= 1;
            if (dh < -0.5) dh += 1;
            const clamped = Math.max(-root.hueSpread, Math.min(root.hueSpread, dh));
            let h = base.hslHue + (i === 0 ? 0 : clamped);
            if (h < 0) h += 1;
            if (h > 1) h -= 1;
            const t = list.length > 1 ? i / (list.length - 1) : 0;
            out.push(Qt.hsla(h,
                             Math.max(0.28, Math.min(base.hslSaturation, 0.92) * (1 - t * 0.28)),
                             0.50 + t * 0.20,
                             1));
        }
        return out;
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
                    root.adopt([root.fallback]);
                    return;
                }

                found.sort((a, b) => b.count - a.count);
                const raw = found.slice(0, 4).map(c => {
                    const r = parseInt(c.hex.substring(0, 2), 16);
                    const g = parseInt(c.hex.substring(2, 4), 16);
                    const b = parseInt(c.hex.substring(4, 6), 16);
                    return root.vibrant(r, g, b);
                });

                root.ramp = root.harmonise(raw);
                root.accent = root.ramp[0];
                root.adopt(root.ramp);
                root.shuffle();
            }
        }
    }
}
