import QtQuick
import QtQuick.Layouts

// The next two things in the diary. Reads the session's one CalendarModel
// (owned by the desktop calendar widget and handed down through shell.qml),
// so khal is not run a second time for this screen and the two surfaces
// cannot disagree about what is coming.
ColumnLayout {
    id: root

    property color accent: "@uiAccent@"
    // The shared CalendarModel. Null until shell.qml has wired it.
    property var calendar: null

    // Two, always the soonest. The count beside the heading carries the
    // honest total; the panel is where you go for the list.
    readonly property int shown: 2
    readonly property var events: root.calendar ? root.calendar.upcomingEvents : []
    readonly property int total: root.events.length

    spacing: 0

    Text {
        Layout.fillWidth: true
        visible: root.events.length === 0
        // The exact string the desktop calendar widget uses. An absent khal
        // and an empty diary look the same here on purpose - there is no
        // useful difference from across a room.
        text: "No upcoming events"
        color: "@mutedColor@"
        font.family: "Inter"
        font.pixelSize: 14
        font.weight: Font.DemiBold
    }

    Repeater {
        model: root.events.slice(0, root.shown)

        delegate: ColumnLayout {
            id: row
            required property var modelData
            required property int index

            Layout.fillWidth: true
            spacing: 0

            readonly property bool allDay: row.modelData["all-day"] === "True"

            // "Tomorrow" and "Today" rather than a date you have to work out,
            // and a plain date past that. upcomingEvents spans the whole
            // fetched window, so the second entry is regularly weeks away.
            readonly property string dayLabel: {
                if (!root.calendar) return "";
                const when = root.calendar.eventDateTime(row.modelData);
                const today = new Date();
                const tomorrow = new Date();
                tomorrow.setDate(today.getDate() + 1);
                if (root.calendar.sameDay(when, today)) return "Today";
                if (root.calendar.sameDay(when, tomorrow)) return "Tomorrow";
                return Qt.formatDateTime(when, "ddd d MMM");
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 11
                Layout.bottomMargin: 11
                Layout.preferredHeight: 2
                visible: row.index > 0
                radius: 1
                color: "@dividerColor@"
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                Text {
                    Layout.preferredWidth: 70
                    Layout.alignment: Qt.AlignTop
                    // An all-day entry has no time to print, so the column
                    // says so at label size rather than inventing 00:00.
                    text: row.allDay ? "ALL DAY" : row.modelData["start-time"]
                    color: root.accent
                    font.family: "Inter"
                    font.pixelSize: row.allDay ? 11 : 15
                    font.weight: Font.ExtraBold
                    font.letterSpacing: row.allDay ? 1.2 : 0
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3

                    Text {
                        Layout.fillWidth: true
                        text: row.modelData["title"] || "(untitled)"
                        color: "@clockColor@"
                        font.family: "Inter"
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        // Two lines, then elide. Two is enough for
                        // "Soutenance - projet systeme, salle 404"; past that
                        // the card would eat the notifications below it.
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        // PlainText, never StyledText: a title is whatever
                        // the organiser typed, and markup in it is text.
                        textFormat: Text.PlainText
                    }

                    Text {
                        Layout.fillWidth: true
                        text: row.dayLabel
                              + (row.modelData["location"] ? " · " + row.modelData["location"] : "")
                        color: "@mutedColor@"
                        font.family: "Inter"
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                }
            }
        }
    }
}
