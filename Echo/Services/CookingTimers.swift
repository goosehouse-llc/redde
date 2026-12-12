import Foundation
import Observation
import UserNotifications
import os

/// Kitchen timers from cooking mode (2026-12-11). Each counts down there, and rings when it's done
/// with Redde closed too: on the iPhone and iPad as an alarm (AlarmKit, as an agent's timers are:
/// through silent mode, its countdown on the Lock Screen); where that isn't allowed, and on the
/// Mac, as a notification.
@Observable
final class CookingTimers {
    static let shared = CookingTimers()

    struct Running: Identifiable, Equatable {
        let id: UUID
        /// What it's for ("Pasta: 10 minutes").
        var title: String
        var ends: Date
        var seconds: TimeInterval
        fileprivate(set) var alarm: String?
        fileprivate(set) var notification: String?
        func isDone(at now: Date = .now) -> Bool { now >= ends }
    }

    private(set) var running: [Running] = []
    /// Fires once for each that runs out while Redde is open, to say so.
    @ObservationIgnored var onDone: ((Running) -> Void)?
    @ObservationIgnored private let log = Logger(subsystem: "com.goosehouse.echo", category: "cooking")

    @discardableResult
    func start(_ seconds: TimeInterval, title: String) -> Running {
        let timer = Running(id: UUID(), title: String(title.prefix(80)), ends: .now.addingTimeInterval(seconds), seconds: seconds)
        running.append(timer)
        Task { await ring(timer) }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, let still = self.running.first(where: { $0.id == timer.id }) else { return }
            self.onDone?(still)
        }
        return timer
    }

    /// What will ring it: an alarm on the iPhone and iPad, else a notification.
    private func ring(_ timer: Running) async {
        #if os(iOS)
        do {
            let set = try await DeviceAlarms().set(.object(["title": .string(timer.title), "minutes": .number(timer.seconds / 60)]))
            if let id = set["set"]?["id"]?.string, let i = running.firstIndex(where: { $0.id == timer.id }) {
                running[i].alarm = id
                return
            }
        } catch {
            log.notice("cooking timer as a notification: \(String(describing: error))")
        }
        #endif
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        let content = UNMutableNotificationContent()
        content.title = timer.title
        content.body = String(localized: "Time's up.", comment: "A cooking mode timer's notification, under what it was for")
        content.sound = .default
        let id = "cooking-timer-" + timer.id.uuidString
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, timer.seconds), repeats: false))
        do {
            try await center.add(request)
            if let i = running.firstIndex(where: { $0.id == timer.id }) { running[i].notification = id }
        } catch {
            log.error("cooking timer: no notification: \(error.localizedDescription)")
        }
    }

    /// Stopped before it rings, or put away after.
    func cancel(_ id: UUID) {
        guard let timer = running.first(where: { $0.id == id }) else { return }
        running.removeAll { $0.id == id }
        if let notification = timer.notification {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notification])
        }
        #if os(iOS)
        if let alarm = timer.alarm, !timer.isDone() {
            Task { _ = try? await DeviceAlarms().cancel(.object(["id": .string(alarm)])) }
        }
        #endif
    }

    /// The ones that have rung, put away (cooking mode closed).
    func clearDone() {
        for timer in running where timer.isDone() { cancel(timer.id) }
    }
}
