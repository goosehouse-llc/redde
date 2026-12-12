import SwiftUI

/// Cooking mode (asked 2026-12-11: "step through the recipe hands-free by voice"): a recipe a
/// step at a time, big enough to read from the counter, with the screen kept on. Each step shows
/// the ingredients it uses, in the amounts for the servings and units chosen on the card, and a
/// timer for each time it gives. Back and Next, a swipe, or the arrow keys move between steps.
/// Hands-free, it reads each step aloud and listens for "next", "back", "repeat", "ingredients",
/// "timer", "how much…" and "stop" (`CookingVoice`).
struct CookingView: View {
    let recipe: ReplyCard.Recipe
    /// The ingredients as the card shows them (servings and units chosen there).
    let lines: [RecipeCard.Line]
    /// The steps in the units chosen there.
    let steps: [String]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var index = 0
    @State private var voice = CookingVoice()
    @State private var timers = CookingTimers.shared
    @State private var showIngredients = false
    /// Hands-free when it was last left on: on again next time.
    @AppStorage("cooking.handsFree") private var handsFree = false
    @State private var wasAwake = false
    @State private var rang = 0
    @State private var forward = true

    private var step: String { steps.indices.contains(index) ? steps[index] : "" }
    private var isLast: Bool { index >= steps.count - 1 }
    private var stepTimers: [CookingSteps.Timer] { CookingSteps.timers(in: step) }
    private var used: [Int] { CookingSteps.uses(step, names: recipe.ingredients.map(\.name)).filter { lines.indices.contains($0) } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ProgressView(value: Double(index + 1), total: Double(max(steps.count, 1)))
                    .tint(theme.accent)
                    .padding(.horizontal, 20).padding(.top, 6)
                    .accessibilityHidden(true)
                ScrollView {
                    page
                        .id(index)
                        .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                                removal: .opacity))
                }
                .scrollBounceBehavior(.basedOnSize)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 40).onEnded { drag in
                    guard abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
                    if drag.translation.width < -60 { go(to: index + 1) } else if drag.translation.width > 60 { go(to: index - 1) }
                })
                if !timers.running.isEmpty { runningTimers }
                if voice.isOn || voice.problem != nil { voiceStatus }
                controls
            }
            .navigationTitle(recipe.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Close", systemImage: "xmark") }
                        .accessibilityIdentifier("cooking.close")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { showIngredients = true } label: { Label(String(localized: "Ingredients", comment: "Cooking mode: the recipe's whole ingredient list"), systemImage: "list.bullet") }
                        .disabled(lines.isEmpty)
                    Button { toggleHandsFree() } label: {
                        Label(voice.isOn ? String(localized: "Hands-Free Off", comment: "Cooking mode: turns off listening and reading aloud")
                                         : String(localized: "Hands-Free", comment: "Cooking mode: reads each step aloud and listens for next, back, repeat"),
                              systemImage: voice.isOn ? "mic.fill" : "mic")
                    }
                    .accessibilityIdentifier("cooking.handsFree")
                }
            }
            .sheet(isPresented: $showIngredients) { ingredientsSheet }
        }
        .tint(theme.accent)
        .sensoryFeedback(.success, trigger: rang)
        .onAppear {
            wasAwake = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
            voice.onCommand = { handle($0) }
            timers.onDone = { timer in
                rang += 1
                if voice.isOn { voice.say(String(localized: "\(timer.title): time's up.", bundle: VoiceWords.current.bundle, comment: "Cooking mode, said aloud: a timer ran out (what it was for)")) }
            }
            if handsFree, !steps.isEmpty { voice.turnOn(reading: spoken(index)) }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = wasAwake
            voice.turnOff()
            timers.onDone = nil
            timers.clearDone()
        }
    }

    // MARK: The step

    private var page: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Step \(index + 1) of \(steps.count)", comment: "Where a step is, of how many: a goal's next step in its plan (This Week), and cooking mode's step in a recipe")
                .chatFont(.subheadline, weight: .semibold).foregroundStyle(.secondary)
                .textCase(.uppercase).tracking(0.6)
                .accessibilityIdentifier("cooking.position")
            Text(step)
                .chatFont(.title, weight: .medium)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityIdentifier("cooking.step")
            if !used.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("You'll need", comment: "Cooking mode: over the ingredients a step uses, with their amounts")
                        .chatFont(.subheadline, weight: .semibold).foregroundStyle(.secondary)
                    ForEach(used, id: \.self) { i in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(theme.accent).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                            Text(lines[i].shown).chatFont(.title3)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 16))
            }
            if !stepTimers.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(stepTimers, id: \.self) { timer in
                        Button { start(timer) } label: {
                            Label {
                                Text("Timer for \(timer.said)", comment: "Cooking mode: starts a timer for a time the step gives (\"10 minutes\")")
                            } icon: {
                                Image(systemName: "timer")
                            }
                            .chatFont(.headline)
                            .frame(minHeight: 30)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .accessibilityIdentifier("cooking.timer")
                    }
                }
            }
        }
        .frame(maxWidth: 680, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24).padding(.vertical, 20)
    }

    // MARK: Timers running

    private var runningTimers: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(timers.running) { timer in
                        let done = timer.isDone(at: context.date)
                        HStack(spacing: 8) {
                            Image(systemName: done ? "bell.fill" : "timer").symbolEffect(.bounce, value: done)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(timer.title).chatFont(.caption).foregroundStyle(.secondary).lineLimit(1)
                                if done {
                                    Text("Time's up", comment: "Cooking mode: a timer that has run out").chatFont(.headline)
                                } else {
                                    Text(timerInterval: context.date ... max(context.date, timer.ends), countsDown: true)
                                        .chatFont(.headline).monospacedDigit()
                                }
                            }
                            Button { timers.cancel(timer.id) } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(done ? Text("Put away", comment: "Cooking mode: dismisses a timer that has run out")
                                                     : Text("Cancel timer", comment: "Cooking mode: stops a running timer"))
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(done ? AnyShapeStyle(theme.accent.opacity(0.25)) : AnyShapeStyle(Color.primary.opacity(0.06)), in: .capsule)
                        .accessibilityElement(children: .contain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: Hands-free

    private var voiceStatus: some View {
        HStack(spacing: 10) {
            if let problem = voice.problem, !voice.isOn {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(problem).chatFont(.footnote)
            } else {
                Image(systemName: voice.phase == .reading ? "speaker.wave.2.fill" : "mic.fill")
                    .foregroundStyle(theme.accent)
                    .symbolEffect(.variableColor.iterative, isActive: voice.phase == .listening)
                Group {
                    switch voice.phase {
                    case .reading: Text("Reading step \(index + 1)…", comment: "Cooking mode, hands-free: a step is being read aloud")
                    case .listening: Text("Say “next”, “back”, “repeat”, “ingredients” or “timer”.", comment: "Cooking mode, hands-free: what can be said while it listens")
                    default: Text("Getting the microphone ready…", comment: "Cooking mode, hands-free: starting")
                    }
                }
                .chatFont(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cooking.voice")
    }

    private func toggleHandsFree() {
        if voice.isOn {
            voice.turnOff()
            handsFree = false
        } else {
            handsFree = true
            voice.turnOn(reading: spoken(index))
        }
    }

    /// A step as it's read aloud: "Step 3. Simmer for 10 minutes."
    private func spoken(_ i: Int) -> String {
        guard steps.indices.contains(i) else { return "" }
        return String(localized: "Step \(i + 1). \(steps[i])", bundle: VoiceWords.current.bundle, comment: "Cooking mode, said aloud: a step's number and its words")
    }

    private func handle(_ command: CookingCommand) {
        let words = VoiceWords.current.bundle
        switch command {
        case .next:
            if isLast { voice.say(String(localized: "That was the last step.", bundle: words, comment: "Cooking mode, said aloud: Next after the last step")) }
            else { go(to: index + 1) }
        case .back:
            if index == 0 { voice.say(spoken(0)) } else { go(to: index - 1) }
        case .again:
            voice.say(spoken(index))
        case .step(let n):
            if steps.indices.contains(n - 1) { go(to: n - 1) }
            else { voice.say(String(localized: "There are \(steps.count) steps.", bundle: words, comment: "Cooking mode, said aloud: a step asked for that isn't there")) }
        case .ingredients:
            let these = used.isEmpty ? Array(lines.indices) : used
            let list = these.map { lines[$0].spoken }.joined(separator: "; ")
            voice.say(list.isEmpty ? String(localized: "This recipe lists no ingredients.", bundle: words, comment: "Cooking mode, said aloud") : list)
        case .timer:
            if let timer = stepTimers.first {
                start(timer)
                voice.say(String(localized: "Timer set for \(timer.said).", bundle: words, comment: "Cooking mode, said aloud: a timer was started for the step's time"))
            } else {
                voice.say(String(localized: "This step doesn't say how long.", bundle: words, comment: "Cooking mode, said aloud: Timer on a step with no time in it"))
            }
        case .howMuch(let what):
            if let line = Self.line(for: what, names: recipe.ingredients.map(\.name), lines: lines) { voice.say(line.spoken) }
            else { voice.say(String(localized: "I can't find \(what) in this recipe.", bundle: words, comment: "Cooking mode, said aloud: How much… for an ingredient it doesn't have")) }
        case .stop:
            voice.turnOff()
        }
    }

    /// The ingredient "how much flour" asks about: by its name's last word, else anywhere in it.
    static func line(for asked: String, names: [String], lines: [RecipeCard.Line]) -> RecipeCard.Line? {
        let want = CookingSteps.head(of: asked) ?? asked.lowercased()
        let byHead = names.indices.first { CookingSteps.head(of: names[$0]) == want }
        let anywhere = names.indices.first { names[$0].lowercased().contains(want) }
        return (byHead ?? anywhere).flatMap { lines.indices.contains($0) ? lines[$0] : nil }
    }

    private func go(to new: Int) {
        guard steps.indices.contains(new), new != index else { return }
        forward = new > index
        withAnimation(.snappy(duration: 0.3)) { index = new }
        if voice.isOn { voice.say(spoken(new)) }
    }

    private func start(_ timer: CookingSteps.Timer) {
        timers.start(timer.seconds, title: recipe.title + ": " + timer.said)
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 12) {
            Button { go(to: index - 1) } label: {
                Label("Back", systemImage: "chevron.left").frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered)
            .disabled(index == 0)
            .keyboardShortcut(.leftArrow, modifiers: [])
            .accessibilityIdentifier("cooking.back")
            Button { if isLast { dismiss() } else { go(to: index + 1) } } label: {
                Label(isLast ? String(localized: "Done") : String(localized: "Next"), systemImage: isLast ? "checkmark" : "chevron.right")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.rightArrow, modifiers: [])
            .accessibilityIdentifier("cooking.next")
        }
        .controlSize(.large)
        .chatFont(.headline)
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 16)
    }

    private var ingredientsSheet: some View {
        NavigationStack {
            List(lines.indices, id: \.self) { i in
                Text(lines[i].shown).chatFont(.body)
            }
            .navigationTitle(String(localized: "Ingredients", comment: "Cooking mode: the recipe's whole ingredient list"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showIngredients = false } } }
        }
        .presentationDetents([.medium, .large])
        .macSheetSize(width: 420, height: 520)
    }
}
