import Foundation

/// What a React component in a reply saves (`window.storage`, the calls Claude's artifacts have):
/// kept on this device for that component (`ReactArtifact.storageSpace`), one file each, so a
/// habit tracker still has yesterday's ticks when the chat is opened again. Text values only,
/// as Claude's are; "shared" data is kept apart from the rest, though here both are the
/// person's own.
@MainActor
final class ArtifactStorage {
    static let shared = ArtifactStorage()

    /// Claude's limits: a key of up to 200 characters, a value of up to 5 MB.
    static let keyLimit = 200
    static let valueLimit = 5 * 1024 * 1024
    /// All a component keeps.
    static let spaceLimit = 10 * 1024 * 1024

    private let folder: URL
    private var cache: [String: [String: String]] = [:]

    init(folder: URL? = nil) {
        self.folder = folder ?? URL.applicationSupportDirectory.appending(path: "ArtifactStorage", directoryHint: .isDirectory)
    }

    /// A page's call, as its bridge sends it, and what goes back to the page: Claude's shapes
    /// (`{key, value, shared}`, `{keys, prefix, shared}`…), null for a key never set, or
    /// `{error}`.
    func answer(_ body: Any) -> Any {
        guard let call = body as? [String: Any], let op = call["op"] as? String,
              let space = (call["space"] as? String).flatMap(Self.safe) else { return ["error": "Not a storage call."] }
        let shared = call["shared"] as? Bool ?? false
        var data = load(space)
        func stored(_ key: String) -> String { (shared ? "shared/" : "own/") + key }
        switch op {
        case "get":
            guard let key = call["key"] as? String else { return ["error": "No key."] }
            guard let value = data[stored(key)] else { return NSNull() }
            return ["key": key, "value": value, "shared": shared]
        case "set":
            guard let key = call["key"] as? String, let value = call["value"] as? String else { return ["error": "No key or value."] }
            guard !key.isEmpty, key.count <= Self.keyLimit, !key.contains("/"), !key.contains("\\"), !key.contains("'"), !key.contains("\"") else {
                return ["error": "Keys are up to \(Self.keyLimit) characters, without slashes or quotes."]
            }
            guard value.utf8.count <= Self.valueLimit else { return ["error": "That's more than 5 MB to keep under one key."] }
            data[stored(key)] = value
            guard data.values.reduce(0, { $0 + $1.utf8.count }) <= Self.spaceLimit else { return ["error": "This page has saved all it can (10 MB)."] }
            save(data, space)
            return ["key": key, "value": value, "shared": shared]
        case "delete":
            guard let key = call["key"] as? String else { return ["error": "No key."] }
            let deleted = data.removeValue(forKey: stored(key)) != nil
            if deleted { save(data, space) }
            return ["key": key, "deleted": deleted, "shared": shared]
        case "list":
            let prefix = call["prefix"] as? String ?? ""
            let mine = shared ? "shared/" : "own/"
            let keys = data.keys.filter { $0.hasPrefix(mine + prefix) }.map { String($0.dropFirst(mine.count)) }.sorted()
            return ["keys": keys, "prefix": prefix, "shared": shared]
        default:
            return ["error": "Unknown call \(op)."]
        }
    }

    /// A space's name as a file's: letters, digits, dashes and underscores (`name-Habits`).
    nonisolated static func safe(_ space: String) -> String? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !space.isEmpty, space.count <= 120, space.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return space
    }

    private func file(_ space: String) -> URL { folder.appending(path: space + ".json") }

    private func load(_ space: String) -> [String: String] {
        if let cached = cache[space] { return cached }
        let data = (try? Data(contentsOf: file(space))).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        cache[space] = data
        return data
    }

    private func save(_ data: [String: String], _ space: String) {
        cache[space] = data
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(data).write(to: file(space), options: .atomic)
    }
}
