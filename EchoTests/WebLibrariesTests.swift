import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
@testable import Echo

/// A page in a reply that loads its chart library from a CDN gets the app's copy, since a sealed
/// page reaches nothing on the web (`WebLibraries`, 2026-12-11).
struct WebLibrariesTests {
    private func src(_ file: String) -> String { "<script src=\"\(WebAssets.base)\(file)\"></script>" }

    @Test func theCDNsAgentsLoadFromAreRead() {
        let cases: [(String, String)] = [
            ("https://cdn.jsdelivr.net/npm/chart.js", "chart.js"),
            ("https://cdn.jsdelivr.net/npm/chart.js@4.4.1/dist/chart.umd.min.js", "chart.js"),
            ("https://unpkg.com/react@18/umd/react.production.min.js", "react"),
            ("//unpkg.com/react-dom@18/umd/react-dom.development.js", "react-dom"),
            ("https://unpkg.com/@babel/standalone/babel.min.js", "@babel/standalone"),
            ("https://cdnjs.cloudflare.com/ajax/libs/Chart.js/4.4.0/chart.umd.min.js", "Chart.js"),
            ("https://cdnjs.cloudflare.com/ajax/libs/d3/7.8.5/d3.min.js", "d3"),
            ("https://d3js.org/d3.v7.min.js", "d3"),
            ("https://cdn.jsdelivr.net/npm/d3@7/+esm", "d3"),
            ("https://esm.sh/v135/lodash-es@4?bundle", "lodash-es"),
            ("https://cdn.tailwindcss.com", "tailwindcss"),
            ("https://cdn.jsdelivr.net/npm/@tailwindcss/browser@4", "@tailwindcss/browser"),
        ]
        for (address, name) in cases {
            #expect(WebLibraries.package(of: address)?.name == name, "\(address)")
            #expect(WebLibraries.library(for: address) != nil, "\(address) is one the app has")
        }
        #expect(WebLibraries.package(of: "https://example.com/chart.js") == nil, "not a CDN")
        #expect(WebLibraries.library(for: "https://cdn.jsdelivr.net/npm/three@0.160/build/three.module.js") == nil, "not one the app has")
        #expect(WebLibraries.library(for: "https://cdn.jsdelivr.net/npm/chartjs-plugin-datalabels") == nil, "a plugin isn't Chart.js")
        #expect(WebLibraries.library(for: "d3-sankey") == nil, "not in D3's own bundle")
        #expect(WebLibraries.library(for: "d3-scale") == WebLibraries.d3)
        #expect(WebLibraries.library(for: "chart.js/auto") == WebLibraries.chartJS, "a bare import")
        #expect(WebLibraries.library(for: "./chart.js") == nil, "a file of the page's own")
    }

    @Test func aChartFromACDNComesFromTheApp() {
        let page = """
        <!doctype html><html><head>
        <script src="https://cdn.jsdelivr.net/npm/chart.js@4" integrity="sha384-x" crossorigin="anonymous"></script>
        <script src="https://cdn.example.org/thing.js"></script>
        </head><body><canvas id="c"></canvas><script>new Chart(document.getElementById('c'), {});</script></body></html>
        """
        let local = WebLibraries.local(page)
        #expect(local.contains(src("artifacts/chart.umd.min.js") + src("artifacts/page-charts.js")))
        #expect(!local.contains("cdn.jsdelivr.net"), "and not the CDN's, with its integrity hash")
        #expect(local.contains("<script src=\"https://cdn.example.org/thing.js\"></script>"), "anything else stays as written")
        #expect(local.contains("<script>new Chart(document.getElementById('c'), {});</script>"))
        #expect(WebLibraries.local("<p>No scripts</p>") == "<p>No scripts</p>")
    }

    @Test func reactIsLoadedOnceWhicheverAsksFirst() {
        let page = """
        <script crossorigin src="https://unpkg.com/react-dom@18/umd/react-dom.production.min.js"></script>
        <script crossorigin src="https://unpkg.com/react@18/umd/react.production.min.js"></script>
        <script src="https://unpkg.com/@babel/standalone/babel.min.js"></script>
        <script type="text/babel">ReactDOM.createRoot(document.getElementById('root')).render(<p>Hi</p>);</script>
        """
        let local = WebLibraries.local(page)
        let react = src("artifacts/react.production.min.js")
        #expect(local.components(separatedBy: react).count == 2, "React once: twice, hooks break")
        #expect(local.range(of: react)!.lowerBound < local.range(of: src("artifacts/react-dom.production.min.js"))!.lowerBound, "React before ReactDOM")
        #expect(local.contains(src("artifacts/sucrase.min.js") + src("artifacts/babel.js")))
        #expect(local.contains("<script type=\"text/babel\">"), "Babel's scripts stay for babel.js to run")
    }

    @Test func aModulesImportsReadWhatTheCopySet() {
        let page = """
        <script type="importmap">{"imports": {"chart": "https://cdn.jsdelivr.net/npm/chart.js@4/auto/+esm"}}</script>
        <script type="module">
        import * as d3 from "https://cdn.jsdelivr.net/npm/d3@7/+esm";
        import Chart from 'chart';
        import { debounce, throttle as slow } from "https://esm.sh/lodash-es";
        import { OrbitControls } from "https://unpkg.com/three/examples/jsm/controls/OrbitControls.js";
        d3.select('#x');
        </script>
        """
        let local = WebLibraries.local(page)
        #expect(local.contains("const d3 = window.d3;"))
        #expect(local.contains("const Chart = window.Chart;"), "through the import map, the default")
        #expect(local.contains("const { debounce, throttle: slow } = window._;"))
        #expect(local.contains(#"import { OrbitControls } from "https://unpkg.com/three/examples/jsm/controls/OrbitControls.js";"#), "one the app hasn't stays")
        #expect(local.contains(src("artifacts/d3.min.js")) && local.contains(src("artifacts/chart.umd.min.js")) && local.contains(src("artifacts/lodash.min.js")))
        #expect(local.range(of: src("artifacts/d3.min.js"))!.lowerBound < local.range(of: "<script type=\"module\">")!.lowerBound, "loaded before the module runs")
    }

    @Test func tailwindAsAStylesheetIsTailwind() {
        let local = WebLibraries.local(#"<link href="https://cdnjs.cloudflare.com/ajax/libs/tailwindcss/2.2.19/tailwind.min.css" rel="stylesheet"><link rel="icon" href="x.png">"#)
        #expect(local.contains(src("artifacts/tailwind.min.js")))
        #expect(local.contains("window.tailwind = window.tailwind || {};"), "a page that sets tailwind.config after it doesn't stop there")
        #expect(local.contains(#"<link rel="icon" href="x.png">"#))
    }

    @Test func everyFileItLoadsIsInTheApp() throws {
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Echo/Resources/Web")
        let names = ["react", "react-dom", "chart.js", "d3", "lodash", "papaparse", "recharts", "lucide-react", "mermaid", "tailwindcss", "@babel/standalone"]
        for name in names {
            let library = try #require(WebLibraries.library(named: name))
            for file in library.files {
                #expect(FileManager.default.fileExists(atPath: web.appending(path: file).path), "\(name): \(file)")
            }
        }
    }

    @Test func aCodeBlocksPageIsTheOneThatGetsThem() {
        let page = DesignDoc.page(language: "html", code: "<!doctype html><html><body><script src=\"https://d3js.org/d3.v7.min.js\"></script></body></html>")
        #expect(page.contains(src("artifacts/d3.min.js")))
        let piece = DesignDoc.page(language: "html", code: "<div id=\"x\"></div><script src=\"https://cdn.jsdelivr.net/npm/chart.js\"></script>")
        #expect(piece.contains(src("artifacts/chart.umd.min.js")), "a piece of a page, drawn, too")
    }
}

/// The agent is told what Redde draws (`VisualsNote`): over the Hermes API with every turn, to an
/// ACP agent at a chat's start, and on the Dashboard with a message that asks for a chart.
struct VisualsNoteTests {
    @Test func aMessageAskingForAChartIsSeen() {
        for said in ["Chart my spending this month", "can you graph that?", "plot how my weight changed", "Make me a tip calculator",
                     "show the trend over time", "visualize these numbers", "Haz un gráfico de mis gastos", "Erstelle ein Diagramm",
                     "un graphique des ventes", "покажи график", "売上のグラフを作って", "做一个图表"] {
            #expect(VisualsNote.asks(said), "\(said)")
        }
        for said in ["What's the plot of Dune?", "Tell me a joke", "Set a timer for 5 minutes", "Where's the nearest coffee?"] {
            #expect(!VisualsNote.asks(said), "\(said)")
        }
    }

    @Test func theDashboardHearsItWithTheMessageThatAsks() {
        var request = TurnRequest(userText: "Chart my steps this week", history: [], sessionID: nil, model: nil, instructions: nil)
        request.units = nil
        #expect(TurnNotes.riding(request) == VisualsNote.note)
        #expect(ReplyLanguage.stripNote("Chart my steps this week" + TurnNotes.riding(request)) == "Chart my steps this week", "Redde hides it")
        request.replyLanguage = "nl"
        request.answeringCall = "Hi, it's Sol"
        #expect(ReplyLanguage.stripNote("Chart my steps" + TurnNotes.riding(request)) == "Chart my steps", "among the others, every one comes off")
        request.brief = true
        #expect(!TurnNotes.riding(request).contains(VisualsNote.note), "not in the car, where nothing is looked at")
        request.brief = false
        request.userText = "Tell me a joke"
        #expect(!TurnNotes.riding(request).contains(VisualsNote.note), "not with every message")
        #expect(TurnNotes.preview("Chart my steps" + VisualsNote.note) == "Chart my steps", "nor in a chat's first line")
    }

    @Test func theAPIAndAnACPAgentAreTold() {
        #expect(HermesSessionsTransport.clientHint.contains(VisualsNote.instruction))
        #expect(HermesSessionsTransport.clientHint.contains("::preview{file=") && HermesSessionsTransport.clientHint.contains("data-hermes-send"))
        let request = TurnRequest(userText: "Hi", history: [], sessionID: nil, model: nil, instructions: nil)
        #expect(AcpTransport.instructions(request)?.contains(VisualsNote.instruction) == true)
    }
}

/// A Chart.js page saved as a picture or PDF: drawn off screen, where there are no animation
/// frames, it was saved blank (`DesignExport.frames`).
@MainActor
struct ChartExportTests {
    @Test func aChartJSChartIsDrawnBeforeItIsSaved() async throws {
        let code = """
        <!doctype html><html><body>
        <canvas id="c" width="360" height="200"></canvas>
        <script src="https://cdn.jsdelivr.net/npm/chart.js"></script>
        <script>
        new Chart(document.getElementById('c'), { type: 'bar',
          data: { labels: ['Mon', 'Tue', 'Wed'], datasets: [{ label: 'Steps', data: [6, 8, 5], backgroundColor: '#ff0000' }] },
          options: { responsive: false, plugins: { legend: { display: false } } } });
        </script></body></html>
        """
        let html = DesignPageView.html(DesignDoc.page(language: "html", code: code), theme: Theme.standard.resolved(with: nil), dark: false, sealed: true)
        let pdf = try await DesignExport.pdf([html])
        let picture = try #require(DesignExport.pictures(fromPDF: pdf).first)
        #expect(Self.redPixels(picture) > 500, "the bars were drawn in the saved picture")
    }

    /// Mermaid as its own docs load it, a module from jsDelivr: drawn from the app's copy.
    @Test func aMermaidModuleIsDrawnBeforeItIsSaved() async throws {
        let code = """
        <!doctype html><html><body>
        <pre class="mermaid">
        flowchart LR
          Plan --> Finish
        </pre>
        <script type="module">
        import mermaid from 'https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs';
        mermaid.initialize({ startOnLoad: true });
        </script></body></html>
        """
        let html = DesignPageView.html(DesignDoc.page(language: "html", code: code), theme: Theme.standard.resolved(with: nil), dark: false, sealed: true)
        let pdf = try await DesignExport.pdf([html])
        let text = PDFDocument(data: pdf).flatMap(\.string) ?? ""
        #expect(text.contains("Finish") && !text.contains("-->"), "drawn as a diagram, not left as its text: \(text)")
    }

    /// How many of a PNG's pixels are the bars' red.
    static func redPixels(_ png: Data) -> Int {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data else { return 0 }
        let bytes = data.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        var count = 0
        for i in stride(from: 0, to: image.width * image.height * 4, by: 4) where bytes[i] > 200 && bytes[i + 1] < 60 && bytes[i + 2] < 60 {
            count += 1
        }
        return count
    }
}
