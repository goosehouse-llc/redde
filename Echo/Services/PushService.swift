import CryptoKit
import Foundation
import Observation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import os

/// A pairing link, as `hermes redde-push pair` shows it (and draws it as a QR code):
///
///     https://redde.goosehouse.org/connect#push=<the plugin's public key>
///     redde://connect?push=<the plugin's public key>
///
/// It rides on the setup link's address so the Camera opens it in the app; the key comes after
/// the "#", which a browser never sends. Nothing in it is secret: it is one half of a key
/// agreement, and what makes it trustworthy is where it was read, the person's own terminal.
nonisolated struct PushOffer: Identifiable, Equatable, Sendable {
    let id = UUID()
    /// The plugin's X25519 public key for this pairing.
    var publicKey: Data
    /// The relay the plugin was told to use, when it isn't the usual one.
    var relay: String?

    static let parameter = "push"

    init?(url: URL) {
        guard let parameters = SetupCode.parameters(of: url), url.absoluteString.utf8.count <= 600 else { return nil }
        var fields: [String: String] = [:]
        for pair in parameters.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let value = String(parts[1]).removingPercentEncoding else { continue }
            if fields[String(parts[0]).lowercased()] == nil { fields[String(parts[0]).lowercased()] = value }
        }
        guard let code = fields[Self.parameter], let key = PushSeal.data(base64URL: code), key.count == 32 else { return nil }
        publicKey = key
        relay = fields["relay"].flatMap { Settings.normalizedBase($0)?.absoluteString }
    }

    /// Nil when there is no pairing link in `text`.
    init?(text: String) {
        guard let url = SetupCode.link(in: text) else { return nil }
        self.init(url: url)
    }

    static func == (a: PushOffer, b: PushOffer) -> Bool { a.publicKey == b.publicKey && a.relay == b.relay }
}

/// Why a pairing or a removal didn't go through, in words for the person.
nonisolated enum PushError: LocalizedError, Equatable {
    case notAllowed
    case noToken(String)
    case otherRelay(String)
    case relay(String)
    case unreachable
    /// Pairing over the Dashboard: the plugin isn't on that Hermes, is an older one that pairs
    /// only by code, couldn't be asked, or turned the answer down.
    case noPlugin
    case oldPlugin
    case oldBridge
    case noBridge(String)
    case noDashboard(String)
    case refused(String)

    var errorDescription: String? {
        switch self {
        case .noPlugin: String(localized: "This Hermes hasn't loaded the Redde plugin. Install it from the screen behind this one; if it was only just installed, restart Hermes there (the gateway and the Dashboard), then pair again.")
        case .oldPlugin: String(localized: "The Redde plugin on this Hermes is an older one that pairs only by code. Update it there by running the install command again with --force, restart Hermes, then pair again.")
        case .oldBridge: String(localized: "The Redde bridge on that computer is an older one that doesn't send notifications. Update it from Redde's repository and restart it, then pair again.", comment: "Pairing for notifications over an ACP connection, with a bridge from before notifications")
        case .noBridge(let reason): String(localized: "Couldn't ask the Redde bridge: \(reason)", comment: "Pairing for notifications over an ACP connection; the reason follows")
        case .noDashboard(let reason): String(localized: "Couldn't ask your Hermes over the Dashboard: \(reason)")
        case .refused(let reason): String(localized: "Your Hermes didn't take the pairing: \(reason). Try again.")
        case .notAllowed:
            #if os(macOS)
            String(localized: "Notifications are off for Redde. Turn them on in System Settings › Notifications › Redde, then pair again.",
                   comment: "Pairing on the Mac, with Redde's notifications turned off")
            #else
            String(localized: "Notifications are off for Redde. Turn them on in Settings › Notifications › Redde, then pair again.",
                   comment: "Pairing on an iPhone or an iPad, with Redde's notifications turned off")
            #endif
        case .noToken(let reason): String(localized: "This device couldn't register for notifications: \(reason)",
                                          comment: "Pairing: the system gave no push address; the placeholder is why")
        case .otherRelay(let host): String(localized: "That Hermes is set to send through another relay (\(host)), which this copy of Redde doesn't use.")
        case .relay(let reason): String(localized: "The notification relay refused: \(reason)")
        case .unreachable: String(localized: "Couldn't reach the notification relay. Check the connection and try again.")
        }
    }
}

/// The app's side of the push relay (`companion/push-relay`, the /v1 routes): registers this
/// device's push address under a secret, and leaves the answer to a pairing offer.
nonisolated struct PushRelay: Sendable {
    var base: URL
    var session: URLSession = .shared

    /// Registers `token`; the relay keeps the hash of `sendKey`, never the key. Returns its id.
    /// `voip`: the address for an agent's calls (`AgentCalls`), when calls are on. `topic`: the
    /// app the token is for, when it isn't the shipped one (`PushService.topic`).
    func register(token: String, environment: String, sendKey: String, voip: String? = nil,
                  topic: String? = PushService.topic) async throws -> String {
        let auth = PushSeal.hex(SHA256.hash(data: Data(sendKey.utf8)))
        var body: [String: Any] = ["token": token, "env": environment, "auth": auth]
        if let voip { body["voip"] = voip }
        if let topic { body["topic"] = topic }
        let reply = try await send("POST", "v1/devices", body: body)
        guard let id = reply["id"] as? String, !id.isEmpty else { throw PushError.relay("no id") }
        return id
    }

    /// A new push address for a registration, or just a sign of life: one unused for four months
    /// is forgotten. `voip`: the address for an agent's calls, or nil to have the relay forget it
    /// (calls off); a relay from before calls takes no notice.
    func update(id: String, sendKey: String, token: String, environment: String, voip: String? = nil,
                topic: String? = PushService.topic) async throws {
        var body: [String: Any] = ["token": token, "env": environment, "voip": voip ?? NSNull()]
        if let topic { body["topic"] = topic }
        _ = try await send("PUT", "v1/devices/\(id)", body: body, bearer: sendKey)
    }

    func remove(id: String, sendKey: String) async throws {
        _ = try await send("DELETE", "v1/devices/\(id)", bearer: sendKey)
    }

    func leave(answer: (pub: String, box: String), at rendezvous: String, id: String, sendKey: String) async throws {
        _ = try await send("PUT", "v1/pairings/\(rendezvous)", body: ["pub": answer.pub, "box": answer.box],
                           bearer: sendKey, headers: ["X-Redde-Device": id])
    }

    private func send(_ method: String, _ path: String, body: [String: Any]? = nil, bearer: String? = nil,
                      headers: [String: String] = [:]) async throws -> [String: Any] {
        var request = URLRequest(url: base.appending(path: path))
        request.httpMethod = method
        request.timeoutInterval = 20
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw PushError.unreachable
        }
        let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200 ..< 300).contains(status) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw PushError.relay(reply["error"] as? String ?? "HTTP \(status)")
        }
        return reply
    }
}

/// Notifications from the person's own Hermes when Redde isn't running: pairing with the plugin
/// there, keeping this device's registration at the relay current, and telling the plugin which
/// conversations this device has taken part in. `Shared/PushSeal.swift` has the design; the
/// notification itself is opened by the `EchoPush` extension (`EchoPushMac` on the Mac), not here.
/// An iPhone, an iPad and a Mac each pair on their own, and each hears everything the plugin
/// sends (asked 2026-10-30, "pair the mac and ipad for push"); only calls are an iPhone's and an
/// iPad's (`AgentCalls`).
@MainActor
@Observable
final class PushService {
    static let shared = PushService()

    /// The relay everyone's copy of Redde uses, run by Goosehouse (`companion/push-relay`). It
    /// has to be this one: only it holds the key Apple accepts for this app's notifications.
    nonisolated static let defaultRelay = "https://redde-push.goosehouse.org"

    private(set) var pairings: [PushPairing]

    @ObservationIgnored private let log = Logger(subsystem: "com.goosehouse.echo", category: "notify")
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let vault: (load: () -> [PushPairing], save: ([PushPairing]) -> Bool)
    /// Asks the system for this device's push address; the answer comes back through `received(token:)`.
    @ObservationIgnored private let askForToken: () -> Void
    @ObservationIgnored private let allowed: () async -> Bool
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var tokenWaiters: [CheckedContinuation<String, Error>] = []
    @ObservationIgnored private let callsOn: () -> Bool
    /// Conversations already announced to the plugin since launch, and servers found to have no
    /// plugin (or none paired with this phone): neither is asked again until the next launch.
    @ObservationIgnored private var followed: Set<String> = []
    @ObservationIgnored private var deaf: Set<String> = []
    /// The group chats last said to be followed, per server (`followRooms`).
    @ObservationIgnored private var roomsSaid: [String: String] = [:]
    /// What was last said to be muted, per server (`sayMutes`).
    @ObservationIgnored private var mutesSaid: [String: String] = [:]

    private static let uploadedKey = "push.uploaded"
    private static let voipKey = "push.voip"
    private static let relayKey = "push.relay"

    init(defaults: UserDefaults = .standard, session: URLSession = .shared,
         vault: (load: () -> [PushPairing], save: ([PushPairing]) -> Bool) = ({ PushVault.load() }, { PushVault.save($0) }),
         askForToken: @escaping () -> Void = { AppState.registerForRemoteNotifications() },
         allowed: @escaping () async -> Bool = { await Notifier.shared.requestAuthorization() },
         callsOn: @escaping () -> Bool = { Settings.shared.agentCalls }) {
        self.defaults = defaults
        self.callsOn = callsOn
        self.session = session
        self.vault = vault
        self.askForToken = askForToken
        self.allowed = allowed
        pairings = vault.load()
    }

    /// The relay this copy uses: the usual one, unless a developer's build points elsewhere
    /// (`defaults write … push.relay`, or `-push.relay <url>` at launch).
    var relayURL: String {
        defaults.string(forKey: Self.relayKey).flatMap { Settings.normalizedBase($0)?.absoluteString } ?? Self.defaultRelay
    }

    /// Sandbox or production, as Apple will route this build's notifications. A build installed
    /// from Xcode carries a provisioning profile that says; one from the App Store has none. A
    /// Mac app says it itself, in the entitlement it was signed with (Xcode's development, the
    /// App Store's production).
    nonisolated static let environment: String = {
        #if targetEnvironment(simulator)
        return "dev"
        #elseif os(macOS)
        return MacEntitlements.value("com.apple.developer.aps-environment") as? String == "development" ? "dev" : "prod"
        #else
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let profile = try? String(contentsOf: url, encoding: .isoLatin1),
              let key = profile.range(of: "<key>aps-environment</key>") else { return "prod" }
        return profile[key.upperBound...].prefix(60).contains("development") ? "dev" : "prod"
        #endif
    }()

    /// The app Apple's notifications for this build are addressed to, for the relay, when it isn't
    /// the one the relay knows: the shipped iPhone, iPad and Mac apps are all com.goosehouse.echo;
    /// the Mac's Debug build is com.goosehouse.echo.mac (`project.yml`).
    nonisolated static let topic: String? = {
        guard let id = Bundle.main.bundleIdentifier, id != "com.goosehouse.echo", id.hasPrefix("com.goosehouse.echo") else { return nil }
        return id
    }()

    /// What this device is, for the plugin (`core.KINDS` there): which it lists, and whether it may
    /// be rung (never a Mac, the iPad app on one included).
    static var kind: String {
        #if os(macOS)
        "mac"
        #else
        if ProcessInfo.processInfo.isiOSAppOnMac { return "mac" }
        return UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }

    /// The pairings as the Keychain has them now: the notification extension marks one
    /// confirmed, and names its machine, when the first note from it opens.
    func reload() {
        let stored = vault.load()
        if stored != pairings { pairings = stored }
    }

    // MARK: - This device's push address

    /// From the app delegate, whenever the system hands over (or renews) the address.
    func received(token data: Data) {
        let hex = PushSeal.hex(data)
        token = hex
        for waiter in tokenWaiters { waiter.resume(returning: hex) }
        tokenWaiters = []
        Task { await refreshRegistrations(token: hex) }
    }

    /// This phone's address for an agent's calls (PushKit's), as `AgentCalls` last had it. Kept, so
    /// that a launch where APNs answers before PushKit doesn't tell the relay there is none.
    private var voipToken: String? { defaults.string(forKey: Self.voipKey) }

    /// The address for calls, from `AgentCalls` (nil: PushKit took it back): the relay told.
    func voipChanged(_ voip: String?) {
        guard voip != voipToken else { return }
        defaults.set(voip, forKey: Self.voipKey)
        callsChanged()
    }

    /// Calls turned on or off: the relay told, once the push address is known.
    func callsChanged() {
        if let token { Task { await refreshRegistrations(token: token) } } else if !pairings.isEmpty { askForToken() }
    }

    /// What the relay is to hold for calls: the address while they are on, else none. A Mac takes
    /// no calls (whatever Sync with iCloud brought over of the setting).
    var voipForRelay: String? {
        #if os(macOS)
        nil
        #else
        callsOn() ? voipToken : nil
        #endif
    }

    func failedToRegister(_ error: PushError) {
        for waiter in tokenWaiters { waiter.resume(throwing: error) }
        tokenWaiters = []
    }

    private func currentToken() async throws -> String {
        if let token { return token }
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self else { return }
            self.failedToRegister(.noToken(String(localized: "Apple's push service didn't answer. Check the connection and try again.",
                                                            comment: "Completes \"This device couldn't register for notifications: …\"")))
        }
        defer { timeout.cancel() }
        return try await withCheckedThrowingContinuation { waiter in
            tokenWaiters.append(waiter)
            askForToken()
        }
    }

    /// At launch: a device that is paired asks for its address again, which the system answers
    /// through `received(token:)`. One that isn't never registers for remote notifications at all.
    func refreshAtLaunch() {
        guard !pairings.isEmpty else { return }
        askForToken()
    }

    /// Tells the relay where this phone is now. Only when the address changed, or once a week as
    /// the sign of life that keeps the registration.
    private func refreshRegistrations(token: String) async {
        guard !pairings.isEmpty else { return }
        let voip = voipForRelay
        let stamp = "\(token)|\(Self.environment)|\(pairings.map(\.id).sorted().joined(separator: ","))|voip=\(voip ?? "")"
        let last = defaults.string(forKey: Self.uploadedKey).map { $0.split(separator: "@", maxSplits: 1).map(String.init) }
        if let last, last.count == 2, last[1] == stamp, let at = Double(last[0]), Date.now.timeIntervalSince1970 - at < 7 * 86_400 { return }
        var allSent = true
        for pairing in pairings {
            guard let base = URL(string: pairing.relay) else { continue }
            do {
                try await PushRelay(base: base, session: session).update(id: pairing.id, sendKey: pairing.sendKey, token: token,
                                                                        environment: Self.environment, voip: voip)
            } catch PushError.relay(let reason) where reason == "no such device" {
                // The relay forgot it (unused for months, or that Hermes's notes bounced at Apple).
                log.notice("a pairing is gone from the relay; removed here")
                forget(pairing)
            } catch {
                allSent = false
            }
        }
        if allSent { defaults.set("\(Date.now.timeIntervalSince1970)@\(stamp)", forKey: Self.uploadedKey) }
    }

    // MARK: - Pairing

    /// Answers a pairing offer read off a code: registers this phone at the relay under a fresh
    /// secret, and leaves there, for the plugin, this phone's public key and the registration
    /// sealed to the key the two now share. The pairing is kept at once and counts as confirmed
    /// when the plugin's first note opens (`waitUntilConfirmed`).
    @discardableResult
    func pair(_ offer: PushOffer) async throws -> PushPairing {
        guard await allowed() else { throw PushError.notAllowed }
        return try await pair(offered: offer.publicKey, relayAsked: offer.relay) { answer, relay, id, sendKey in
            try await relay.leave(answer: answer, at: PushSeal.rendezvous(offered: offer.publicKey), id: id, sendKey: sendKey)
            return nil
        }
    }

    /// Runs `/redde-push <arguments>` on a Hermes and returns what the plugin says.
    typealias PluginCommand = (String) async throws -> String

    /// The plugin's commands as a method on the Dashboard's socket (plugin 1.63.0, `register_rpc`).
    static let socketMethod = "plugin.redde-push.command"

    /// The plugin's command over a Dashboard connection. It needs no session of its own.
    ///
    /// Hermes's canonical session owner (the Dashboard's by default from 1.0) runs a plugin's
    /// command only in a session, and refuses one with none "not_found". Plugin 1.63.0 answers
    /// the same commands as a method of its own there (`plugin.redde-push.command`); an older
    /// plugin has none (-32601), and gets `command.dispatch` as before.
    static func command(over client: HermesServeClient) -> PluginCommand {
        { arguments in
            do {
                try await client.ensureConnected()
                if client.sessionAuthority {
                    do {
                        let reply = try await client.call(socketMethod, params: .object(["command": .string(arguments)]), timeout: 30)
                        return reply["output"]?.string ?? ""
                    } catch let error as HermesServeClient.RPCError where error.code == -32601 {
                        // A plugin before 1.63.0: the command, which a Hermes before 1.0 may still run.
                    }
                }
                let reply = try await client.call("command.dispatch", params: .object(["name": .string("redde-push"), "arg": .string(arguments)]), timeout: 30)
                return reply["output"]?.string ?? ""
            } catch let error as HermesServeClient.RPCError where error.code == 4018 {
                throw PushError.noPlugin   // "not a plugin command": nothing by that name on this Hermes
            } catch {
                throw PushError.noDashboard(error.localizedDescription)
            }
        }
    }

    /// The plugin's command over the Hermes API alone (Redde's plugin 1.23: its route on the
    /// API server, `/v1/redde/command`), with the main profile's key: the plugin's commands name
    /// the profile they are about. An older plugin has no such route: `noPlugin`.
    static func command(overAPI settings: Settings) -> PluginCommand {
        command(api: { settings.gatewayEndpoint(profile: "default").map { ($0.url, $0.key, settings.apiHeaders) } })
    }

    /// The same, on another saved server's Hermes API: its address, main key and headers.
    static func command(overAPI server: HermesServer) -> PluginCommand {
        command(api: { apiEndpoint(of: server) })
    }

    /// A saved server's Hermes API for the plugin's route: the main profile's key, the server's headers.
    static func apiEndpoint(of server: HermesServer) -> (url: URL, key: String, headers: [String: String])? {
        guard let base = Settings.normalizedBase(server.gatewayURL),
              let key = Keychain.read(account: Keychain.account(.gatewayAPIKey, server: server.id.uuidString))?.nilIfEmpty else { return nil }
        return (base, key, RemoteServer.apiHeaders(of: server))
    }

    private static func command(api endpoint: @escaping @MainActor () -> (url: URL, key: String, headers: [String: String])?) -> PluginCommand {
        { arguments in
            guard let endpoint = await MainActor.run(body: endpoint) else {
                throw PushError.noDashboard(SessionBackend.notConfiguredMessage)
            }
            let headers = endpoint.headers
            var request = URLRequest(url: endpoint.url.appending(path: "v1/redde/command"))
            request.httpMethod = "POST"
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            request.setValue("Bearer \(endpoint.key)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 30
            request.httpBody = try JSONSerialization.data(withJSONObject: ["command": arguments])
            let (data, response) = try await StreamingHTTP.session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 { throw PushError.noPlugin }
            guard (200 ..< 300).contains(status) else {
                throw PushError.noDashboard(String(localized: "The server answered \(status)."))
            }
            return (try? JSONDecoder().decode(JSONValue.self, from: data))?["output"]?.string ?? ""
        }
    }

    /// The Redde bridge's command, for an ACP connection: the bridge pairs and sends notifications
    /// itself, in the plugin's words. A bridge from before answers "method not found".
    static func command(overACP client: AcpClient) -> PluginCommand {
        { arguments in
            do {
                return try await client.pushCommand(arguments)
            } catch let error as AcpError where error.code == -32601 {
                throw PushError.oldBridge
            } catch {
                throw PushError.noBridge(error.localizedDescription)
            }
        }
    }

    /// The plugin's command over the app's connection: the Dashboard's, else the Hermes API's. On
    /// a server that isn't a Hermes (Claude Code and the other ACP agents, a model straight), on
    /// the Hermes saved beside it (`pluginHermes`): the Inbox, lists and goals are that Hermes's
    /// plugin's, whichever agent the chat is with.
    static func command(over settings: Settings, dashboard: HermesServeClient = .shared) -> PluginCommand {
        let viaDashboard = command(over: dashboard), viaAPI = command(overAPI: settings)
        return { arguments in
            let (transport, saved) = await MainActor.run { (settings.transport, pluginHermes(settings)) }
            if let saved { return try await ask(saved, arguments) }
            return try await (transport == .hermesServe ? viaDashboard : viaAPI)(arguments)
        }
    }

    /// The plugin's command on another saved Hermes, by the connection it's saved with.
    private static func ask(_ server: HermesServer, _ arguments: String) async throws -> String {
        let run = server.transport == .hermesServe ? command(over: AllServers.client(for: server)) : command(overAPI: server)
        return try await run(arguments)
    }

    /// Where the plugin is asked when the server the app is on isn't a Hermes: the first Hermes
    /// saved on this device. Nil on a Hermes (it's asked there), or with no Hermes saved.
    /// (12-11: with Claude Code the iPad's server, the Inbox said it needed a Dashboard login, for
    /// good, over mail it had shown an hour before.)
    static func pluginHermes(_ settings: Settings) -> HermesServer? {
        pluginHermes(on: settings.transport, among: settings.servers)
    }

    nonisolated static func pluginHermes(on transport: Transport, among servers: [HermesServer]) -> HermesServer? {
        let hermes = Transport.Kind.hermes.transports
        guard !hermes.contains(transport) else { return nil }
        return servers.first { hermes.contains($0.transport) }
    }

    /// Whether the plugin can be asked now, where `command(over: Settings)` asks it: a Dashboard
    /// that lets this device in, or a Hermes API with its key.
    static func canAskPlugin(_ settings: Settings = .shared) async -> Bool {
        if let saved = pluginHermes(settings) {
            return saved.transport == .hermesServe ? await AllServers.client(for: saved).canUse() : apiEndpoint(of: saved) != nil
        }
        switch settings.transport {
        case .hermesServe: return await HermesServeClient.shared.canUse()
        case .hermesSessions: return settings.gatewayEndpoint(profile: "default") != nil
        case .acp, .chatCompletions: return false
        }
    }

    /// Pairs with the Hermes the app is signed in to, with no code to scan: the plugin's offer
    /// is asked for over the Dashboard connection and this phone's answer handed back the same
    /// way. The key agreement is the one the code carries; here the connection that already
    /// carries every conversation carries its two halves, and the relay sees neither.
    ///
    /// The plugin opens the answer before it says "paired", so it has the key by then: the
    /// pairing counts at once (`accepted`). Whether its notes reach this phone is still worth
    /// seeing (`waitUntilConfirmed`).
    @discardableResult
    func pairDirectly(through plugin: PluginCommand = PushService.command(over: .shared),
                      server: String? = Settings.shared.activeServerID.uuidString) async throws -> PushPairing {
        guard await allowed() else { throw PushError.notAllowed }
        let words = try await plugin("offer").split(separator: " ").map(String.init)
        guard words.count == 4, words[0] == "redde-push", words[1] == "offer",
              let offered = PushSeal.data(base64URL: words[2]), offered.count == 32 else { throw PushError.oldPlugin }
        return try await pair(offered: offered, relayAsked: Settings.normalizedBase(words[3])?.absoluteString ?? words[3], server: server) { answer, _, _, _ in
            let reply = try await plugin("accept \(words[2]) \(answer.pub) \(answer.box)")
            guard reply.hasPrefix("redde-push paired") else {
                throw PushError.refused(reply.hasPrefix("redde-push refused: ") ? String(reply.dropFirst("redde-push refused: ".count)) : String(localized: "an unexpected reply", comment: "Completes \"Your Hermes didn't take the pairing: …\""))
            }
            return String(reply.dropFirst("redde-push paired".count)).trimmingCharacters(in: .whitespaces)
        }
    }

    /// What both ways of pairing share: this phone registers at the relay under a fresh secret
    /// and makes its answer; `deliver` gets the answer to the plugin, and returns the machine's
    /// name when the plugin has confirmed in so many words.
    private func pair(offered: Data, relayAsked: String?, server: String? = nil,
                      deliver: (_ answer: (pub: String, box: String), _ relay: PushRelay, _ id: String, _ sendKey: String) async throws -> String?) async throws -> PushPairing {
        if let relayAsked, relayAsked != relayURL {
            throw PushError.otherRelay(URL(string: relayAsked)?.host() ?? relayAsked)
        }
        guard let base = URL(string: relayURL) else { throw PushError.unreachable }
        let token = try await currentToken()
        let relay = PushRelay(base: base, session: session)
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw PushError.relay("no randomness") }
        let sendKey = PushSeal.base64URL(Data(bytes))
        let id = try await relay.register(token: token, environment: Self.environment, sendKey: sendKey, voip: voipForRelay)
        var pairing: PushPairing
        do {
            let answer = try PushSeal.answer(to: offered, deviceID: id, sendKey: sendKey, name: AppState.deviceName, kind: Self.kind)
            let host = try await deliver((answer.pub, answer.box), relay, id, sendKey)
            pairing = PushPairing(id: id, sendKey: sendKey, key: answer.noteKey, relay: relayURL)
            pairing.server = server
            if let host {
                pairing.host = host
                pairing.accepted = true
            }
        } catch {
            try? await relay.remove(id: id, sendKey: sendKey)   // nothing was paired: leave nothing behind
            throw (error as? PushError) ?? PushError.relay(String(localized: "that isn't a pairing code Redde can use", comment: "Completes \"The notification relay refused: …\""))
        }
        // Pairing again with the same Hermes makes a new registration; a leftover from an
        // attempt that never finished goes, and so does the pairing it replaces.
        let replaced = Self.replaced(by: pairing, in: pairings)
        let stale = pairings.filter { !$0.isPaired } + replaced
        guard vault.save(pairings.filter { $0.isPaired && !replaced.contains($0) } + [pairing]) else {
            try? await relay.remove(id: id, sendKey: sendKey)
            throw PushError.relay(String(localized: "the pairing couldn't be saved on this device", comment: "Completes \"The notification relay refused: …\""))
        }
        reload()
        for old in stale { try? await PushRelay(base: URL(string: old.relay) ?? base, session: session).remove(id: old.id, sendKey: old.sendKey) }
        return pairing
    }

    /// The pairings a new one replaces: those made over the same server, and one from before
    /// servers were noted that names the same machine. 2026-11-04: an iPhone paired with the same
    /// Hermes on Oct 7 and Nov 2 got every note twice. The plugin forgets an old one when the
    /// relay turns its next note away. A pairing from a code says no server and replaces nothing.
    nonisolated static func replaced(by new: PushPairing, in kept: [PushPairing]) -> [PushPairing] {
        guard new.isPaired, let server = new.server else { return [] }
        return kept.filter { old in
            old.id != new.id && old.isPaired && old.relay == new.relay
                && (old.server == server || (old.server == nil && !old.host.isEmpty && old.host == new.host))
        }
    }

    /// Waits for the plugin's first note to arrive and open, which the notification extension
    /// records. False when it hasn't after `seconds`: the code was stale, or its command had ended.
    func waitUntilConfirmed(_ pairing: PushPairing, seconds: Double = 40) async -> Bool {
        let deadline = Date.now.addingTimeInterval(seconds)
        while Date.now < deadline, !Task.isCancelled {
            reload()
            if pairings.first(where: { $0.id == pairing.id })?.confirmed == true { return true }
            try? await Task.sleep(for: .milliseconds(700))
        }
        return false
    }

    /// Forgets a pairing here and at the relay. The plugin finds out with its next note, which
    /// the relay turns away, and forgets the phone too.
    func unpair(_ pairing: PushPairing) async {
        forget(pairing)
        guard let base = URL(string: pairing.relay) else { return }
        try? await PushRelay(base: base, session: session).remove(id: pairing.id, sendKey: pairing.sendKey)
    }

    private func forget(_ pairing: PushPairing) {
        _ = vault.save(vault.load().filter { $0.id != pairing.id })
        reload()
        followed = []
    }

    // MARK: - Which conversations notify

    /// The plugin command that has this phone follow a conversation, or nil when there is nothing
    /// to say: no pairing the plugin has, said already, or a server known not to listen.
    func followCommand(stored session: String, server: String) -> String? {
        let ids = pairings.filter(\.isPaired).map(\.id)
        guard !ids.isEmpty, !session.isEmpty, !deaf.contains(server), followed.insert("\(server)|\(session)").inserted else { return nil }
        return "watch \(session) \(ids.joined(separator: ","))"
    }

    /// The plugin command that has this phone follow these group chats on a server, and no
    /// others, or nil when there is nothing to say: no pairing the plugin has, the same said
    /// already since launch, or a server known not to listen.
    func followRoomsCommand(_ rooms: [String], server: String) -> String? {
        let ids = pairings.filter(\.isPaired).map(\.id)
        guard !ids.isEmpty, !deaf.contains(server) else { return nil }
        let command = "rooms \(ids.joined(separator: ",")) \(rooms.sorted().joined(separator: ","))".trimmingCharacters(in: .whitespaces)
        guard roomsSaid[server] != command else { return nil }
        roomsSaid[server] = command
        return command
    }

    /// The group chats this phone lists on a Hermes (`GroupDirectory`): the plugin reads them and
    /// notifies of a bot's message in one, or a bot waiting on the person there (`rooms.py`).
    /// Said over the Dashboard each launch, and whenever the list changes.
    func followRooms(_ rooms: [String], client: HermesServeClient, server: String) {
        guard let command = followRoomsCommand(rooms, server: server) else { return }
        Task { [weak self] in
            do {
                // An older plugin answers with its usage line: it reads no group chats, and
                // Settings › Voice › Notify when Redde is closed offers to bring it up to date.
                _ = try await Self.command(over: client)(command)
            } catch PushError.noPlugin {
                self?.deaf.insert(server)
            } catch {
                self?.roomsSaid[server] = nil   // couldn't be said: say it next time
            }
        }
    }

    /// The plugin command that says what this phone has muted on a server (`Mutes`), all of it,
    /// each key until when in seconds since 1970 (0: until turned back on), or nil when there is
    /// nothing new to say.
    func muteCommand(_ keys: [String: Date], server: String) -> String? {
        let ids = pairings.filter(\.isPaired).map(\.id)
        guard !ids.isEmpty, !deaf.contains(server) else { return nil }
        let listed = keys.sorted { $0.key < $1.key }.map { key, until in
            "\(key)=\(until == .distantFuture ? 0 : Int(until.timeIntervalSince1970))"
        }
        let command = "mutes \(ids.joined(separator: ",")) \(listed.joined(separator: ","))".trimmingCharacters(in: .whitespaces)
        guard mutesSaid[server] != command else { return nil }
        mutesSaid[server] = command
        return command
    }

    /// Tells the plugin what is muted, so it sends nothing for those: over the Dashboard, which
    /// a Hermes API connection without its login can't reach (there the phone quiets them).
    func sayMutes(_ keys: [String: Date], client: HermesServeClient, server: String, settings: Settings = .shared) {
        guard settings.serveBaseURL != nil, let command = muteCommand(keys, server: server) else { return }
        Task { [weak self] in
            do {
                _ = try await Self.command(over: client)(command)   // (an older plugin: the phone quiets them)
            } catch PushError.noPlugin {
                self?.deaf.insert(server)
            } catch {
                self?.mutesSaid[server] = nil
            }
        }
    }

    /// The plugin command that says this device is in use until `until` (`WhereYouAre`), or no
    /// longer (nil); nil when there is nothing to say it to.
    func hereCommand(until: Date?, server: String) -> String? {
        let ids = pairings.filter(\.isPaired).map(\.id)
        guard !ids.isEmpty, !deaf.contains(server) else { return nil }
        return "here \(ids.joined(separator: ",")) \(until.map { Int($0.timeIntervalSince1970) } ?? 0)"
    }

    /// Tells the plugin this device is in use, or no longer, over the Dashboard (a Hermes API
    /// connection without its login has no way to the plugin's commands). True once it was said.
    @discardableResult
    func sayHere(until: Date?, client: HermesServeClient = .shared, server: String, settings: Settings = .shared) async -> Bool {
        guard settings.serveBaseURL != nil, let command = hereCommand(until: until, server: server) else { return false }
        do {
            // An older plugin answers with its usage line: nothing is kept, and every device hears.
            return try await Self.command(over: client)(command).hasPrefix("redde-push here")
        } catch PushError.noPlugin {
            deaf.insert(server)
            return false
        } catch {
            return false
        }
    }

    /// A Dashboard turn is starting in `stored`: tell the plugin this phone takes part in that
    /// conversation, so what happens in it notifies it. Once per conversation per launch,
    /// off to the side of the turn. Over the Hermes API there is no such channel, and none is
    /// needed: the plugin notifies for every API turn.
    func follow(stored session: String, runtime: String, client: HermesServeClient, server: String) {
        guard let command = followCommand(stored: session, server: server) else { return }
        Task { [weak self] in
            do {
                let reply = try await client.call("command.dispatch", params: .object([
                    "session_id": .string(runtime), "name": .string("redde-push"), "arg": .string(command)]), timeout: 20)
                // "watching 0": the plugin is there but paired with another phone, or another Hermes's.
                if reply["output"]?.string?.contains("watching 0") == true { self?.deaf.insert(server) }
            } catch let error as HermesServeClient.RPCError where error.code == 4018 {
                self?.deaf.insert(server)   // no such command: the plugin isn't on this Hermes
            } catch {
                self?.followed.remove("\(server)|\(session)")   // the socket dropped: say it next turn
            }
        }
    }
}
