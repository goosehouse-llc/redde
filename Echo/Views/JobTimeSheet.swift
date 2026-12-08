import SwiftUI

/// Change Time (asked 2026-11-11: "I can't seem to change the runtime of the daily briefings"):
/// when a scheduled job runs, picked as a bot's routine is (`RoutineWhenSection`), with nothing
/// else about the job changed. From a briefing's tile and sheet (`BriefingTimeSheet`) and from a
/// job on Planned.
struct JobTimeSheet: View {
    let job: CronJob
    var onDone: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var when = RoutineWhen()
    @State private var custom: String?
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            JobTimeForm(job: job, when: $when, custom: $custom, problem: problem)
                .navigationTitle(ComingUp.describe(job).title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        if working { ProgressView() } else {
                            Button("Save") { save() }.disabled(custom != nil)
                        }
                    }
                }
        }
        .onAppear {
            if let read = RoutineWhen(schedule: job.schedule) { when = read } else { custom = job.schedule }
        }
        .interactiveDismissDisabled(working)
    }

    private func save() {
        guard let backend = CronBackend.current() else { problem = String(localized: "No gateway configured."); return }
        working = true
        problem = nil
        Task {
            defer { working = false }
            do {
                try await backend.reschedule(job.id, schedule: when.schedule, profile: job.profile)
                onDone()
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

/// The form itself: the job's next run, and when it runs.
private struct JobTimeForm: View {
    let job: CronJob
    @Binding var when: RoutineWhen
    @Binding var custom: String?
    let problem: String?

    var body: some View {
        Form {
            RoutineWhenSection(when: $when, custom: $custom)
            if let next = job.nextRunAt {
                Section {
                    LabeledContent("Next run") { Text(next, format: .dateTime.weekday().hour().minute()) }
                } footer: {
                    Text("Only when it runs changes; what it does stays as it is.", comment: "Change Time: under the next run")
                }
            }
            if let problem {
                Section { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
        }
    }
}

/// Change Time for a briefing: its job found on the server first (the briefing knows only its id).
struct BriefingTimeSheet: View {
    let briefing: AgentBriefing
    @Environment(\.dismiss) private var dismiss
    @State private var job: CronJob?
    @State private var problem: String?

    var body: some View {
        if let job {
            JobTimeSheet(job: job)
        } else {
            NavigationStack {
                Group {
                    if let problem {
                        ContentUnavailableView(String(localized: "Can't Change the Time", comment: "Change Time on a briefing whose job wasn't found"),
                                               systemImage: "clock.badge.questionmark", description: Text(problem))
                    } else {
                        ProgressView()
                    }
                }
                .navigationTitle(briefing.heading)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
            .task { await find() }
        }
    }

    private func find() async {
        switch await BriefingJob.find(briefing) {
        case let .success(found): job = found
        case let .failure(why): problem = why.text
        }
    }
}

/// A briefing's job, found on the server: the briefing knows only its id and whose it is.
enum BriefingJob {
    struct Problem: Error { let text: String }

    static func find(_ briefing: AgentBriefing) async -> Result<CronJob, Problem> {
        #if DEBUG
        // The day's videos: the briefing's job from the demo's own (`DemoDay.briefingJobs`).
        if DemoDay.on, let found = DemoDay.briefingJobs.first(where: { $0.id == briefing.job }) { return .success(found) }
        #endif
        guard let id = briefing.job, let backend = CronBackend.current() else {
            return .failure(Problem(text: String(localized: "No gateway configured.")))
        }
        do {
            let jobs = try await backend.list()
            let profile = briefing.profile ?? "default"
            if let found = jobs.first(where: { $0.id == id && ($0.profile ?? "default") == profile }) ?? jobs.first(where: { $0.id == id }) {
                return .success(found)
            }
            return .failure(Problem(text: String(localized: "Its job isn't on your Hermes any more, or it is a bot's that only the Hermes Dashboard lists.",
                                                 comment: "Change Time on a briefing: its job wasn't found")))
        } catch {
            return .failure(Problem(text: error.localizedDescription))
        }
    }
}

/// Edit Job… on a briefing (asked 2026-12-05: "when there is a today card for a scheduled task,
/// allow an option to alter the scheduled task somehow"): when its job runs, what it asks, paused
/// or not, or the job gone. What it asks only for the person's own routines: Redde's own jobs (the
/// daily ones, heads-ups, watches, follow-ups, goals) are written by Redde, which reads their
/// answers in a set form. The job's name, with Redde's marks in it, and where it delivers stay.
struct JobEditSheet: View {
    let job: CronJob
    var onDone: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var when = RoutineWhen()
    @State private var custom: String?
    @State private var prompt = ""
    @State private var paused = false
    @State private var working = false
    @State private var deleting = false
    @State private var problem: String?

    private var title: String { ComingUp.describe(job).title }
    private var asksEditable: Bool { Self.asksEditable(job) }
    private var wasPaused: Bool { Self.isPaused(job) }
    private var trimmedPrompt: String { prompt.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var edits: Edits { Self.edits(of: job, when: when, custom: custom, prompt: prompt, paused: paused) }
    private var changed: Bool { edits != Edits() }

    /// What Save sends, each only if it changed.
    struct Edits: Equatable {
        var schedule: String?
        var prompt: String?
        var paused: Bool?
    }

    static func asksEditable(_ job: CronJob) -> Bool { ComingUp.describe(job).kind == .routine && !job.promptIsPreview }
    static func isPaused(_ job: CronJob) -> Bool { job.state == .paused || !job.enabled }

    /// The schedule only if the time was changed: compared as Hermes would be sent it (a
    /// `RoutineWhen` read twice differs in its unused one-off date), and one the picker can't
    /// show (`custom`) left as it is. What it asks only where it may be changed, and never empty.
    static func edits(of job: CronJob, when: RoutineWhen, custom: String?, prompt: String, paused: Bool) -> Edits {
        var edits = Edits()
        if custom == nil, RoutineWhen(schedule: job.schedule)?.schedule != when.schedule { edits.schedule = when.schedule }
        let asks = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if asksEditable(job), !asks.isEmpty, asks != job.prompt.trimmingCharacters(in: .whitespacesAndNewlines) { edits.prompt = asks }
        if paused != isPaused(job) { edits.paused = paused }
        return edits
    }

    var body: some View {
        NavigationStack {
            Form {
                RoutineWhenSection(when: $when, custom: $custom)
                Section {
                    if asksEditable {
                        TextField("What should Redde do?", text: $prompt, axis: .vertical).lineLimit(3 ... 12)
                    } else {
                        Text(job.prompt).chatFont(.callout).foregroundStyle(.secondary).lineLimit(6)
                    }
                } header: {
                    Text("What It Asks", comment: "Edit Job on a briefing: the section with what the job asks the agent each time it runs")
                } footer: {
                    if !asksEditable {
                        Text("Redde writes what this one asks, so its words can't be changed here.",
                             comment: "Edit Job on a briefing: under the request of one of Redde's own jobs (a daily one, a watch, a heads-up)")
                    }
                }
                Section {
                    Toggle(String(localized: "Paused", comment: "A scheduled job's state"), isOn: $paused)
                    Button(role: .destructive) { deleting = true } label: {
                        Label { Text("Delete Job", comment: "Coming Up: confirming Delete on a scheduled job") } icon: { Image(systemName: "trash") }
                    }
                }
                if let problem {
                    Section { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if working { ProgressView() } else {
                        Button("Save") { save() }.disabled(!changed || (asksEditable && trimmedPrompt.isEmpty))
                    }
                }
            }
            .confirmationDialog(String(localized: "Delete \(title)?", comment: "Coming Up: confirming Delete on a scheduled job, by its title"),
                                isPresented: $deleting, titleVisibility: .visible) {
                Button(String(localized: "Delete Job", comment: "Coming Up: confirming Delete on a scheduled job"), role: .destructive) { delete() }
            }
        }
        .onAppear {
            if let read = RoutineWhen(schedule: job.schedule) { when = read } else { custom = job.schedule }
            prompt = job.prompt
            paused = wasPaused
        }
        .interactiveDismissDisabled(working || changed)
    }

    private func save() {
        #if DEBUG
        if DemoDay.on { act {}; return }
        #endif
        guard let backend = CronBackend.current() else { problem = String(localized: "No gateway configured."); return }
        let edits = edits
        act {
            try await backend.edit(job.id, schedule: edits.schedule, prompt: edits.prompt, profile: job.profile)
            if let pause = edits.paused { try await backend.setPaused(job.id, pause, profile: job.profile) }
        }
    }

    private func delete() {
        guard let backend = CronBackend.current() else { problem = String(localized: "No gateway configured."); return }
        act { try await backend.delete(job.id, profile: job.profile) }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        #if DEBUG
        // The day's videos: nothing to send, so as if it went.
        if DemoDay.on {
            onDone()
            dismiss()
            return
        }
        #endif
        working = true
        problem = nil
        Task {
            defer { working = false }
            do {
                try await work()
                onDone()
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

/// Edit Job… for a briefing: its job found on the server first.
struct BriefingEditSheet: View {
    let briefing: AgentBriefing
    @Environment(\.dismiss) private var dismiss
    @State private var job: CronJob?
    @State private var problem: String?

    var body: some View {
        if let job {
            JobEditSheet(job: job)
        } else {
            NavigationStack {
                Group {
                    if let problem {
                        ContentUnavailableView(String(localized: "Can't Edit the Job", comment: "Edit Job on a briefing whose job wasn't found"),
                                               systemImage: "questionmark.circle", description: Text(problem))
                    } else {
                        ProgressView()
                    }
                }
                .navigationTitle(briefing.heading)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
            .task {
                switch await BriefingJob.find(briefing) {
                case let .success(found): job = found
                case let .failure(why): problem = why.text
                }
            }
        }
    }
}
