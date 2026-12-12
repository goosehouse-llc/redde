import SwiftUI

/// A ```geojson block in a reply (`GeoJSONMap`), drawn as a map card, with Source to read it as
/// code again (2026-12-11: maps from any agent, Claude Code too, as GitHub draws these blocks).
struct GeoMapBlock: View {
    let map: ReplyCard.Map
    let code: String
    @State private var showSource = false

    var body: some View {
        if showSource {
            CodeBlock(language: "geojson", code: code, accessory: AnyView(
                Button(String(localized: "Map", comment: "A map drawn from a GeoJSON block in a reply: the button that shows it again after its source")) { showSource = false }
                    .chatFont(.caption2).buttonStyle(.plain).foregroundStyle(.secondary)))
        } else {
            VStack(alignment: .trailing, spacing: 2) {
                MapCard(card: map)
                    .cardInk()
                Button(String(localized: "Source", comment: "Button: shows a diagram's text")) { showSource = true }
                    .chatFont(.caption2).buttonStyle(.plain).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).frame(minHeight: 28)
            }
            .frame(maxWidth: 520, alignment: .leading)
        }
    }
}
