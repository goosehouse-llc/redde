import CryptoKit
import Foundation
import Security
import UserNotifications

/// Notifications when Redde isn't running come from the person's own Hermes: a plugin there
/// (`companion/hermes-plugin/redde-push`) writes a short note when a reply finishes, when the
/// agent waits on a person (an approval, a question, a password, a secret) or when a turn fails,
/// seals it with a key only it and this device hold, and hands it to a relay that passes it to
/// Apple unread. The notification extension (`EchoPush` on the iPhone and the iPad, `EchoPushMac`
/// on the Mac) opens it here.
///
/// The key comes from pairing. `hermes redde-push pair` shows a link with a fresh public key; the
/// app answers with its own through the relay, and both derive the same secret (X25519, then
/// HKDF-SHA256). The relay sees two public keys and a box it can't open. `docs/push.md` has the
/// design; `core.py` in the plugin is the other end of everything in this file.

/// What the plugin tells the phone, as it is sealed: short keys, since every byte rides in a
/// notification Apple caps at 4 KB.
nonisolated struct PushNote: Codable, Equatable, Sendable {
    enum Kind: String, Sendable {
        /// The agent finished a reply (`b` is how it starts).
        case reply
        /// A command waits for a yes or no (`b` is the command, `d` why it was stopped).
        case approval
        /// The agent asked the person something (`b` is the question, `d` its choices on a line,
        /// `c` the choices one by one when it can be answered from the notification).
        case question
        /// A command waits for the sudo password (`b` is the command, when Hermes says which).
        case sudo
        /// A skill waits for a secret (`b` is what it asks for, `d` the variable it is for).
        case secret
        /// The turn ended without a reply (`b` is why).
        case failed
        /// A task the agent had handed off came back. `b` is what the agent says about it, in
        /// a reply nobody asked for just now, or what the task itself reported when no such
        /// reply follows (`d` then says how it ended, when not well).
        case task
        /// The first note after pairing: the plugin has the key too.
        case paired
        /// `hermes redde-push test`.
        case test
        /// What the agent wrote for its widget in a turn the phone wasn't following (`t` and `b`
        /// are the title and the text, `f` and `u` from and until when; neither `t` nor `b`
        /// clears it). Sent only to a phone that has the widget's phone tool turned on.
        case widget
        /// A bot's message in a group chat the phone follows (`g` the room, `t` its name, `d` the
        /// bot, `b` the message).
        case group
        /// A bot waits on the person in a group chat: `w` "approval" (`b` the command, `r` why it
        /// needs approval, `h` its digest) or "retry" (`x` the turn's task).
        case groupWait = "group_wait"
        /// One of a bot's schedules ran (`p` the bot's profile, `d` its name, `t` the schedule's,
        /// `b` what it came up with; `w` "failed" when it didn't finish). Its answer is in the
        /// bot's chat; a `[redde-notify]` job's, `x` "brief" and `i` the job, is a briefing,
        /// kept by `AgentBriefing`; a goal's check-in, with `o` and `q`, is kept by `GoalReport`.
        case routine
        /// An agent is calling (`p` its profile, `d` its name, `b` what it says first, `s` the
        /// conversation it called from, `i` the call's id). It comes as a VoIP push, to the app
        /// alone, which rings with CallKit (`AgentCalls`); a call not answered is shown with this
        /// note's words (`fill`).
        case call
        /// Things an agent could do for the person, as cards to take or put away (`p` its
        /// profile, `d` its name, `i` the offer's id, `y` the ideas). Kept by `AgentIdeas`.
        case ideas
        /// A watch saw something change (`p` the agent's profile, `d` its name, `t` what is
        /// watched, `b` what changed, or why it couldn't look with `w` "failed", `i` the watch).
        /// Kept by `WatchReport`.
        case watch
        /// A bot asks for a key (`request_secret`): `i` the request, `t` the variable, `b` why,
        /// `g` the profile whose .env it goes in, `p` and `d` the asking agent, `r` "1" when it
        /// replaces one. Never a value: the person pastes it into Redde's card (`KeyRequests`).
        case key
        /// Time to check the traffic for a Leave-By Alert (`i` the alert's opaque id, `t` the
        /// event's title): the extension asks Apple Maps again and moves it (`LeaveCheck`).
        case leave
        /// Email (Redde's plugin 1.16, `mail.py`): `x` "rule", a rule he made to be told matched
        /// (`t` the title, `b` who and what, `i` the rule or the log entry). Tapped, the Inbox.
        case mail
        /// One of an agent's workstreams (Redde's plugin 1.22, `work.py`): `p` the agent's
        /// profile, `d` its name, `x` its id (W3), `t` its title, `w` "done", "failed" or
        /// "needs" (it waits for an approval, `b` the command; else `b` its last words), `s` its
        /// own chat, which a tap opens (`Workstreams`); `r` "api" for one run by the Hermes API's
        /// gateway (1.23), whose chat is opened there.
        case work
        /// Notes the person cleared on another of their devices (Redde's plugin 1.33): `b` their
        /// ids (`m`), by commas, to take out of this one's Notification Center (`NoteClears`). A
        /// silent push; it shows only through a relay too old to send it so.
        case clear
    }

    var v = 1
    var k: String
    /// The Hermes session the note is about.
    var s: String?
    /// The conversation's title.
    var t: String?
    var b: String?
    var d: String?
    /// The name of the machine Hermes runs on.
    var n: String?
    var at: Double?
    /// On an approval that can be answered from the notification: `digest(of:)` the command, so
    /// the answer is given to that command and no other. Absent when it can't be (a turn the
    /// Dashboard has no hand in: over the Hermes API, or at a terminal). On a question that can
    /// be answered from it: the same of the question's text.
    var h: String?
    /// A question's choices, to make buttons of. Absent for one answered in words.
    var c: [String]?
    /// On an approval or a question (Redde's plugin 1.59, GitHub issue 89): how many seconds
    /// Hermes waits for the answer (its `approvals.timeout`, its clarify timeout), so it is kept
    /// as waiting that long (`NeedsYou`). Absent from an older plugin.
    var a: Int?
    /// On a note for the widget: from when it shows and until when it holds, when the agent
    /// said, as the agent wrote them (`DeviceDates`), so a time without a zone is the phone's.
    var f: String?
    var u: String?
    /// On a group chat's note: the room, what it waits on ("approval", "retry"), why a command
    /// needs approval, and the task of a turn to try again.
    var g: String?
    var w: String?
    var r: String?
    var x: String?
    /// On a bot's schedule's, and a call's: the bot's profile ("default", the main agent).
    var p: String?
    /// On a call: its own id. On ideas: the offer's.
    var i: String?
    /// On ideas: each one's heading (`t`), why now (`w`) and the request it would carry out (`r`).
    var y: [Idea]?
    /// On a goal's check-in (a `routine` note, Redde's plugin 1.15): the goal (`GoalReport`) and
    /// how far along it is, steps done of all of them ("3/7").
    var o: String?
    var q: String?
    /// On a briefing's (Redde's plugin 1.21.1): the session its run was in, which a tap can open
    /// (`Settings.briefingTapsOpenRun`, GitHub issue 62).
    var j: String?
    /// On a briefing's (Redde's plugin 1.26.0): the place its weather is for, from the run's
    /// `WEATHER:` line ("here" for where the person is), for the forecast card.
    var e: String?
    /// The note's own id, the same on every device it went to (Redde's plugin 1.33), so one
    /// cleared on one device is cleared on the others (`NoteClears`). Twelve hex digits.
    var m: String?
    /// A briefing of a job set to Drawer Only on one of the person's devices (Redde's plugin
    /// 1.34): "drawer". It comes quietly, and the job is kept to the drawer here too.
    var z: String?
    /// How loudly it asks to be shown (Redde's plugin 1.57, `core.LEVELS`): "now", it needs the
    /// person (a reminder they set, a watch's URGENT find, a security notice); "look", it's about
    /// today (a meeting's prep). `NoteGroup.of` reads it; without it, the note's kind decides.
    var l: String?

    nonisolated struct Idea: Codable, Equatable, Sendable {
        var t: String?
        var w: String?
        var r: String?
        /// The to-do or reminder it's about, by its title, which Done ticks off (plugin 1.67.0).
        var i: String?
    }

    /// Nil for a kind a newer plugin sends and this build doesn't know.
    var kind: Kind? { Kind(rawValue: k) }

    /// The plugin calls a main agent with no Bot Mode title "Hermes": the name the person gave it
    /// is a setting here, which that Hermes never hears of. So a reminder set in Sol's chat said
    /// it came from "Hermes" (2026-11-23). Only where `d` is the agent's name, and only that word:
    /// a title the agent has on the server stays.
    func namingMainAgent(_ name: String?) -> PushNote {
        guard let name, !name.isEmpty, p == "default", d == "Hermes", let kind,
              [Kind.routine, .work, .watch, .call, .ideas, .key].contains(kind) else { return self }
        var named = self
        named.d = name
        return named
    }
}

/// What the person calls their main agent, in the app group for the notification extension, which
/// has no `Settings`. Empty when they haven't named it.
nonisolated enum MainAgentName {
    private static let key = "push.mainAgentName"
    static var shared: UserDefaults? { UserDefaults(suiteName: PushVault.group) }

    static func save(_ name: String, in defaults: UserDefaults? = shared) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (defaults?.string(forKey: key) ?? "") != name else { return }
        if name.isEmpty { defaults?.removeObject(forKey: key) } else { defaults?.set(name, forKey: key) }
    }

    static func read(in defaults: UserDefaults? = shared) -> String? {
        defaults?.string(forKey: key)
    }
}

/// One Hermes this device (an iPhone, an iPad, a Mac) is paired with.
nonisolated struct PushPairing: Codable, Equatable, Identifiable, Sendable {
    /// The relay's name for this phone as that Hermes knows it. Not a secret.
    var id: String
    /// What the plugin shows the relay to be let through, and the app to change or remove the
    /// registration.
    var sendKey: String
    /// The key notes are sealed with. The relay never has it.
    var key: Data
    var relay: String
    /// The machine's name, from the first note that arrives. Empty until then.
    var host = ""
    /// To the second, so a copy read back from the Keychain equals the one written.
    var pairedAt = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded())
    /// A note has arrived and opened: the plugin took the answer and derived the same key.
    var confirmed = false
    /// The plugin said so itself, when the pairing was made over the Dashboard: it opened the
    /// answer, so it has the key, whether or not a note has got through yet. Optional so a
    /// pairing saved before this existed still reads.
    var accepted: Bool?
    /// Which of Redde's servers it was made over (`Settings.activeServerID`), when made over the
    /// Dashboard: pairing that server again replaces this one. Nil for one made from a code, or
    /// saved before 2026-11-04.
    var server: String?

    /// The plugin has this phone: by its own word, or by a note that proves it.
    var isPaired: Bool { confirmed || accepted == true }
}

nonisolated enum PushSeal {
    static let pairingAAD = Data("redde-push pairing".utf8)

    enum Failure: Error { case malformed }

    /// Where on the relay the answer to an offer is left: named after the offered key, so the
    /// plugin and the phone find the same place without telling the relay anything else.
    static func rendezvous(offered: Data) -> String {
        hex(SHA256.hash(data: Data("redde-push rendezvous v1".utf8) + offered).prefix(16))
    }

    /// The key notes are sealed with and the key the pairing answer is sealed with.
    static func keys(shared: SharedSecret, offered: Data, answered: Data) -> (note: Data, box: SymmetricKey) {
        let material = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: offered + answered,
                                                      sharedInfo: Data("redde-push v1".utf8), outputByteCount: 64)
        let bytes = material.withUnsafeBytes { Data($0) }
        return (bytes.prefix(32), SymmetricKey(data: bytes.suffix(32)))
    }

    /// Four bytes that say which pairing a note is from, and nothing about the key.
    static func keyID(_ key: Data) -> Data {
        Data(SHA256.hash(data: Data("redde-push key id".utf8) + key).prefix(4))
    }

    /// AES-256-GCM, as nonce, ciphertext, tag: what the plugin's `seal` writes.
    static func seal(_ plaintext: Data, key: SymmetricKey, aad: Data) throws -> Data {
        guard let combined = try AES.GCM.seal(plaintext, using: key, authenticating: aad).combined else { throw Failure.malformed }
        return combined
    }

    static func open(_ sealed: Data, key: SymmetricKey, aad: Data) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key, authenticating: aad)
    }

    /// The phone's half of a pairing: its public key, and its relay id and send key sealed for
    /// the plugin. `noteKey` is what both ends will seal notes with. `kind`: what this device is
    /// ("iphone", "ipad", "mac"), so the plugin lists it as that and never rings a Mac (asked
    /// 2026-10-30, "pair the mac and ipad for push"); a plugin from before takes no notice.
    static func answer(to offered: Data, deviceID: String, sendKey: String, name: String, kind: String? = nil,
                       with privateKey: Curve25519.KeyAgreement.PrivateKey = .init()) throws -> (pub: String, box: String, noteKey: Data) {
        let shared = try privateKey.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: offered))
        let mine = privateKey.publicKey.rawRepresentation
        let keys = keys(shared: shared, offered: offered, answered: mine)
        var said = ["id": deviceID, "send": sendKey, "name": name]
        if let kind { said["kind"] = kind }
        let inside = try JSONSerialization.data(withJSONObject: said)
        return (base64URL(mine), base64URL(try seal(inside, key: keys.box, aad: pairingAAD)), keys.note)
    }

    /// Opens what a notification carries (`e`), with whichever pairing it was sealed for: four
    /// bytes of key id, then the note sealed to that pairing's id.
    static func note(from payload: String, pairings: [PushPairing]) -> (note: PushNote, pairing: PushPairing)? {
        guard let blob = Data(base64Encoded: payload), blob.count > 4 + 12 + 16 else { return nil }
        let id = blob.prefix(4), sealed = Data(blob.dropFirst(4))
        for pairing in pairings where keyID(pairing.key) == id {
            guard let plain = try? open(sealed, key: SymmetricKey(data: pairing.key), aad: Data(pairing.id.utf8)),
                  let note = try? JSONDecoder().decode(PushNote.self, from: plain) else { continue }
            return (note.namingMainAgent(MainAgentName.read()), pairing)
        }
        return nil
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func data(base64URL text: String) -> Data? {
        var standard = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        standard += String(repeating: "=", count: (4 - standard.count % 4) % 4)
        return Data(base64Encoded: standard)
    }

    static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}

/// Where the pairings are kept: one Keychain item the notification extension can read too, and
/// readable after the first unlock, since a notification can arrive while the phone is locked. It
/// never leaves this device.
nonisolated enum PushVault {
    static let group = "group.com.goosehouse.echo"
    private static let service = "com.goosehouse.echo.push"
    /// The item's name. Tests keep theirs under another, beside the real one.
    static let account = "pairings"

    /// The Keychain access group the app and its notification extension share. On the iPhone and
    /// the iPad, the app group. On the Mac, an app group is a Keychain access group only "should"
    /// be, by Apple's word (2025), so it is one of the restricted kind, which every Mac keychain
    /// honours: `<team>.<the app's id>.push`, the second the app lists (`Mac/Redde.entitlements`)
    /// and the extension's own (`EchoPushMac`), read off this process's entitlements. A Debug
    /// build's app has an id of its own, and so a group of its own.
    static let keychainGroup: String = {
        #if os(macOS)
        return MacEntitlements.value("keychain-access-groups").flatMap { $0 as? [String] }?
            .first { $0.hasSuffix(".push") } ?? group
        #else
        return group
        #endif
    }()

    private static func query(_ account: String) -> [String: Any] {
        #if os(macOS)
        // A Mac's data protection keychain: the file-based one asks.
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account, kSecAttrAccessGroup as String: keychainGroup, kSecUseDataProtectionKeychain as String: true]
        #else
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account, kSecAttrAccessGroup as String: keychainGroup]
        #endif
    }

    static func load(account: String = account) -> [PushPairing] {
        var query = query(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return [] }
        return (try? JSONDecoder().decode([PushPairing].self, from: data)) ?? []
    }

    @discardableResult
    static func save(_ pairings: [PushPairing], account: String = account) -> Bool {
        let query = query(account)
        guard !pairings.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard let data = try? JSONEncoder().encode(pairings) else { return false }
        let attributes: [String: Any] = [kSecValueData as String: data,
                                         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updated == errSecItemNotFound {
            return SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil) == errSecSuccess
        }
        return updated == errSecSuccess
    }

    /// A note from this pairing arrived and opened: it works, and the machine has a name.
    static func confirm(_ pairing: PushPairing, host: String?, account: String = account) {
        var all = load(account: account)
        guard let index = all.firstIndex(where: { $0.id == pairing.id }) else { return }
        let host = host ?? all[index].host
        guard !all[index].confirmed || all[index].host != host else { return }
        all[index].confirmed = true
        all[index].host = host
        save(all, account: account)
    }
}

#if os(macOS)
/// What this Mac process was signed with: its Keychain groups (`PushVault.keychainGroup`), and
/// whether Apple routes its notifications through the sandbox (`PushService.environment`).
nonisolated enum MacEntitlements {
    static func value(_ key: String) -> Any? {
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        return SecTaskCopyValueForEntitlement(task, key as CFString, nil)
    }
}
#endif

/// Whether Redde's notifications make a sound (Settings › Voice › Notification sound). In the app
/// group, because the notification extension decides for the ones a paired Hermes sends: the
/// relay asks Apple for the default sound every time, and the extension takes it off.
nonisolated enum NotificationSound {
    private static let key = "notificationSound"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: PushVault.group) }

    static var isOn: Bool {
        get { defaults?.object(forKey: key) as? Bool ?? true }
        set { defaults?.set(newValue, forKey: key) }
    }
}

/// Failed turns the app has told the person about itself, so that the note a paired Hermes sends
/// about the same failure can arrive without a second alert. Only a failed turn needs this. The
/// plugin can't know a turn has failed until some time after, when Hermes has tried nothing more
/// (`core.Turns` there), so its note arrives minutes after the app's own banner, by which time
/// the app may not be running to take the duplicate away as it does for the others
/// (`Notifier.sweepRelayDuplicates`). Kept in the app group: the notification extension asks.
nonisolated enum ToldAlready {
    private static let key = "push.toldFailed"
    /// The plugin's longest wait (after a rate limit, eleven minutes) and some more.
    static let window: TimeInterval = 15 * 60
    static var shared: UserDefaults? { UserDefaults(suiteName: PushVault.group) }

    /// The app has shown that the turn in this Hermes session failed.
    static func failed(session: String, at now: Date = .now, in defaults: UserDefaults? = shared) {
        guard !session.isEmpty, let defaults else { return }
        var told = (defaults.dictionary(forKey: key) as? [String: Double] ?? [:])
            .filter { now.timeIntervalSince1970 - $0.value < window }
        told[session] = now.timeIntervalSince1970
        defaults.set(told, forKey: key)
    }

    static func hasFailed(session: String, now: Date = .now, in defaults: UserDefaults? = shared) -> Bool {
        guard let at = (defaults?.dictionary(forKey: key) as? [String: Double])?[session] else { return false }
        return (0 ..< window).contains(now.timeIntervalSince1970 - at)
    }
}

nonisolated extension PushNote {
    /// The identifier of the banner the app posts itself when a turn fails (`Notifier.notify`).
    static let appsFailureBanner = "redde.failed"

    /// True for a note that says what the app has already said: a turn failed, and the app saw it
    /// fail. The extension then lets the note in quietly, in place of the app's banner.
    func repeatsTheApp(now: Date = .now, in defaults: UserDefaults? = ToldAlready.shared) -> Bool {
        guard kind == .failed, let s, !s.isEmpty else { return false }
        return ToldAlready.hasFailed(session: s, now: now, in: defaults)
    }

    /// The category of a reply that arrived as a push: its Reply button waits for an unlock,
    /// because the app is started for it and its saved passwords can't be read while locked.
    static let repliedCategory = "redde.replied.push"
    /// The category of an approval that arrived as a push and can be answered from it: Approve
    /// and Deny, which start the app in the background to answer (`Notifier.answerPushedApproval`).
    static let approvalCategory = "redde.approval.push"
    /// The category of a question that arrived as a push and can be answered from it: a Reply
    /// field, behind an unlock like the rest. A question with choices gets a category of its own
    /// (`choiceCategory`), named after this one, with the choices as buttons beside the field.
    static let questionCategory = "redde.question.push"
    /// Reply, on a question's notification: typed, or with a choice's words after a dot.
    static let replyAction = "redde.reply"
    /// A bot's message in a group chat: Reply, to the room. A command a bot waits on there:
    /// Approve and Deny. A turn there to try again: Retry.
    static let groupRepliedCategory = "redde.group.replied.push"
    static let groupApprovalCategory = "redde.group.approval.push"
    static let groupRetryCategory = "redde.group.retry.push"
    static let retryAction = "redde.group.retry"
    /// `userInfo` keys on a notification that came this way. `session` is also how the app tells
    /// one from a banner it posted itself. `approval` and `question` are the note's `h`.
    static let sessionKey = "session"
    /// Which of Redde's servers the pairing was made over (`PushPairing.server`): a tap opens the
    /// chat there, switching servers when the app is on another.
    static let serverKey = "server"
    static let kindKey = "kind"
    static let approvalKey = "approval"
    static let questionKey = "question"
    /// On a group chat's: the room, and the task of a turn to try again. On a bot's schedule's: the bot.
    static let roomKey = "room"
    static let botKey = "bot"
    /// On a goal's check-in: the goal, whose page a tap opens (its steps to tick, 2026-11-22).
    static let goalKey = "goal"
    static let taskKey = "task"
    /// On a key request's notification: the request, whose card a tap opens.
    static let keyRequestKey = "keyRequest"
    /// On a briefing's: the briefing it was kept as, which a tap opens; and the session its run was in.
    static let briefingKey = "briefing"
    static let runSessionKey = "runSession"
    /// On a workstream's: the profile its chat is in, and what to call that chat.
    static let profileKey = "profile"
    static let titleKey = "title"
    /// On a workstream's: it runs over the Hermes API, where its chat is opened.
    static let viaAPIKey = "api"
    /// The sealed note, as the relay hands it to Apple. Gone once the note has been opened.
    static let sealedKey = "e"
    /// The note's own id (`m`), kept on its notification for `NoteClears`.
    static let noteKey = "note"
    /// The category of a note with no buttons of its own: there so iOS tells the app when it is
    /// swiped away (`customDismissAction`), which `NoteClears` passes on to the other devices.
    static let noteCategory = "redde.note.push"

    /// A note id as the plugin makes them; anything else is never matched or passed on.
    static func isNoteID(_ text: String) -> Bool {
        text.count == 12 && text.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    /// The ids a clear names.
    var clearedIDs: [String] {
        guard kind == .clear else { return [] }
        return (b ?? "").split(separator: ",").map(String.init).filter(Self.isNoteID)
    }

    /// Writes the note into the notification that will be shown in place of the relay's words.
    /// False for a note this build doesn't know: the relay's words stay.
    @discardableResult
    func fill(_ content: UNMutableNotificationContent) -> Bool {
        guard let kind else { return false }
        let host = n.flatMap { $0.isEmpty ? nil : $0 }
        switch kind {
        case .reply:
            content.title = t.flatMap { $0.isEmpty ? nil : $0 } ?? "Redde"
            content.body = String(PlainText.display(b ?? "").prefix(300))
            content.categoryIdentifier = Self.repliedCategory
            content.threadIdentifier = "redde.turn"
        case .approval:
            content.title = String(localized: "Redde needs your approval")
            if let t, !t.isEmpty { content.subtitle = t }
            content.body = [d, b].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
            content.threadIdentifier = "redde.turn"
            if let h, !h.isEmpty, let s, !s.isEmpty { content.categoryIdentifier = Self.approvalCategory }
        case .question, .sudo, .secret, .failed:
            // The titles the app gives its own banners for the same things (`Conversation`).
            content.title = switch kind {
            case .question: String(localized: "Redde has a question")
            case .sudo: String(localized: "Redde needs a sudo password")
            case .secret: String(localized: "Redde needs a secret")
            default: String(localized: "Redde couldn't reply")
            }
            if let t, !t.isEmpty { content.subtitle = t }
            content.body = [b, d].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
            if content.body.isEmpty, kind == .sudo { content.body = String(localized: "Open Redde to enter it.") }
            content.threadIdentifier = "redde.turn"
            if kind == .question, let h, !h.isEmpty, let s, !s.isEmpty { content.categoryIdentifier = Self.questionCategory }
        case .task:
            content.title = String(localized: "A task finished")
            if let t, !t.isEmpty { content.subtitle = t }
            content.body = [String(PlainText.display(b ?? "").prefix(300)), d ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
            content.categoryIdentifier = Self.repliedCategory
            content.threadIdentifier = "redde.turn"
        case .paired:
            content.title = host.map { String(localized: "Paired with \($0)", comment: "Notification: this device was paired with a Hermes server, by its name") }
                ?? String(localized: "Paired", comment: "Notification: this device was paired with a Hermes server")
            // The Redde bridge's (ACP agents) says `d` "bridge"; the Hermes plugin's says nothing more.
            content.body = d == "bridge"
                ? String(localized: "Redde will tell you here when an agent on this computer finishes a reply, waits for you, or couldn't reply.", comment: "Notification: this device was paired with the Redde bridge, which serves agents such as Claude Code")
                : String(localized: "Redde will tell you here when this Hermes finishes a reply, waits for you, or couldn't reply.")
        case .test:
            content.title = host.map { "Redde · \($0)" } ?? "Redde"
            content.body = b ?? String(localized: "Notifications from your Hermes reach this device.", comment: "Notification: hermes redde-push test, when it says nothing of its own")
        case .widget:
            // Not something to be told: it is on the widget. iOS shows every notification that
            // reaches the extension, so this one says what was written and makes no sound.
            let wrote = [t, b].compactMap { $0 }.filter { !$0.isEmpty }
            content.title = String(localized: "Your agent updated its widget")
            content.body = wrote.isEmpty ? String(localized: "It cleared what was there.") : wrote.joined(separator: "\n")
            content.threadIdentifier = "redde.widget"
            content.sound = nil
            content.interruptionLevel = .passive
        case .group:
            // As a group chat's message in Messages: the chat, then who, then what.
            content.title = t.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Group chat")
            if let d, !d.isEmpty { content.subtitle = d }
            content.body = String(PlainText.display(b ?? "").prefix(300))
            content.threadIdentifier = "redde.group.\(g ?? "")"
            if let g, !g.isEmpty { content.categoryIdentifier = Self.groupRepliedCategory }
        case .mail:
            content.title = t.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "New email", comment: "Notification: an email rule matched")
            content.body = String(PlainText.display(b ?? "").prefix(300))
            content.threadIdentifier = "redde.mail"
        case .routine:
            let name = t.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "A schedule", comment: "Notification: a bot's scheduled job, when it has no name")
            content.title = w == "failed" ? String(localized: "\(name) didn't finish", comment: "Notification: a bot's scheduled job, by its name, failed") : name
            if let d, !d.isEmpty { content.subtitle = d }
            content.body = String(PlainText.display(b ?? "").prefix(300))
            content.threadIdentifier = "redde.routine.\(p ?? "")"
        case .call:
            // Not answered: as the Phone app shows a missed call, with what the agent called about.
            if let caller = d.flatMap({ $0.isEmpty ? nil : $0 }) {
                content.title = String(localized: "Missed call from \(caller)", comment: "Notification: an agent, by its name, called and wasn't answered")
            } else {
                content.title = String(localized: "Missed call from your agent")
            }
            content.body = String(PlainText.display(b ?? "").prefix(300))
            content.threadIdentifier = "redde.call"
            content.interruptionLevel = .timeSensitive
        case .watch:
            let what = t.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "A watch", comment: "Notification: something the agent watches, when it has no name")
            content.title = w == "failed" ? String(localized: "Couldn't check \(what)", comment: "Notification: a watch, by what it watches, couldn't look") : what
            if let d, !d.isEmpty { content.subtitle = d }
            content.body = String(PlainText.display(b ?? "").prefix(300))
            content.threadIdentifier = "redde.watch.\(i ?? "")"
        case .ideas:
            let count = y?.count ?? 0
            if let who = d.flatMap({ $0.isEmpty ? nil : $0 }) {
                content.title = String(localized: "\(who) has \(count) ideas for you", comment: "Notification: an agent, by its name, offers things it could do")
            } else {
                content.title = String(localized: "Your agent has \(count) ideas for you")
            }
            content.body = (y ?? []).compactMap { $0.t ?? $0.r }.prefix(5).map { "• " + $0 }.joined(separator: "\n")
            content.threadIdentifier = "redde.ideas"
            content.interruptionLevel = .passive
        case .key:
            if let who = d.flatMap({ $0.isEmpty ? nil : $0 }) {
                content.title = String(localized: "\(who) asks for a key", comment: "Notification: an agent, by its name, asks for a key to be pasted into Redde")
            } else {
                content.title = String(localized: "Your agent asks for a key")
            }
            content.subtitle = t ?? ""
            content.body = [b ?? "", String(localized: "Tap to paste it into Redde. It never goes through a chat.")]
                .filter { !$0.isEmpty }.joined(separator: "\n")
            content.threadIdentifier = "redde.key"
            content.interruptionLevel = .timeSensitive
        case .leave:
            // What shows if the check can't finish in the extension's time: that it looked. The
            // check itself puts its result here (`LeaveCheck.run`).
            content.title = ""
            content.body = String(localized: "Leave-By Alerts checked your calendar.", comment: "Notification: a traffic re-check found no alert waiting any more (the event was deleted or moved)")
            content.threadIdentifier = "redde.leave"
            content.sound = nil
            content.interruptionLevel = .passive
        case .work:
            // As a bot's schedule's: the job, then whose; or, waiting, as an approval is told.
            let who = p == "default" ? nil : d.flatMap { $0.isEmpty ? nil : $0 }
            let job = [x, t].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            if w == "needs" {
                content.title = who.map { String(localized: "\($0) needs your approval", comment: "Notification: a bot, by its name, waits for a command to be approved") }
                    ?? String(localized: "Redde needs your approval")
                content.subtitle = job
                content.body = b ?? ""
                content.interruptionLevel = .timeSensitive
            } else {
                let name = t.flatMap { $0.isEmpty ? nil : $0 } ?? x ?? ""
                content.title = w == "failed" ? String(localized: "\(name) didn't finish", comment: "Notification: a bot's scheduled job, by its name, failed") : name
                if let who { content.subtitle = who }
                content.body = String(PlainText.display(b ?? "").prefix(300))
            }
            content.threadIdentifier = "redde.work.\(p ?? "")"
        case .clear:
            // Shown only when a relay too old for silent pushes sent it as an alert: what it did,
            // quietly, in the list. (The extension takes the notes it names away first.)
            content.title = "Redde"
            content.body = String(localized: "Cleared notifications you'd already seen on another device.",
                                  comment: "Notification, shown quietly: notifications cleared on the person's other device were taken away here too")
            content.sound = nil
            content.interruptionLevel = .passive
            content.threadIdentifier = "redde.clear"
        case .groupWait:
            let who = d.flatMap { $0.isEmpty ? nil : $0 }
            if let t, !t.isEmpty { content.subtitle = t }
            content.threadIdentifier = "redde.group.\(g ?? "")"
            if w == "retry" {
                content.title = String(localized: "A reply didn't finish")
                content.body = String(localized: "Hermes isn't sure how far it got. Retry runs it again.")
                if let g, !g.isEmpty, let x, !x.isEmpty { content.categoryIdentifier = Self.groupRetryCategory }
            } else {
                content.title = who.map { String(localized: "\($0) needs your approval", comment: "Notification: a bot, by its name, waits for a command to be approved") }
                    ?? String(localized: "A bot needs your approval")
                content.body = [r, b].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
                if let g, !g.isEmpty, let h, !h.isEmpty { content.categoryIdentifier = Self.groupApprovalCategory }
            }
        }
        if content.body.isEmpty { content.body = String(localized: "Open Redde to see it.") }
        var info: [AnyHashable: Any] = [Self.kindKey: k]
        if let s, !s.isEmpty { info[Self.sessionKey] = s }
        if kind == .approval || kind == .groupWait, let h, !h.isEmpty { info[Self.approvalKey] = h }
        if kind == .question, let h, !h.isEmpty { info[Self.questionKey] = h }
        if let g, !g.isEmpty { info[Self.roomKey] = g }
        // A bot's opens its chat; the main agent's (a job Sol made) has none to open: Redde opens.
        if kind == .routine, let p, !p.isEmpty, p != "default" { info[Self.botKey] = p }
        if kind == .routine, let o, !o.isEmpty { info[Self.goalKey] = o }
        // A bot's missed call opens its chat; the main agent's, the conversation it called from.
        if kind == .call, let p, !p.isEmpty, p != "default" { info[Self.botKey] = p }
        if kind == .work {
            if let p, !p.isEmpty { info[Self.profileKey] = p }
            if r == "api" { info[Self.viaAPIKey] = true }
            info[Self.titleKey] = [x, t].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        } else if let x, !x.isEmpty { info[Self.taskKey] = x }
        if kind == .key, let i, !i.isEmpty { info[Self.keyRequestKey] = i }
        if let briefing = AgentBriefing.id(of: self) {
            info[Self.briefingKey] = briefing
            if let j, !j.isEmpty { info[Self.runSessionKey] = j }
        }
        content.userInfo = info
        return true
    }

    /// A category for this question alone: its choices as buttons (as many as a notification
    /// shows, four), then the Reply field. Each button's action carries its choice's words, so
    /// the app needs nothing else to know what was answered. Nil for a question that can't be
    /// answered from the notification, or has no choices.
    ///
    /// Categories are registered ahead of time, by the app, and a question's choices are only
    /// known when it arrives; so the notification extension registers this one as the note
    /// comes in (`NotificationService`).
    var choiceCategory: UNNotificationCategory? {
        guard kind == .question, let h, !h.isEmpty, let s, !s.isEmpty else { return nil }
        let choices = (c ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(4)
        guard !choices.isEmpty else { return nil }
        let buttons = choices.map {
            UNNotificationAction(identifier: Self.replyAction + "." + $0, title: $0, options: [.authenticationRequired])
        }
        return UNNotificationCategory(identifier: Self.questionCategory + "." + Self.digest(of: choices.joined(separator: "\u{1F}")),
                                      actions: buttons + [Self.replyField], intentIdentifiers: [], options: [.customDismissAction])
    }

    /// The Reply field on a question's notification, the same with choices beside it or without:
    /// behind an unlock, like every answer given from a notification a paired Hermes sent.
    static var replyField: UNTextInputNotificationAction {
        UNTextInputNotificationAction(identifier: replyAction, title: String(localized: "Reply", comment: "Notification action: answer the agent's question"),
                                      options: [.authenticationRequired],
                                      textInputButtonTitle: String(localized: "Send"), textInputPlaceholder: String(localized: "Your answer"))
    }

    /// What stands for a command in a note: sixteen hex digits of its SHA-256. The plugin's
    /// `core.digest` is the same.
    static func digest(of command: String) -> String {
        PushSeal.hex(SHA256.hash(data: Data(command.utf8)).prefix(8))
    }
}

/// Notifications the person cleared on another of their devices, taken out of this one's
/// Notification Center: by the note id each carries (`PushNote.noteKey`), so a banner Redde posted
/// itself, or one from before notes had ids, is never touched. Used by the app (`NoteClears`) and
/// by the notification extension, for a clear an older relay sent as an alert.
nonisolated enum ClearedNotes {
    static func remove(_ ids: [String], done: (@Sendable (Int) -> Void)? = nil) {
        let wanted = Set(ids.filter(PushNote.isNoteID))
        guard !wanted.isEmpty else { done?(0); return }
        UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
            let gone = delivered.filter { note in
                (note.request.content.userInfo[PushNote.noteKey] as? String).map(wanted.contains) ?? false
            }.map(\.request.identifier)
            if !gone.isEmpty { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: gone) }
            // And their briefings on Today, read here as they were there (2026-11-21), and the
            // ideas dealt with there gone from the deck here (2026-11-23).
            AgentBriefing.markRead(notes: wanted)
            AgentIdea.remove(cleared: wanted)
            done?(gone.count)
        }
    }
}
