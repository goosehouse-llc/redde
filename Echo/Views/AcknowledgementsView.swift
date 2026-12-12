import SwiftUI

/// Licences for the bundled web libraries (KaTeX, its fonts, mermaid, noVNC, and React's for components in replies) and the terminal's Swift packages
/// (SwiftTerm, Apple's SwiftNIO family), read from Resources/Web/LICENSES.
struct AcknowledgementsView: View {
    /// Read once on appear, not from disk on every body pass.
    @State private var licences: [(String, String)] = []

    private static func loadLicences() -> [(String, String)] {
        let dir = Bundle.main.resourceURL?.appending(path: "Web/LICENSES")
        let names = ["KaTeX-MIT", "KaTeX-fonts-OFL", "mermaid-MIT", "noVNC-MPL", "SwiftTerm-MIT", "Swift-packages-Apache",
                     "React-MIT", "Sucrase-MIT", "Recharts-MIT", "Lucide-ISC", "Tailwind-CSS-MIT", "Lodash-MIT", "D3-ISC", "Chart.js-MIT", "Papa-Parse-MIT"]
        return names.compactMap { name in
            guard let url = dir?.appending(path: name + ".txt"), let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return (name.replacingOccurrences(of: "-", with: " "), text)
        }
    }

    var body: some View {
        List {
            Section {
                Text("Redde renders diagrams with mermaid and math with KaTeX, runs the React components agents write with React, Sucrase, Tailwind CSS, Recharts, Lucide, Lodash, D3, Chart.js and Papa Parse, shows the agent's screen with noVNC, and draws its terminal with SwiftTerm over Apple's SwiftNIO SSH. All are used unmodified in function, under their licences below.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Simple Icons") {
                Text("The logos beside plugins and servers are Simple Icons (simpleicons.org), released under CC0 1.0. Each logo is a trademark of its owner, shown only to say which service a plugin or server is for; it doesn't mean the owner made or endorses Redde.")
                    .font(.footnote)
            }
            ForEach(licences, id: \.0) { name, text in
                Section(name) {
                    Text(text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
        .task { licences = Self.loadLicences() }
    }
}
