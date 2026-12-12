import EventKit
import SwiftUI

/// The Today strip's Up Next tile (asked 2026-11-12: "an 'up next' tile for whatever is next on
/// the calendar, if wanted"): the next event on this device's calendars, the ones chosen in
/// Settings › Agent › Calendars. Read again when the calendars change and each minute the tile is
/// on screen, so a finished event gives way to the next. Never asks for access by itself; turning
/// the tile on does.
@Observable
final class CalendarUpNext {
    static let shared = CalendarUpNext()

    nonisolated struct Event: Equatable, Identifiable, Sendable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var location: String?
        var color: Color?

        /// Under way at `now`.
        func isOn(at now: Date) -> Bool { start <= now && end > now }
    }

    private(set) var next: Event?
    /// Every event read, the week ahead (from a few hours back), soonest first: the Today page
    /// lists what's left of the day from it (2026-12-06, option A: Today is only the day).
    private(set) var soon: [Event] = []
    @ObservationIgnored private var changes: NSObjectProtocol?
    /// The latest reading asked for: an older one coming back later is dropped.
    @ObservationIgnored private var reading = 0

    var canRead: Bool {
        #if DEBUG
        if Self.demo { return true }
        #endif
        return EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    #if DEBUG
    /// `-echo.demoDay drawer`: made-up events at the story's times, as if the calendar were read.
    static var demo: Bool { DemoDay.scene == "drawer" }
    #endif

    /// Asks for calendar access when it hasn't been asked yet. True once Redde may read them.
    func ask() async -> Bool { await CalendarReader.shared.allowed(.event) }

    /// Reads the next event again, off the main actor (`CalendarReader`): `next` follows a moment later.
    func refresh(now: Date = .now) {
        #if DEBUG
        if Self.demo {
            soon = DemoDay.upNext
            next = Self.pick(soon, now: DemoDay.clock(now))
            return
        }
        #endif
        guard canRead else {
            if next != nil { next = nil }
            if !soon.isEmpty { soon = [] }
            return
        }
        if changes == nil {
            changes = NotificationCenter.default.addObserver(forName: CalendarReader.changed, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { CalendarUpNext.shared.refresh() }
            }
        }
        reading += 1
        let turn = reading
        Task {
            let events = await CalendarReader.shared.read { store -> [Event]? in
                let calendars = DeviceCalendar.shared(in: store)
                guard calendars?.isEmpty != true, let end = Calendar.current.date(byAdding: .day, value: 7, to: now) else { return nil }
                // From a few hours back, so an event under way is found too.
                return store.events(matching: store.predicateForEvents(withStart: now.addingTimeInterval(-6 * 3600), end: end, calendars: calendars))
                    .filter { !$0.isAllDay && !Self.declined($0) }
                    .map { Event(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? String(localized: "(untitled)", comment: "A calendar event with no title"),
                                 start: $0.startDate, end: $0.endDate, location: $0.location, color: $0.calendar.map { Color(cgColor: $0.cgColor) }) }
            }
            guard turn == reading else { return }
            let found = events.flatMap { Self.pick($0, now: now) }
            if found != next { next = found }
            let all = (events ?? []).sorted { ($0.start, $0.end) < ($1.start, $1.end) }
            if all != soon { soon = all }
        }
    }

    /// The event to show: the first that hasn't ended, by when it starts. An event under way for
    /// more than three hours (a workday, a trip) is the day's background, not what's next.
    nonisolated static func pick(_ events: [Event], now: Date) -> Event? {
        events
            .filter { $0.end > now && !($0.start <= now && $0.end.timeIntervalSince($0.start) > 3 * 3600) }
            .min { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// What's left of the day: the events today that haven't ended, under way first, by when they
    /// start. A long one under way (a workday, a trip) stays: on the day's list it is the day.
    nonisolated static func restOfDay(_ events: [Event], now: Date, calendar: Calendar = .current) -> [Event] {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return events.filter { $0.end > now && $0.start < tomorrow }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// Up Next on Today: what's on now and the next to start, and the rest of the day apart, for a
    /// "3 more" row (12-11 on the iPad, near 1 am: "displayed all of the calendar… Not just what's
    /// next": the rest of the day was all of it). A long one under way (a workday, a trip) is the
    /// day's background, as `pick` has it: with the rest, unless it's all there is.
    nonisolated static func upNext(_ events: [Event], now: Date, calendar: Calendar = .current) -> (shown: [Event], later: [Event]) {
        let today = restOfDay(events, now: now, calendar: calendar)
        let background = { (event: Event) in event.isOn(at: now) && event.end.timeIntervalSince(event.start) > 3 * 3600 }
        var shown = today.filter { $0.isOn(at: now) && !background($0) }
        if let next = today.first(where: { $0.start > now }) { shown.append(next) }
        if shown.isEmpty, let first = today.first { shown = [first] }
        return (shown, today.filter { !shown.contains($0) })
    }

    /// How long until it, for a pill beside it: "until 3:00 PM" while it's on, "in 25 min" or
    /// "in 3 hr" today, else "Tomorrow" or the weekday (its time is beside it already).
    static func pill(_ event: Event, now: Date) -> String {
        let calendar = Calendar.current
        if event.isOn(at: now) || event.start.timeIntervalSince(now) < 3600 { return when(event, now: now) }
        if calendar.isDate(event.start, inSameDayAs: now) {
            let span = Duration.seconds(event.start.timeIntervalSince(now))
                .formatted(.units(allowed: [.hours], width: .abbreviated, fractionalPart: .hide(rounded: .down)))
            return String(localized: "in \(span)", comment: "An event card: it starts in this long")
        }
        if calendar.isDateInTomorrow(event.start) { return String(localized: "Tomorrow", comment: "An agenda card's day") }
        return event.start.formatted(.dateTime.weekday(.wide))
    }

    nonisolated private static func declined(_ event: EKEvent) -> Bool {
        event.attendees?.first(where: \.isCurrentUser)?.participantStatus == .declined
    }

    /// When it is, in a few words: "until 3:00 PM" while it's on, "in 25 min" within the hour,
    /// a time today, "Tomorrow 9:00 AM", else the weekday and time.
    static func when(_ event: Event, now: Date) -> String {
        let time = event.start.formatted(date: .omitted, time: .shortened)
        if event.isOn(at: now) {
            return String(localized: "until \(event.end.formatted(date: .omitted, time: .shortened))", comment: "Today strip, Up Next: the event under way ends at this time")
        }
        let minutes = Int(event.start.timeIntervalSince(now) / 60)
        if minutes < 60 {
            let span = Duration.seconds(max(1, minutes) * 60).formatted(.units(allowed: [.minutes], width: .abbreviated))
            return String(localized: "in \(span)", comment: "An event card: it starts in this long")
        }
        let calendar = Calendar.current
        if calendar.isDate(event.start, inSameDayAs: now) { return time }
        if calendar.isDateInTomorrow(event.start) {
            return String(localized: "Tomorrow \(time)", comment: "Today strip, Up Next: the next event is tomorrow at this time")
        }
        return event.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}
