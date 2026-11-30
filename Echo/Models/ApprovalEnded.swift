import Foundation

/// An approval that ended without a yes, said under the reply (GitHub issue 89, point 3: "if it has
/// expired, say so in the transcript … instead of nothing, so it is clear a new ask is needed and
/// why"). Hermes 0.22.2 and later put its own sentence in the tool's answer, `user_summary`, in the
/// server's language: "No answer within 5 minutes — the command did not run.", "You denied this
/// command — it did not run." Older ones say nothing that can be shown, and nothing is.
nonisolated enum ApprovalEnded {
    /// Hermes's words for each approval in the reply's tools that ended without a yes, each once.
    static func lines(_ tools: [ToolActivity]) -> [String] {
        var said: [String] = []
        for tool in tools {
            guard let output = tool.output, let line = summary(output), !said.contains(line) else { continue }
            said.append(line)
        }
        return said
    }

    /// The sentence in one tool's answer, wherever it is: the JSON Hermes stored, the field-a-line
    /// text a live answer is shown as (`ToolActivity.detail`), or JSON cut short.
    static func summary(_ output: String) -> String? {
        guard output.contains("user_summary") else { return nil }
        if let json = try? JSONValue.parse(Data(output.utf8)), json.object != nil {
            guard json["approved"]?.bool != true, json["user_consent"]?.bool != true else { return nil }
            return tidy(json["user_summary"]?.string)
        }
        if let line = output.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("user_summary: ") }) {
            return tidy(String(line.dropFirst("user_summary: ".count)))
        }
        if let m = output.firstMatch(of: /"user_summary"\s*:\s*("(?:[^"\\]|\\.)*")/),
           let words = try? JSONDecoder().decode(String.self, from: Data(m.output.1.utf8)) {
            return tidy(words)
        }
        return nil
    }

    /// What to do about it, after Hermes's words.
    static var again: String {
        String(localized: "Ask again to run it.", comment: "Under a reply: after Hermes's words that an approval timed out or was denied, so the command didn't run")
    }

    private static func tidy(_ text: String?) -> String? {
        guard let line = text?.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces),
              !line.isEmpty else { return nil }
        return line.count <= 200 ? line : String(line.prefix(199)) + "…"
    }
}
