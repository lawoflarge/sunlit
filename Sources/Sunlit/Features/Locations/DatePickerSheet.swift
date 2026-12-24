import SwiftUI
import SunlitCore

/// When.
///
/// The calendar is never disabled. A locked control that cannot even be looked
/// at teaches nobody what the purchase buys, so the whole year stays open, the
/// sky behind the sheet repaints for whatever day is under the finger, and the
/// lock sits on the one control that would commit the change, with the reason
/// beside it.
struct DatePickerSheet: View {

    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale

    @State private var selection = Date()
    @State private var hasSeeded = false
    @State private var choice: PaywallChoice?
    @State private var confirmedDay = false

    var body: some View {
        // The sky of the day being chosen, at the same clock time as now, so
        // the gradient answers the question before the button does.
        let moment = SkyMoment.at(JulianDay(date: previewInstant), place: state.place)
        let altitude = moment.sun.altitude

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SunlitSheetHeader(
                    title: String(
                        localized: "date.title",
                        defaultValue: "Date",
                        comment: "Title of the date picker sheet"
                    )
                )

                DatePicker(
                    selection: $selection,
                    displayedComponents: [.date]
                ) {
                    Text(pickerLabel)
                }
                .datePickerStyle(.graphical)
                .environment(\.timeZone, placeCalendar.timeZone)
                .labelsHidden()
                .accessibilityLabel(Text(pickerLabel))

                HairlineDivider()

                todayButton

                confirmSection(altitude: altitude)

                Text(zoneNote)
                    .font(SunlitType.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .sunlitSheetSky(
            solarAltitude: altitude,
            moonIllumination: moment.moonPhase.illuminatedFraction
        )
        .onAppear {
            guard !hasSeeded else { return }
            selection = state.day
            hasSeeded = true
        }
        .sheet(item: $choice, onDismiss: {
            if confirmedDay { dismiss() }
        }) { requested in
            PaywallView(choice: requested, onConfirmed: { confirmedDay = true })
        }
        .onChange(of: placeCalendar.timeZone) { oldZone, _ in
            // A new fix can change the local date while the offer is open.
            choice = nil
            var oldCalendar = placeCalendar
            oldCalendar.timeZone = oldZone
            let day = oldCalendar.dateComponents([.year, .month, .day], from: selection)
            selection = placeCalendar.date(from: day) ?? state.day
        }
    }

    // MARK: Controls

    private var todayButton: some View {
        Button {
            selection = Date()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sun.max")
                    .imageScale(.small)
                    .accessibilityHidden(true)
                Text(todayTitle).font(SunlitType.body)
                Spacer(minLength: 8)
                Text(freeTag).sunlitLabel()
            }
            .frame(minHeight: SunlitLayout.minimumTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(todayTitle))
        .accessibilityHint(Text(freeTag))
    }

    /// The confirm button is always here, in the same place, at the same size.
    ///
    /// Locked it wears a lock and leads to the paywall instead of committing,
    /// and the reason is set out directly beneath it. A control that disappears
    /// when it is gated teaches nobody what the purchase buys and makes the free
    /// app look like it is missing pieces.
    @ViewBuilder
    private func confirmSection(altitude: Double) -> some View {
        let locked = !selectionIsAllowed

        VStack(alignment: .leading, spacing: 12) {
            Button {
                if !selectionIsAllowed {
                    choice = .day(selection, in: placeCalendar.timeZone)
                } else {
                    commit()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: locked ? "lock.fill" : "checkmark")
                        .imageScale(.small)
                        .accessibilityHidden(true)
                    Text(confirmTitle).font(SunlitType.body)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                // Inside the label, with the shape, because that is what the
                // finger lands on. Outside the button the frame grows the
                // layout and leaves the hit area at the height of the padded
                // text, which is forty points at the default type size and
                // short of the minimum for the one control this sheet exists
                // to offer.
                .frame(maxWidth: .infinity, minHeight: SunlitLayout.minimumTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(
                        SkyPalette.componentBorder(solarAltitude: altitude),
                        lineWidth: 1 / displayScale
                    )
            }
            .accessibilityLabel(Text(confirmTitle))
            .accessibilityHint(Text(locked ? lockedHint : confirmHint))

            if locked {
                Text(gateReason)
                    .font(SunlitType.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var confirmHint: String {
        String(
            localized: "date.confirm.hint",
            defaultValue: "Applies this day to all four views.",
            comment: "Spoken hint on the confirm button in the date sheet"
        )
    }

    private var lockedHint: String {
        String(
            localized: "date.locked.hint",
            defaultValue: "Locked. Opens Sunlit Pro.",
            comment: "Spoken hint on the confirm button when another day is not unlocked"
        )
    }

    // MARK: Gate

    /// Today is free, at any place. Anything else is `anyDate`.
    private var selectionIsAllowed: Bool {
        selectedDayIsToday || state.pro.allows(.anyDate)
    }

    private var selectedDayIsToday: Bool {
        placeCalendar.isDateInToday(selection)
    }

    private func commit() {
        state.day = state.place.localTime(on: selection, hour: 12)
        // A day change moves the whole app; leaving the scrubber where it was
        // would show yesterday's clock time on a new date without saying so.
        state.resumeLiveTime()
        dismiss()
    }

    // MARK: Time

    private var placeCalendar: Calendar { state.place.localCalendar }

    /// The chosen day at the same clock time the app is currently showing.
    private var previewInstant: Date {
        let clock = placeCalendar.dateComponents([.hour, .minute, .second], from: state.instant)
        return state.place.localTime(on: selection, hour: clock.hour ?? 12,
                                     minute: clock.minute ?? 0, second: clock.second ?? 0)
    }

    // MARK: Text

    private var pickerLabel: String {
        String(
            localized: "date.picker",
            defaultValue: "Day",
            comment: "Label of the calendar in the date sheet"
        )
    }

    private var todayTitle: String {
        String(
            localized: "date.today",
            defaultValue: "Back to today",
            comment: "Button that returns the calendar to the current day"
        )
    }

    private var freeTag: String {
        String(
            localized: "date.free",
            defaultValue: "Free",
            comment: "Marks today as costing nothing"
        )
    }

    private var confirmTitle: String {
        String(
            localized: "date.confirm",
            defaultValue: "Show this day",
            comment: "Button that applies the chosen date to every view"
        )
    }

    private var gateReason: String {
        String(
            localized: "date.gate",
            defaultValue: "Today at your current location is free forever, in all four views. Any other day is part of Sunlit Pro. The calendar stays open either way, so you can see what you would be looking at.",
            comment: "Explains why another day cannot be confirmed without the purchase"
        )
    }

    private var zoneNote: String {
        String(
            localized: "date.zone",
            defaultValue: "Days run on the clock of \(state.place.name), not on your own.",
            comment: "Explains that the selected day is interpreted in the place's own time zone"
        )
    }
}
