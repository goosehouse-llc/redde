import Foundation

/// What a screen told the host to pass on to the agent (`ui/update-model-context`), with the
/// person's next message: as the turn's instructions on the Hermes API, or as a note on the
/// message (handed to the plugin, else riding on it, taken off again when it's read back).
nonisolated enum McpAppNote {
    /// The most of it that goes with a message.
    static let limit = 4_000

    static func instruction(_ context: String) -> String {
        "What the screens of the tools you used in this chat (MCP Apps) show the user now, as the screens put it: "
            + String(context.prefix(limit))
    }

    static let opening = "\n\n[Screens now: "
    static func note(_ context: String) -> String {
        opening + String(context.prefix(limit)).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "]", with: ")") + "]"
    }

    /// A message loaded back from the server, without the note.
    static func strip(_ text: String) -> String {
        guard text.hasSuffix("]"), let range = text.range(of: opening, options: .backwards),
              !text[range.upperBound...].contains("\n") else { return text }
        return String(text[..<range.lowerBound])
    }
}
