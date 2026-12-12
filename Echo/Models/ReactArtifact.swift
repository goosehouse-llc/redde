import CryptoKit
import Foundation

/// A React component in a reply, drawn live as Claude's artifacts are (asked 2026-12-11: "What
/// visual pieces can Claude do that Redde cannot?"). A ```jsx or ```tsx block that stands on its
/// own (a default export, or an `App`, importing only what Redde has) is drawn in a design card
/// (`DesignBlock`); anything else (a piece of someone's codebase, say) stays code. The page loads
/// React and the libraries it imports from the app (`Web/artifacts/artifact.js`), so it works
/// offline and reaches nothing on the web (`DesignDoc.sealed`).
nonisolated enum ReactArtifact {
    static let languages: Set<String> = ["jsx", "tsx", "react"]

    /// The libraries Redde has (`Web/artifacts`), by the names a component imports them by.
    static func isAvailable(_ module: String) -> Bool {
        if ["react", "react-dom", "react-dom/client", "react/jsx-runtime", "recharts", "lucide-react",
            "lodash", "d3", "chart.js", "chart.js/auto", "papaparse"].contains(module) { return true }
        if module.hasPrefix("lodash/") || module.hasPrefix("@/components/ui/") { return true }
        return module.range(of: #"^d3-[a-z-]+$"#, options: .regularExpression) != nil
    }

    /// What a component imports, by module name.
    static func imports(_ code: String) -> [String] {
        let pattern = #"\bfrom\s+['"]([^'"]+)['"]|^\s*import\s+['"]([^'"]+)['"]|\brequire\(\s*['"]([^'"]+)['"]\s*\)"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let text = code as NSString
        return re.matches(in: code, range: NSRange(location: 0, length: text.length)).compactMap { match in
            (1...3).lazy.compactMap { i -> String? in
                let r = match.range(at: i)
                return r.location == NSNotFound ? nil : text.substring(with: r)
            }.first
        }
    }

    /// Whether a code block is a component to draw: JSX, something to show (a default export
    /// or an `App`), and nothing imported that Redde hasn't got.
    static func isDrawable(language: String?, code: String) -> Bool {
        guard let language, languages.contains(language.lowercased()) else { return false }
        guard code.range(of: #"<[A-Za-z>]"#, options: .regularExpression) != nil else { return false }
        let shows = code.range(of: #"\bexport\s+default\b"#, options: .regularExpression) != nil
            || code.range(of: #"\b(function|const|let|class)\s+App\b"#, options: .regularExpression) != nil
        return shows && imports(code).allSatisfy(isAvailable)
    }

    /// Where what the component saves is kept: by its name, so the next version of it finds
    /// the same data; by its source when its name says nothing (`App`).
    static func storageSpace(_ code: String) -> String {
        let patterns = [#"export\s+default\s+function\s+([A-Z][A-Za-z0-9_]*)"#, #"export\s+default\s+(?:class\s+)?([A-Z][A-Za-z0-9_]*)"#]
        let generic: Set<String> = ["App", "Component", "Main", "Artifact", "Default", "Page", "Demo", "Example", "Home"]
        for pattern in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let match = re.firstMatch(in: code, range: NSRange(location: 0, length: (code as NSString).length)) else { continue }
            let name = (code as NSString).substring(with: match.range(at: 1))
            if !generic.contains(name) { return "name-" + name }
        }
        let digest = SHA256.hash(data: Data(code.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "source-" + digest
    }

    /// The page a component is drawn in: on white, as Claude shows them (they're written for
    /// a light page), its source held as JSON for the loader.
    static func page(code: String) -> String {
        let json = (try? JSONEncoder().encode(code)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        // Nothing in it can end the script it sits in.
        let held = json.replacingOccurrences(of: "<", with: "\\u003c")
        return """
        <!doctype html><html><head><meta charset="utf-8">\
        <meta name="viewport" content="width=device-width, initial-scale=1">\
        <style>html{background:transparent}body{background:#fff;color:#0f172a;color-scheme:light;border-radius:8px;overflow:hidden}\
        #root{padding:12px}.redde-artifact-error{font:13px -apple-system,system-ui,sans-serif;color:#b91c1c;padding:4px;white-space:pre-wrap}</style>\
        </head><body><div id="root"></div>\
        <script id="artifact-source" type="application/json">\(held)</script>\
        <script src="\(WebAssets.base)artifacts/artifact.js"></script></body></html>
        """
    }
}

/// Where the app's bundled web files are reached from a page (`WebBlockAssets`).
nonisolated enum WebAssets {
    static let base = "redde-web://assets/"
}
