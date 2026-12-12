import Foundation

/// The libraries a page in a reply loads from the web, served from the app instead (2026-12-11,
/// item 2 of "what Claude draws that Redde can't"). A page in a reply is sealed
/// (`DesignDoc.sealed`): its `<script src="https://cdn…">` never loaded, and a chart written the
/// usual way (Chart.js from jsDelivr, D3 from d3js.org) was drawn blank. Where the app has the
/// library (`Web/artifacts`), its copy is loaded in that script's place, and a module's
/// `import … from "https://…"` of it is made to take it from there: offline, and nothing from the
/// web runs. Anything else the page names stays as it was, and still doesn't load.
nonisolated enum WebLibraries {
    /// A library the app has.
    struct Library: Equatable {
        /// The files that load it, in order, under `Web/` (React before what needs it).
        let files: [String]
        /// Run after its files: what a page that loads it may count on being there.
        var after: String? = nil
        /// What a module imports from it (`import * as x`, `import { a }`), as JavaScript.
        let namespace: String
        /// What `import x from` gives.
        var defaultValue: String? = nil
    }

    private static let react = "artifacts/react.production.min.js"
    private static let reactDOM = "artifacts/react-dom.production.min.js"

    static let chartJS = Library(files: ["artifacts/chart.umd.min.js", "artifacts/page-charts.js"],
                                 namespace: "Object.assign({ Chart: window.Chart, registerables: [] }, window.Chart)",
                                 defaultValue: "window.Chart")
    static let d3 = Library(files: ["artifacts/d3.min.js"], namespace: "window.d3")

    /// The library a package is, by its npm name (or cdnjs's, or a bare import's) and the path
    /// after it.
    static func library(named rawName: String, path: String = "") -> Library? {
        let name = rawName.lowercased()
        switch name {
        case "react": return Library(files: [react], namespace: "window.React")
        case "react-dom": return Library(files: [react, reactDOM], namespace: "window.ReactDOM")
        case "chart.js": return chartJS
        case "d3": return d3
        case "lodash", "lodash.js", "lodash-es": return Library(files: ["artifacts/lodash.min.js"], namespace: "window._")
        case "papaparse": return Library(files: ["artifacts/papaparse.min.js"], namespace: "window.Papa")
        case "recharts": return Library(files: [react, reactDOM, "artifacts/recharts.min.js"], namespace: "window.Recharts")
        case "lucide-react": return Library(files: [react, "artifacts/lucide-react.min.js"], namespace: "window.LucideReact")
        case "mermaid": return Library(files: ["mermaid.min.js"], namespace: "window.mermaid", defaultValue: "window.mermaid")
        // Tailwind's browser build. A page written for the old Play CDN sets `tailwind.config`
        // after it, which this one hasn't: there to be set, not an error that stops the page.
        case "tailwindcss", "@tailwindcss/browser":
            return Library(files: ["artifacts/tailwind.min.js"], after: "window.tailwind = window.tailwind || {};", namespace: "window.tailwind")
        // Babel in the page, for `<script type="text/babel">`: Sucrase does it (`babel.js`).
        case "@babel/standalone", "babel-standalone": return Library(files: ["artifacts/sucrase.min.js", "artifacts/babel.js"], namespace: "window.Babel")
        default:
            // D3's own modules are all in the one file.
            if name.hasPrefix("d3-"), d3Modules.contains(String(name.dropFirst(3))) { return d3 }
            return nil
        }
    }

    private static let d3Modules: Set<String> = [
        "array", "axis", "brush", "chord", "color", "contour", "delaunay", "dispatch", "drag", "dsv", "ease", "fetch",
        "force", "format", "geo", "hierarchy", "interpolate", "path", "polygon", "quadtree", "random", "scale",
        "scale-chromatic", "selection", "shape", "time", "time-format", "timer", "transition", "zoom",
    ]

    /// The package an address names, on the CDNs pages load from: its name as npm (or cdnjs) has
    /// it and the path after it; nil for anywhere else.
    static func package(of address: String) -> (name: String, path: String)? {
        var url = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cut = url.firstIndex(where: { $0 == "?" || $0 == "#" }) { url = String(url[..<cut]) }
        guard let host = url.firstMatch(of: /(?i)^(?:https?:)?\/\/([^\/]+)\/?(.*)$/) else { return nil }
        let rest = String(host.output.2)
        switch host.output.1.lowercased() {
        case "cdn.jsdelivr.net":
            guard rest.lowercased().hasPrefix("npm/") else { return nil }
            return npm(String(rest.dropFirst(4)))
        case "unpkg.com", "cdn.skypack.dev": return npm(rest)
        case "esm.sh":
            return npm(rest.replacing(/^(?:v\d+\/|stable\/)/, with: ""))
        case "ga.jspm.io":
            guard rest.hasPrefix("npm:") else { return nil }
            return npm(String(rest.dropFirst(4)))
        case "cdnjs.cloudflare.com":
            guard let m = rest.firstMatch(of: /^ajax\/libs\/([^\/]+)\/[^\/]+\/?(.*)$/) else { return nil }
            return (String(m.output.1), String(m.output.2))
        case "d3js.org":
            guard let m = rest.firstMatch(of: /^(d3(?:-[a-z-]+)?)(?:\.v\d+)?(?:\.min)?\.js$/) else { return nil }
            return (String(m.output.1), "")
        case "cdn.tailwindcss.com": return ("tailwindcss", rest)
        default: return nil
        }
    }

    /// "chart.js@4.4.1/dist/chart.umd.min.js" → ("chart.js", "dist/chart.umd.min.js"); a scoped
    /// name ("@babel/standalone@7") keeps its scope.
    private static func npm(_ spec: String) -> (name: String, path: String)? {
        guard let m = spec.firstMatch(of: /^(@[^\/@]+\/[^\/@]+|[^\/@]+)(?:@[^\/]*)?\/?(.*)$/) else { return nil }
        let name = String(m.output.1)
        return name.isEmpty ? nil : (name, String(m.output.2))
    }

    /// The library a script's address or a module's import names: a CDN's address, or a bare
    /// name ("d3", "chart.js/auto"), through the page's import map when it has one.
    static func library(for specifier: String, imports: [String: String] = [:]) -> Library? {
        let address = imports[specifier] ?? specifier
        if let found = package(of: address) { return library(named: found.name, path: found.path) }
        guard !address.contains(":"), !address.hasPrefix("."), !address.hasPrefix("/"), let found = npm(address) else { return nil }
        return library(named: found.name, path: found.path)
    }

    // MARK: The page

    /// The page with the libraries the app has loaded from the app: each script from a CDN that
    /// is one of them, replaced by the app's copy (once a page, whichever script asked first);
    /// each module's import of one, taken from what that copy sets; Tailwind's stylesheet, by
    /// Tailwind itself.
    static func local(_ html: String) -> String {
        let pattern = #"<script\b([^>]*)>([\s\S]*?)</script\s*>|<link\b[^>]*>"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return html }
        let text = html as NSString
        let matches = re.matches(in: html, range: NSRange(location: 0, length: text.length))
        guard !matches.isEmpty else { return html }
        let imports = importMap(html)
        var loaded = Set<String>()
        var out = ""
        var at = 0

        func tags(_ library: Library) -> String {
            var made = ""
            for file in library.files where !loaded.contains(file) {
                loaded.insert(file)
                made += "<script src=\"\(WebAssets.base)\(file)\"></script>"
            }
            if let after = library.after, !loaded.contains(after) {
                loaded.insert(after)
                made += "<script>\(after)</script>"
            }
            return made
        }

        for match in matches {
            out += text.substring(with: NSRange(location: at, length: match.range.location - at))
            at = match.range.location + match.range.length
            let whole = text.substring(with: match.range)
            if whole.lowercased().hasPrefix("<link") {
                // Tailwind as a stylesheet from a CDN (cdnjs's 2.x): Tailwind's browser build draws the same classes.
                if let href = attribute("href", in: whole), attribute("rel", in: whole)?.lowercased() == "stylesheet",
                   let found = package(of: href), ["tailwindcss", "@tailwindcss/browser"].contains(found.name.lowercased()),
                   let library = library(named: found.name) {
                    out += tags(library)
                } else {
                    out += whole
                }
                continue
            }
            let opening = text.substring(with: match.range(at: 1))
            let body = text.substring(with: match.range(at: 2))
            if let src = attribute("src", in: opening) {
                if let library = library(for: src, imports: imports) { out += tags(library) } else { out += whole }
                continue
            }
            guard attribute("type", in: opening)?.lowercased() == "module" else { out += whole; continue }
            var needed: [Library] = []
            let rewritten = rewriteImports(body, imports: imports) { needed.append($0) }
            out += needed.map(tags).joined() + "<script\(opening)>\(rewritten)</script>"
        }
        out += text.substring(from: at)
        return out
    }

    /// A tag's attribute, unquoted; nil when it hasn't got it (`src`, not `data-src`).
    static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = #"(?:^|[\s"'])"# + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: tag, range: NSRange(location: 0, length: (tag as NSString).length)) else { return nil }
        for i in 1...3 where m.range(at: i).location != NSNotFound {
            return (tag as NSString).substring(with: m.range(at: i))
        }
        return nil
    }

    /// The page's import map (`<script type="importmap">`): a name to the address it stands for.
    static func importMap(_ html: String) -> [String: String] {
        guard let re = try? NSRegularExpression(pattern: #"<script\b([^>]*)>([\s\S]*?)</script\s*>"#, options: [.caseInsensitive]) else { return [:] }
        let text = html as NSString
        var map: [String: String] = [:]
        for m in re.matches(in: html, range: NSRange(location: 0, length: text.length))
        where attribute("type", in: text.substring(with: m.range(at: 1)))?.lowercased() == "importmap" {
            guard let data = text.substring(with: m.range(at: 2)).data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let imports = json["imports"] as? [String: String] else { continue }
            map.merge(imports) { first, _ in first }
        }
        return map
    }

    /// A module's imports of a library the app has, made to read what its copy set
    /// (`import * as d3 from "https://cdn.jsdelivr.net/npm/d3@7/+esm"` → `const d3 = window.d3;`);
    /// every other import as it was. `uses` hears each library taken.
    static func rewriteImports(_ code: String, imports: [String: String] = [:], uses: (Library) -> Void) -> String {
        let pattern = #"\bimport\s+(?:([\w$*{}\s,]+?)\s+from\s+)?(["'])([^"'\n]+)\2\s*;?"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return code }
        let text = code as NSString
        var out = ""
        var at = 0
        for m in re.matches(in: code, range: NSRange(location: 0, length: text.length)) {
            let specifier = text.substring(with: m.range(at: 3))
            guard let library = library(for: specifier, imports: imports) else { continue }
            let clause = m.range(at: 1).location == NSNotFound ? "" : text.substring(with: m.range(at: 1))
            guard let made = statements(clause, library: library) else { continue }
            uses(library)
            out += text.substring(with: NSRange(location: at, length: m.range.location - at)) + made
            at = m.range.location + m.range.length
        }
        return out + text.substring(from: at)
    }

    /// `import`'s clause as declarations: `* as x`, `x`, `{ a, b as c }`, or a default and one of
    /// the others. nil for one it can't read.
    private static func statements(_ clause: String, library: Library) -> String? {
        let clause = clause.trimmingCharacters(in: .whitespacesAndNewlines)
        if clause.isEmpty { return "" }   // `import "…"`: loaded, nothing named
        var parts: [String] = []
        var rest = Substring(clause)
        // A default first: `x` or `x, …`.
        if let m = rest.firstMatch(of: /^([A-Za-z_$][\w$]*)\s*(?:,\s*|$)/) {
            parts.append("const \(m.output.1) = \(library.defaultValue ?? library.namespace);")
            rest = rest[m.range.upperBound...]
        }
        let named = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        if named.isEmpty {
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }
        if let m = named.firstMatch(of: /^\*\s*as\s+([A-Za-z_$][\w$]*)$/) {
            parts.append("const \(m.output.1) = \(library.namespace);")
        } else if let m = named.firstMatch(of: /^\{([^}]*)\}$/) {
            let names = m.output.1.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            var fields: [String] = []
            for name in names {
                if let renamed = name.firstMatch(of: /^([\w$]+)\s+as\s+([\w$]+)$/) {
                    fields.append(renamed.output.1 == "default" ? "default: \(renamed.output.2)" : "\(renamed.output.1): \(renamed.output.2)")
                } else if name.wholeMatch(of: /[\w$]+/) != nil {
                    fields.append(name)
                } else {
                    return nil
                }
            }
            let source = fields.contains(where: { $0.hasPrefix("default:") })
                ? "Object.assign({ default: \(library.defaultValue ?? library.namespace) }, \(library.namespace))" : library.namespace
            parts.append("const { \(fields.joined(separator: ", ")) } = \(source);")
        } else {
            return nil
        }
        return parts.joined(separator: " ")
    }
}
