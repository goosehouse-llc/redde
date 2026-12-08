import Foundation
import os

/// Settings → General → Default Bot (asked 2026-12-06: "an option to default to a specific bot if
/// wanted"): a bot whose chat Redde opens in, and that voice from outside the chat talks to: Siri,
/// the Action button, a control, "Listen whenever Redde opens", and the car as it connects. New
/// Chat, the chat list and the main agent's own face (Your Agents) still go to the main agent, and
/// a notification, a widget or "Ask Home in Redde" still opens what it names.
///
/// One open at a time: Redde opening and its first moment in front can both ask, and a bot's chat
/// opened twice at once raced its own transcript.
@MainActor
final class DefaultBot {
    static let shared = DefaultBot()

    /// The open under way: a second asker waits for it.
    private var opening: Task<Bool, Never>?
    /// Redde opening's (`openAtStart`), tried again for a few seconds: voice asked for meanwhile
    /// stops its waiting.
    private var launching: Task<Bool, Never>?

    /// The waits between tries as Redde opens: a Dashboard not answering yet, or no bots read yet
    /// (as a bot's face tapped on Your Agents met, 2026-11-24).
    static let launchWaits: [Double] = [0, 1, 2, 4]

    /// The default bot's profile on the server in use, when one is set and bots can be had here.
    static func profile(_ settings: Settings = .shared) -> String? {
        guard let profile = settings.defaultBotHere, BotDirectory.available(settings) else { return nil }
        return profile
    }

    /// What Settings offers (12-07, he looked for Sol in the list): the main agent's own Bot Chat
    /// first, as the Bots tab has it, then the other bots. None stays "where I left off".
    static func choices(_ bots: [HermesBot]) -> [HermesBot] {
        bots.filter(\.isDefault) + bots.filter { !$0.isDefault }
    }

    /// The chat on screen may be left for it: no reply coming in it, no message waiting to send.
    static func mayLeave(_ conversation: Conversation) -> Bool {
        !conversation.isStreaming && conversation.outbox.isEmpty
    }

    /// Redde opening, or the car connecting: the default bot's chat in place of the one on screen.
    /// Tried again for a few seconds, unless `stop` says something else was asked for meanwhile (a
    /// notification's chat, Siri, a press in the car) or the person moved on (another chat opened, a
    /// message sent). True once it is open.
    func openAtStart(in conversation: Conversation, settings: Settings = .shared,
                     waits: [Double] = DefaultBot.launchWaits, stop: @escaping @MainActor () -> Bool) async -> Bool {
        guard Self.profile(settings) != nil else { return false }
        // The last conversation may still be coming off the disk: what is on screen is that one.
        await conversation.initialLoad?.value
        let identity = conversation.identity
        let task = Task { [weak self] () -> Bool in
            guard let self else { return false }
            return await self.open(in: conversation, settings: settings, waits: waits) {
                stop() || conversation.identity != identity
            }
        }
        launching = task
        let opened = await task.value
        if launching == task { launching = nil }
        return opened
    }

    /// Voice from outside the chat: the default bot's chat, once (`openAtStart`'s tries stop, and
    /// this one asks now). True when it is open, so voice carries on in it as the Talk button does.
    func openForVoice(in conversation: Conversation, settings: Settings = .shared) async -> Bool {
        guard Self.profile(settings) != nil else { return false }
        if let launching {
            launching.cancel()
            _ = await launching.value
        }
        return await open(in: conversation, settings: settings, waits: [0]) { false }
    }

    /// The default bot's chat in `conversation`: true once it is open (or was already); false with
    /// none set, bots not to be had here, the chat on screen not to be left, or no such bot.
    func open(in conversation: Conversation, settings: Settings = .shared, waits: [Double],
              stop: @escaping @MainActor () -> Bool) async -> Bool {
        while let opening { _ = await opening.value }
        guard let profile = Self.profile(settings) else { return false }
        if Self.isOpen(profile, in: conversation) { return true }
        let task = Task { () -> Bool in
            for wait in waits {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                if Self.isOpen(profile, in: conversation) { return true }
                guard !Task.isCancelled, !stop(), Self.profile(settings) == profile, Self.mayLeave(conversation) else { return false }
                do {
                    if BotDirectory.apiOnly(settings), BotDirectory.shared.key != settings.connectionKey {
                        await BotDirectory.shared.refreshAPI(settings: settings)
                    }
                    if try await conversation.goToBot(profile, mainName: settings.headerTitle) {
                        Self.log.info("opened the default bot's chat")
                        return true
                    }
                } catch is CancellationError {
                    return Self.isOpen(profile, in: conversation)
                } catch {
                    Self.log.error("the default bot's chat didn't open: \(String(describing: error), privacy: .public)")
                }
            }
            Self.log.notice("the default bot's chat didn't open: not on the server, or not reached")
            return false
        }
        opening = task
        let opened = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        opening = nil
        return opened
    }

    /// Its chat is the one open: by profile, or by a name the profile had before a rename.
    static func isOpen(_ profile: String, in conversation: Conversation) -> Bool {
        guard let open = conversation.bot?.profile else { return false }
        return open == profile || BotDirectory.shared.roster?.named(profile)?.name == open
    }

    private static let log = Logger(subsystem: "com.goosehouse.echo", category: "default-bot")
}
