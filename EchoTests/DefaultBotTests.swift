import Foundation
import Testing
@testable import Echo

/// Settings → General → Default Bot (`DefaultBot`): kept per server and per device, offered where
/// bots can be had, and opened only where it should be. Opening a bot's chat for real is the
/// server's part; these hold the decisions made before it.
@MainActor
struct DefaultBotTests {
    private func settings(_ tag: String = UUID().uuidString) -> Settings {
        let settings = Settings(defaults: UserDefaults(suiteName: "default-bot-\(tag)")!)
        settings.transport = .hermesServe
        return settings
    }

    private func conversation(_ settings: Settings) -> Conversation {
        let store = ConversationStore(directory: FileManager.default.temporaryDirectory.appending(path: "default-bot-\(UUID().uuidString)"))
        return Conversation(settings: settings, store: store, transportOverride: BotsTests.RecordingTransport())
    }

    private func open(_ bot: BotRef, in conversation: Conversation) {
        conversation.load(ConversationRecord(id: UUID(), title: bot.name, createdAt: .now, updatedAt: .now, transport: .hermesServe,
                                             serverSessionID: "s-\(bot.profile)", messages: [], name: bot.name, bot: bot))
    }

    @Test func keptPerServerAndOnThisDevice() {
        let tag = UUID().uuidString
        let settings = settings(tag)
        #expect(settings.defaultBotHere == nil, "none at first: the main agent, as before")
        settings.defaultBotHere = "home"
        #expect(settings.defaultBots == [settings.activeServerID.uuidString: "home"])
        settings.defaultBots["another-server"] = "coder"
        #expect(settings.defaultBotHere == "home", "each server keeps its own")
        #expect(self.settings(tag).defaultBots[settings.activeServerID.uuidString] == "home", "kept when Redde starts again")
        settings.defaultBotHere = ""
        #expect(settings.defaultBotHere == nil, "None clears it")
        #expect(!Settings.syncedKeys.contains(Settings.Keys.defaultBots), "where Redde opens is each device's own")
        settings.defaultBotHere = "home"
        settings.reset()
        #expect(settings.defaultBots.isEmpty, "Erase Everything takes it")
    }

    @Test func onlyWhereBotsCanBeHad() {
        let settings = settings()
        #expect(DefaultBot.profile(settings) == nil)
        settings.defaultBotHere = "home"
        #expect(DefaultBot.profile(settings) == "home")
        settings.showBots = false
        #expect(DefaultBot.profile(settings) == nil, "Bots turned off in the chat list")
        settings.showBots = true
        settings.transport = .chatCompletions
        #expect(DefaultBot.profile(settings) == nil, "an OpenAI-compatible connection has no bots")
        #expect(!SettingsRow.defaultBot.isOffered(settings), "nor the row in Settings")
        settings.transport = .hermesServe
        #expect(SettingsRow.defaultBot.isOffered(settings))
    }

    @Test func itsChatOpenAlreadyIsKept() async {
        let settings = settings()
        settings.defaultBotHere = "home"
        let conversation = conversation(settings)
        open(BotRef(profile: "home", name: "Home"), in: conversation)
        let identity = conversation.identity
        #expect(await DefaultBot.shared.openForVoice(in: conversation, settings: settings))
        #expect(conversation.identity == identity, "carried on, not opened again")
    }

    @Test func aRenamedProfileStillCounts() async {
        let settings = settings()
        settings.defaultBotHere = "home"
        BotDirectory.shared.set(BotRoster(bots: [HermesBot(name: "default", isDefault: true),
                                                 HermesBot(name: "house", title: "Home", previousNames: ["home"])]), key: settings.connectionKey)
        defer { BotDirectory.shared.set(nil, key: "") }
        let conversation = conversation(settings)
        open(BotRef(profile: "house", name: "Home"), in: conversation)
        #expect(DefaultBot.isOpen("home", in: conversation))
        #expect(await DefaultBot.shared.openForVoice(in: conversation, settings: settings))
    }

    /// He looked for Sol in the list (12-07): the main agent's own Bot Chat is a choice, first.
    @Test func theMainAgentIsAChoiceFirst() async {
        let bots = [HermesBot(name: "home", title: "Home"), HermesBot(name: "default", isDefault: true), HermesBot(name: "coder")]
        #expect(DefaultBot.choices(bots).map(\.name) == ["default", "home", "coder"])
        let settings = settings()
        settings.defaultBotHere = "default"
        let conversation = conversation(settings)
        open(BotRef(profile: "default", name: "Sol"), in: conversation)
        #expect(DefaultBot.isOpen("default", in: conversation))
        #expect(await DefaultBot.shared.openForVoice(in: conversation, settings: settings), "its Bot Chat open already: carried on")
    }

    @Test func nothingSetOpensNothing() async {
        let settings = settings()
        let conversation = conversation(settings)
        let identity = conversation.identity
        #expect(await DefaultBot.shared.openForVoice(in: conversation, settings: settings) == false)
        #expect(await DefaultBot.shared.openAtStart(in: conversation, settings: settings) { false } == false)
        #expect(conversation.identity == identity && conversation.bot == nil)
    }

    /// Redde opening while something else was asked for (a notification's chat, Siri, a press in
    /// the car): the default bot's chat isn't opened over it.
    @Test func whatElseWasAskedForWins() async {
        let settings = settings()
        settings.defaultBotHere = "home"
        let conversation = conversation(settings)
        let identity = conversation.identity
        #expect(await DefaultBot.shared.openAtStart(in: conversation, settings: settings, waits: [0, 0.05]) { true } == false)
        #expect(conversation.identity == identity && conversation.bot == nil)
    }

    @Test func aRequestFromOutsideIsNoted() {
        let router = LaunchRouter()
        #expect(!router.askedSinceLaunch)
        router.requestServer(nil)
        #expect(!router.askedSinceLaunch, "naming a server opens nothing by itself")
        router.requestSession("s-1")
        #expect(router.askedSinceLaunch)
        _ = router.consumeSession()
        #expect(router.askedSinceLaunch, "kept once the request is taken")
        for ask in [{ (r: LaunchRouter) in r.requestVoice(handsFree: false) }, { $0.requestBot("home") }, { $0.requestRoom("r") },
                    { $0.requestWake(profile: nil, asking: nil) }, { $0.requestCapture() }, { $0.requestCallScreen() },
                    { $0.requestDraft(text: "", attachments: []) }, { $0.requestSideChat(quote: "q", speaker: nil) },
                    { $0.requestGoalChat(profile: "home", message: "m") }] {
            let fresh = LaunchRouter()
            ask(fresh)
            #expect(fresh.askedSinceLaunch)
        }
    }
}
