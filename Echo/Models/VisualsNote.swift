import Foundation

/// What the agent is told Redde draws in a reply (2026-12-11, item 2 of "what Claude draws that
/// Redde can't"): a chart or something to tap, as a ```jsx component (`ReactArtifact`) or an
/// ```html page (`WebLibraries`), drawn live in the chat. Without being told, no agent wrote one.
///
/// Over the Hermes API it is part of Redde's hint, with every turn
/// (`HermesSessionsTransport.clientHint`); to an ACP agent (Claude Code), part of what a chat
/// starts with (`AcpTransport.instructions`). The Dashboard takes neither, so it goes with a
/// message that asks for a chart or the like (`asks`), handed to the plugin or riding on the
/// message where Redde hides it (`TurnNotes`).
nonisolated enum VisualsNote {
    static let instruction = """
        To show a chart, a graph or something to tap and change (a calculator, a tracker, a quiz), \
        put it in your reply as a fenced code block and Redde draws it live in the chat. Either \
        ```jsx with a React component: export default, importing only from react, recharts, \
        lucide-react, lodash, d3, chart.js, papaparse and shadcn-style @/components/ui/*; Tailwind \
        classes work, and await window.storage.get(key) and window.storage.set(key, value) keep its \
        data on the device. Or ```html with a whole page starting <!doctype html>: Chart.js, D3, \
        Mermaid, React with Babel, Tailwind, lodash and Papa Parse load from their usual CDN \
        addresses. Nothing else from the web loads in them and they can't fetch, so put the data in \
        the code. Places on a map: a ```geojson block, drawn as a map with each place's pin (a \
        FeatureCollection of Points, [longitude, latitude], properties name and address; a Point may \
        have no geometry but an address); for a trip, "route": "driving" beside "features" makes its \
        points the stops in order, with the roads between them. A recipe: a ```recipe block of JSON \
        (title, servings, ingredients as lines with the amount first, steps in order with their times \
        and oven heat as written, source and url as found, or the page's schema.org Recipe), drawn as \
        a card the person scales and cooks from. Use one when it shows more than words would, then \
        say what it shows in a line or two.
        """

    /// On the message itself (the Dashboard takes no instructions).
    static let note = "\n\n[Redde: " + instruction + "]"

    /// A message loaded back from the server, without the note.
    static func strip(_ text: String) -> String {
        text.hasSuffix(note) ? String(text.dropLast(note.count)) : text
    }

    /// A message that asks for a chart, a graph or something to tap: "chart my spending", "plot
    /// how it changed", "make me a calculator". In English and the app's other languages' words
    /// for a chart.
    static func asks(_ text: String) -> Bool {
        text.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil
            || text.range(of: unspaced, options: .regularExpression) != nil
    }

    private static let words = #"\b(charts?|charting|charted|graphs?|graphing|graphed|plot(ted|ting)?\s+(it|this|that|them|these|those|the|my|a|an|how|out)\b|"#
        + #"plotted|plotting|visuali[sz](e|es|ed|ing|ation|ations)|visually|dashboards?|widgets?|interactive|calculator|tracker|"#
        + #"simulat(e|ion|or)|infographics?|histograms?|heat ?maps?|scatter ?plots?|over time|trends?|flash ?cards?|quiz|"#
        + #"gr[aá]fic[aoi]s?|graphiques?|diagramm[ae]?n?|diagram|grafiek(en)?|grafik|wykres(y)?|график\w*|диаграмм\w*)\b"#
    /// Scripts written without spaces between words: no word boundaries to go by.
    private static let unspaced = #"グラフ|チャート|图表|圖表|统计图|차트|그래프"#
}
