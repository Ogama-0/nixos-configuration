import QtQuick
import QtQuick.Layouts
import "../common"

// Time, date and the weather - the top card of the standby column.
//
// The time is the thing you came for, so it gets the left half at full size
// and the weather sits beside it rather than under it: a reading you take in
// at a glance without the clock having to shuffle down the card to make room.
// The date is the quietest fact here and goes last, under the rule.
//
// No seconds. This is a screen you glance at from across the room while an
// album plays, and a seconds digit is a thing that moves in the corner of
// your eye for an hour. The minute is still formatted from a 1Hz tick so the
// flip is never late; Text only repaints when the string actually changes,
// so the other 59 assignments cost nothing.
RowLayout {
    id: root

    property color accent: "@uiAccent@"
    // Gated like everything that repeats - rule 1, docs/adding-a-bar-widget.md.
    property bool active: true

    property real tempC: 0
    property string place: ""
    property string condition: ""
    // The WMO code behind `condition`, for the glyph. -1 until a reading
    // arrives.
    property int code: -1
    property bool weatherOk: false

    property date now: new Date()

    // The whole weather column goes when there is no reading. An orphan
    // "--°" is worse than no weather at all, and the place is dropped until
    // geoclue has answered rather than guessed - the same rule the lock
    // surface and the desktop clock already follow.
    readonly property bool hasWeather: root.weatherOk || root.condition !== ""

    // Open-Meteo's WMO codes, as one PanelIcon name each.
    //
    // A drawn glyph and not an emoji: the desktop draws its icons, and a
    // colour emoji here is the one thing on the screen wearing somebody
    // else's palette. PanelIcon carries the weather vocabulary now, so this
    // is a name rather than a picture.
    //
    // Keyed on the code and not on `condition`, which is prose meant for
    // reading - matching strings against it would break the day somebody
    // rewords "Snow showers". Clear and partly-cloudy have a night face,
    // because this screen is mostly looked at after dark and a sun at two in
    // the morning is simply wrong.
    readonly property bool night: root.now.getHours() < 7 || root.now.getHours() >= 20
    readonly property string glyph: {
        const c = root.code;
        if (c < 0) return "";
        if (c === 0) return root.night ? "moon" : "sun";
        if (c <= 2) return root.night ? "cloud" : "cloud-sun";
        if (c === 3) return "cloud";
        if (c <= 48) return "fog";
        if (c <= 57) return "drizzle";
        if (c <= 67) return "rain";
        if (c <= 77) return "snow";
        if (c <= 82) return "rain";
        if (c <= 86) return "snow";
        return "storm";
    }

    spacing: 18

    Timer {
        interval: 1000
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    // ── the clock, and the date under its own rule ───────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: 0

        Text {
            Layout.fillWidth: true
            text: Qt.formatDateTime(root.now, "HH:mm")
            color: "@clockColor@"
            font.family: "Inter"
            font.pixelSize: 74
            font.weight: Font.Bold
            font.letterSpacing: -2.6
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 12
            Layout.bottomMargin: 10
            Layout.preferredHeight: 2
            radius: 1
            color: "@dividerColor@"
        }

        Text {
            Layout.fillWidth: true
            text: Qt.formatDateTime(root.now, "dddd d MMMM")
            color: "@mutedColor@"
            font.family: "Inter"
            font.pixelSize: 16
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
    }

    // ── the weather, beside it ───────────────────────────────────────────
    ColumnLayout {
        Layout.alignment: Qt.AlignTop
        Layout.maximumWidth: 180
        visible: root.hasWeather
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            spacing: 9

            Text {
                // The one number in the column that takes the cover's
                // colour, which is what the daytime desktop does with it too.
                text: root.weatherOk ? root.tempC.toFixed(0) + "°" : "--°"
                color: root.accent
                font.family: "Inter"
                font.pixelSize: 29
                font.weight: Font.Bold
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    Layout.fillWidth: true
                    // The condition before the place: it is the thing you
                    // wanted to know, and the city is only there to prove the
                    // reading is about where you actually are.
                    text: root.condition
                    color: "@clockColor@"
                    font.family: "Inter"
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.place !== ""
                    text: root.place
                    color: "@mutedColor@"
                    font.family: "Inter"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.6
                    elide: Text.ElideRight
                }
            }
        }

        Item { Layout.fillHeight: true; Layout.minimumHeight: 6 }

        PanelIcon {
            Layout.alignment: Qt.AlignRight
            Layout.topMargin: 4
            visible: root.glyph !== ""
            name: root.glyph === "" ? "cloud" : root.glyph
            // The same accent the temperature wears, so the reading reads as
            // one object rather than as a number next to a picture.
            color: root.accent
            uiScale: 1.9
            thickness: 1.9
        }
    }
}
