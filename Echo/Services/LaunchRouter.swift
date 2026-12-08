import Foundation
import Observation

/// Bridges App Intents (and later widgets/controls) to the UI. An intent can't touch views, so it
/// posts a request here and `ContentView` reacts.
@Observable
final class LaunchRouter {
    static let shared = LaunchRouter()

    struct VoiceRequest: Equatable {
        var handsFree: Bool
        /// The Hermes profile to be on first ("Ask Work in Redde"); nil for the one in use.
        var profile: String?
        var issuedAt: Date
    }

    /// Something asked for a chat or for voice mode since Redde started (Siri, a control, a widget,
    /// a notification, a wake phrase): Redde doesn't open in the default bot's chat over it
    /// (`DefaultBot.openAtLaunch`). Never cleared.
    @ObservationIgnored private(set) var askedSinceLaunch = false

    /// Set by an intent; consumed once by the UI.
    private(set) var pendingVoice: VoiceRequest?

    func requestVoice(handsFree: Bool, profile: String? = nil) {
        askedSinceLaunch = true
        pendingVoice = VoiceRequest(handsFree: handsFree, profile: profile, issuedAt: .now)
    }

    func consumeVoiceRequest() -> VoiceRequest? {
        defer { pendingVoice = nil }
        return pendingVoice
    }

    /// A wake phrase was heard (`WakeListener`): voice mode in that agent's chat.
    struct WakeRequest: Equatable {
        /// The bot's profile; nil for the main agent.
        var profile: String?
        /// What was said after the phrase, asked at once ("Hey Home, turn the lights off").
        var asking: String?
        var issuedAt: Date
    }

    private(set) var pendingWake: WakeRequest?

    func requestWake(profile: String?, asking: String?) {
        askedSinceLaunch = true
        pendingWake = WakeRequest(profile: profile, asking: asking, issuedAt: .now)
    }

    func consumeWake() -> WakeRequest? {
        defer { pendingWake = nil }
        return pendingWake
    }

    /// Quick capture asked for from a control: listen for a note. Set once, consumed once.
    private(set) var pendingCapture: Date?

    func requestCapture() {
        askedSinceLaunch = true
        pendingCapture = .now
    }

    func consumeCaptureRequest() -> Bool {
        defer { pendingCapture = nil }
        return pendingCapture != nil
    }

    /// Siri's "draft a message to Sol …": open with this in the composer, not sent. Also a quote
    /// from the transcript to ask about, which stays in its own conversation.
    struct DraftRequest: Equatable {
        var text: String
        var attachments: [Attachment]
        /// In a new conversation's composer, not the open one's (GitHub issue 21).
        var newConversation = false
        /// A selection to quote in the next message (`QuotedText`), above the field.
        var quote: String?
        var issuedAt: Date
    }

    private(set) var pendingDraft: DraftRequest?

    func requestDraft(text: String, attachments: [Attachment], newConversation: Bool = false, quote: String? = nil) {
        askedSinceLaunch = true
        pendingDraft = DraftRequest(text: text, attachments: attachments, newConversation: newConversation, quote: quote, issuedAt: .now)
    }

    func consumeDraftRequest() -> DraftRequest? {
        defer { pendingDraft = nil }
        return pendingDraft
    }

    /// A side chat about one message (`SideChats`): its words, as the new chat quotes them.
    struct SideChatRequest: Equatable {
        var quote: String
        var speaker: String?
        var issuedAt: Date
    }

    private(set) var pendingSideChat: SideChatRequest?

    func requestSideChat(quote: String, speaker: String?) {
        askedSinceLaunch = true
        pendingSideChat = SideChatRequest(quote: quote, speaker: speaker, issuedAt: .now)
    }

    func consumeSideChat() -> SideChatRequest? {
        defer { pendingSideChat = nil }
        return pendingSideChat
    }

    /// A setup link that was opened: shown for confirmation, never applied here.
    private(set) var pendingSetupCode: SetupCodeOffer?
    @ObservationIgnored private var lastSetupRequest: (result: Result<SetupCode, SetupCode.ParseError>, at: Date)?

    func requestSetup(_ offer: SetupCodeOffer) {
        // A universal link can be delivered twice, as a URL and as a web-browsing activity.
        if let last = lastSetupRequest, last.result == offer.result, Date.now.timeIntervalSince(last.at) < 2 { return }
        lastSetupRequest = (offer.result, .now)
        pendingSetupCode = offer
    }

    func consumeSetupCode() -> SetupCodeOffer? {
        defer { pendingSetupCode = nil }
        return pendingSetupCode
    }

    /// A pairing link for notifications that was opened (`PushOffer`): confirmed before anything
    /// is sent anywhere.
    private(set) var pendingPushOffer: PushOffer?
    @ObservationIgnored private var lastPushOffer: (offer: PushOffer, at: Date)?

    func requestPushPairing(_ offer: PushOffer) {
        // A universal link can be delivered twice, as a URL and as a web-browsing activity.
        if let last = lastPushOffer, last.offer == offer, Date.now.timeIntervalSince(last.at) < 2 { return }
        lastPushOffer = (offer, .now)
        pendingPushOffer = offer
    }

    func consumePushOffer() -> PushOffer? {
        defer { pendingPushOffer = nil }
        return pendingPushOffer
    }

    /// A notification from a paired Hermes was tapped: open the conversation with this Hermes
    /// session id.
    private(set) var pendingSession: String?
    /// The profile it is in, when not the main one (a bot's workstream), and what to call it.
    private(set) var pendingSessionProfile: String?
    private(set) var pendingSessionTitle: String?
    /// It is over the Hermes API (a workstream the gateway runs); nil, as the app's connection is.
    private(set) var pendingSessionViaAPI: Bool?

    func requestSession(_ id: String, profile: String? = nil, title: String? = nil, viaAPI: Bool? = nil) {
        askedSinceLaunch = true
        pendingSessionProfile = profile == "default" ? nil : profile
        pendingSessionTitle = title
        pendingSessionViaAPI = viaAPI
        pendingSession = id
    }

    /// The server a requested session is on, when the notification said (`PushNote.serverKey`).
    private(set) var pendingServer: String?

    func requestServer(_ id: String?) { pendingServer = id }

    func consumeServer() -> UUID? {
        defer { pendingServer = nil }
        return pendingServer.flatMap(UUID.init(uuidString:))
    }

    func consumeSession() -> String? {
        defer { pendingSession = nil }
        return pendingSession
    }

    func consumeSessionPlace() -> (profile: String?, title: String?, viaAPI: Bool?) {
        defer { pendingSessionProfile = nil; pendingSessionTitle = nil; pendingSessionViaAPI = nil }
        return (pendingSessionProfile, pendingSessionTitle, pendingSessionViaAPI)
    }

    /// An agent's call was answered (`AgentCalls`): voice mode is already in its chat, and the
    /// voice screen comes up over it once Redde is in front (and unlocked).
    private(set) var pendingCallScreen = false

    func requestCallScreen() {
        askedSinceLaunch = true
        pendingCallScreen = true
    }

    func consumeCallScreen() -> Bool {
        defer { pendingCallScreen = false }
        return pendingCallScreen
    }

    /// A bot's schedule's notification was tapped: open that bot's chat.
    private(set) var pendingBot: String?

    func requestBot(_ profile: String) {
        askedSinceLaunch = true
        pendingBot = profile
    }

    func consumeBot() -> String? {
        defer { pendingBot = nil }
        return pendingBot
    }

    /// A goal to set up (`NewGoalSheet`): its agent's chat, with the ask sent.
    private(set) var pendingGoalChat: GoalChatRequest?

    func requestGoalChat(profile: String, message: String) {
        askedSinceLaunch = true
        pendingGoalChat = GoalChatRequest(profile: profile, message: message, issuedAt: .now)
    }

    func consumeGoalChat() -> GoalChatRequest? {
        defer { pendingGoalChat = nil }
        return pendingGoalChat
    }

    /// A group chat's notification was tapped: open that room.
    private(set) var pendingRoom: String?

    func requestRoom(_ id: String) {
        askedSinceLaunch = true
        pendingRoom = id
    }

    func consumeRoom() -> String? {
        defer { pendingRoom = nil }
        return pendingRoom
    }
}
