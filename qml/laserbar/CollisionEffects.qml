import QtQuick
import QtQuick.Effects
import QtQuick.Particles

// The meeting-point payoff once both beams finish traveling: a bright core
// flare, a subtle anamorphic streak blending the two accent colors, and a
// burst of particles - all deliberately delayed until `collisionDelay`
// after `active` flips (not blended in during the approach), so they read
// as a reaction to the collision rather than something that ramps up
// alongside it. `collided` tracks that delayed state internally; nothing
// outside this component needs it.
Item {
    id: root

    // Nothing here is ever meant to be seen with the bar down. The flare and
    // the streak obey `collided` on their own; the particles need the Loader
    // below (see it for why neither hiding nor stopping is enough).
    visible: root.active

    required property bool active
    required property real meetX
    required property real panelWidth
    required property real beamY
    // 1080p-equivalent pixels. See LaserBar.uiScale.
    property real uiScale: 1
    // The beams finish travelling in 90ms (see LaserBar's Behavior), so this
    // is just past the moment they actually meet. It used to be 150, which
    // left a visible gap between the collision and its payoff.
    property int collisionDelay: 95

    property bool collided: false

    Timer {
        id: collisionTimer
        interval: root.collisionDelay
        onTriggered: {
            root.collided = true
            if (clashLoader.item) clashLoader.item.burst(50)
        }
    }

    onActiveChanged: {
        if (active) {
            collisionTimer.restart()
        } else {
            collisionTimer.stop()
            root.collided = false
        }
    }

    Rectangle {
        id: flare
        width: 28 * root.uiScale
        height: 28 * root.uiScale
        radius: 14 * root.uiScale
        y: root.beamY - height / 2
        x: Math.max(0, Math.min(root.panelWidth - width, root.meetX - width / 2))
        color: "#FFFFFF"
        opacity: root.collided ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation { duration: 45 }
        }
        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1.0
            blurMax: 24 * root.uiScale
        }
    }

    Rectangle {
        id: flareStreakGlow
        width: 140 * root.uiScale
        height: 20 * root.uiScale
        y: root.beamY - height / 2
        x: flare.x + flare.width / 2 - width / 2
        opacity: root.collided ? 0.5 : 0.0
        Behavior on opacity {
            NumberAnimation { duration: 45 }
        }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.35; color: "@greenColor@" }
            GradientStop { position: 0.5; color: "#FFFFFF" }
            GradientStop { position: 0.65; color: "@redColor@" }
            GradientStop { position: 1.0; color: "transparent" }
        }
        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1.0
            blurMax: 20 * root.uiScale
        }
    }

    Rectangle {
        id: flareStreak
        width: 110 * root.uiScale
        height: 5
        y: root.beamY - height / 2
        x: flare.x + flare.width / 2 - width / 2
        opacity: root.collided ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation { duration: 45 }
        }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.35; color: "@greenColor@" }
            GradientStop { position: 0.5; color: "#FFFFFF" }
            GradientStop { position: 0.65; color: "@redColor@" }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    // The particle system exists ONLY while the bar is revealed, and it is
    // built and torn down with it. This is the single most expensive thing on
    // the bar to get wrong, in two different ways.
    //
    // Cost: a running ParticleSystem advances its simulation EVERY FRAME
    // whether or not an Emitter is emitting - `enabled: root.collided` stops
    // particles being born, not the system from ticking. The bar is a
    // momentary surface that spends virtually all of its life hidden, so a
    // permanently-running system kept its window dirty and the compositor
    // repainting it at the output's full refresh rate, forever. Measured on
    // the real tree, bar alone, nested at 2880x1800: 77% of a core at idle,
    // 0% with the system gone. At 120Hz it was over a core and a half, and
    // the first symptom was the WALLPAPER - its 1200ms transition is the only
    // other thing that wants the GPU, and it ran at about 1fps because the
    // bar had already taken the frame budget while invisible.
    //
    // Correctness: `running: false` stops the system TICKING, and an unticked
    // ImageParticle node keeps whatever sprites it last drew. That left the
    // burst painted on screen after the beams retracted; hiding the subtree
    // instead only moved the artefact to the next reveal, where the stale
    // node got one frame on screen before the restarted simulation cleared
    // it. A node that was destroyed cannot be redrawn, so the Loader - not a
    // `visible` or `running` binding - is what actually fixes it.
    //
    // Discarding the particles in flight on hide is exactly right here: they
    // only live 400ms after a collision that cannot be seen once the bar is
    // down.
    Loader {
        id: clashLoader
        active: root.active
        sourceComponent: clashComponent
    }

    Component {
        id: clashComponent

        Item {
            function burst(count: int): void { clashEmitter.burst(count) }

            ParticleSystem {
                id: clashSystem
            }

            Emitter {
                id: clashEmitter
                system: clashSystem
                enabled: root.collided
                x: flare.x + flare.width / 2
                y: flare.y + flare.height / 2
                emitRate: 18
                lifeSpan: 400
                lifeSpanVariation: 150
                size: 6
                sizeVariation: 3
                endSize: 0
                velocity: AngleDirection {
                    angle: 0
                    angleVariation: 360
                    magnitude: 140
                    magnitudeVariation: 80
                }
            }

            ImageParticle {
                system: clashSystem
                source: "qrc:///particleresources/glowdot.png"
                color: "#FFFFFF"
                colorVariation: 0.15
                alpha: 0.9
                alphaVariation: 0.1
                entryEffect: ImageParticle.Fade
            }
        }
    }
}
