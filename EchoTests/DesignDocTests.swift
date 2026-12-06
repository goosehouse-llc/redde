import CoreGraphics
import Foundation
import ImageIO
import Testing
import WebKit
@testable import Echo

/// A design the agent makes, drawn in the chat a side at a time and kept as a picture or a PDF
/// (2026-11-30, the adventure ticket with the fish and squid on the back).
struct DesignDocTests {
    @Test func whichCodeBlocksAreDrawn() {
        #expect(DesignDoc.opensDrawn(language: "svg", code: #"<svg viewBox="0 0 4 4"></svg>"#) == true)
        #expect(DesignDoc.opensDrawn(language: "XML", code: #"<?xml version="1.0"?><svg/>"#) == true)
        #expect(DesignDoc.opensDrawn(language: "xml", code: "<plist/>") == nil, "XML that isn't a picture is code")
        #expect(DesignDoc.opensDrawn(language: "html", code: "<!DOCTYPE html><title>Ticket</title>") == true)
        #expect(DesignDoc.opensDrawn(language: "html", code: "<html lang=en><body>hi</body></html>") == true)
        #expect(DesignDoc.opensDrawn(language: "html", code: #"<button class="primary">Go</button>"#) == false, "a piece of a page opens as code")
        #expect(DesignDoc.opensDrawn(language: "swift", code: "let svg = \"<svg>\"") == nil)
        #expect(DesignDoc.opensDrawn(language: nil, code: "<svg/>") == nil)
    }

    @Test func anSVGIsDrawnInAPageOfItsOwn() {
        let page = DesignDoc.page(svg: """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
        <svg xmlns="http://www.w3.org/2000/svg" width="800" height="400"><rect width="800" height="400"/></svg>
        """)
        #expect(page.hasPrefix("<!doctype html>"))
        #expect(!page.contains("<?xml") && !page.contains("DTD SVG"))
        #expect(page.contains(#"<body><svg xmlns="http://www.w3.org/2000/svg" width="800""#))
        #expect(DesignDoc.page(language: "html", code: "<p>hi</p>").contains("<body><p>hi</p></body>"))
        // Only a viewBox: the width it says, not the whole reply's.
        #expect(DesignDoc.sized(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 120"><rect/></svg>"#)
                == #"<svg width="240" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 120"><rect/></svg>"#)
        #expect(DesignDoc.sized(#"<svg width="100%" viewBox="0 0 240 120"/>"#) == #"<svg width="100%" viewBox="0 0 240 120"/>"#)
        #expect(DesignDoc.sized(#"<SVG viewBox='-5 -5 99.5 40'>"#) == #"<svg width="100" viewBox='-5 -5 99.5 40'>"#)
        #expect(DesignDoc.page(language: "html", code: "<!doctype html><p>hi</p>") == "<!doctype html><p>hi</p>")
        #expect(DesignDoc.page(file: Data("<svg/>".utf8), filename: "a.SVG", mimeType: "text/plain").contains("<body><svg/>"))
    }

    @Test func pageFilesAreKnownByName() {
        #expect(DesignDoc.isDesignFile("ticket.HTML"))
        #expect(DesignDoc.isDesignFile("back.svg"))
        #expect(!DesignDoc.isDesignFile("ticket.png"))
        #expect(DesignDoc.side(of: "ticket-front.svg") == .front)
        #expect(DesignDoc.side(of: "Back.html") == .back)
        #expect(DesignDoc.side(of: "backyard.svg") == nil)
        #expect(DesignDoc.side(of: "frontier_map.html") == nil)
    }

    @Test func aFrontAndABackAreOneDesign() {
        let names = ["notes.html", "ticket-back.svg", "poster.svg", "ticket-front.svg"]
        #expect(DesignDoc.groups(names, name: { $0 }) == [["notes.html"], ["ticket-front.svg", "ticket-back.svg"], ["poster.svg"]])
        // Two designs, each with two sides: each front finds its own back.
        let two = ["card front.svg", "ticket front.svg", "ticket back.svg", "card back.svg"]
        #expect(DesignDoc.groups(two, name: { $0 }) == [["card front.svg", "card back.svg"], ["ticket front.svg", "ticket back.svg"]])
        // One front, one back, named apart: still the two sides of the one design.
        #expect(DesignDoc.groups(["front.svg", "squid-back.svg"], name: { $0 }) == [["front.svg", "squid-back.svg"]])
        // A front with no back is a page like any other.
        #expect(DesignDoc.groups(["front.svg", "a.svg"], name: { $0 }) == [["front.svg"], ["a.svg"]])
    }

    @Test func whatToCutOut() {
        #expect(DesignExport.bounds(#"{"x": 8.4, "y": 10, "width": 300.2, "height": 150}"#) == CGRect(x: 8, y: 10, width: 301, height: 150))
        #expect(DesignExport.bounds(#"{"x": -3, "y": 0, "width": 10, "height": 10}"#)?.minX == 0)
        #expect(DesignExport.bounds("null") == nil)
        #expect(DesignExport.bounds(nil) == nil)
    }
}

/// Drawn for real, off screen, as Save to Photos, Save as PDF and Print draw it.
@MainActor
struct DesignExportTests {
    /// A ticket written as the agent writes one: the front, then the back under it.
    private let ticket = """
    <!doctype html><html><head><style>
      body { margin: 16px; background: #f4f4f4; }
      .ticket { width: 600px; height: 240px; margin-bottom: 20px; }
      .ticket-front { background: rgb(220, 30, 30); }
      .ticket-back { background: rgb(20, 40, 210); }
    </style></head><body>
      <h1>Adventure Ticket</h1>
      <div class="ticket ticket-front"><p>ADMIT ONE</p></div>
      <div class="ticket ticket-back"><p>Fish and squid</p></div>
    </body></html>
    """

    /// A flip card: both faces in one place, the back turned away and hidden from behind.
    private let flipCard = """
    <!doctype html><html><head><style>
      body { margin: 0; }
      .card { position: relative; width: 300px; height: 200px; }
      .face { position: absolute; inset: 0; backface-visibility: hidden; -webkit-backface-visibility: hidden; }
      #front { background: rgb(20, 180, 40); }
      #back { background: rgb(240, 200, 0); transform: rotateY(180deg); }
    </style></head><body><div class="card"><div class="face" id="front"></div><div class="face" id="back"></div></div></body></html>
    """

    private func pixel(_ png: Data, at point: CGPoint) -> [Int] {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
        let x = Int(point.x * CGFloat(image.width)), y = Int(point.y * CGFloat(image.height))
        let i = y * image.width * 4 + x * 4
        return [Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])]
    }

    private func near(_ got: [Int], _ want: [Int]) -> Bool {
        got.count == 3 && zip(got, want).allSatisfy { abs($0 - $1) < 24 }
    }

    @Test func aTicketIsAPageASideCutOutOnItsOwn() async throws {
        let pdf = try await DesignExport.pdf([DesignDoc.page(file: Data(ticket.utf8), filename: "ticket.html", mimeType: "text/html")])
        let pictures = DesignExport.pictures(fromPDF: pdf)
        #expect(pictures.count == 2, "the front and the back")
        guard pictures.count == 2 else { return }
        #expect(near(pixel(pictures[0], at: CGPoint(x: 0.5, y: 0.5)), [220, 30, 30]), "the front")
        #expect(near(pixel(pictures[1], at: CGPoint(x: 0.5, y: 0.5)), [20, 40, 210]), "the back")
        // Cut to the side: the corners are the ticket, not the page around it.
        #expect(near(pixel(pictures[1], at: CGPoint(x: 0.02, y: 0.04)), [20, 40, 210]))
        let box = CGImageSourceCreateWithData(pictures[0] as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
        let width = box?[kCGImagePropertyPixelWidth] as? Int ?? 0, height = box?[kCGImagePropertyPixelHeight] as? Int ?? 0
        #expect(height > 0 && abs(Double(width) / Double(height) - 2.5) < 0.05, "600 by 240, as wide as the design and not the phone")
    }

    @Test func aFlipCardsBackFacesTheReader() async throws {
        let pictures = DesignExport.pictures(fromPDF: try await DesignExport.pdf([flipCard]))
        #expect(pictures.count == 2)
        guard pictures.count == 2 else { return }
        #expect(near(pixel(pictures[0], at: CGPoint(x: 0.5, y: 0.5)), [20, 180, 40]))
        #expect(near(pixel(pictures[1], at: CGPoint(x: 0.5, y: 0.5)), [240, 200, 0]), "turned to face the reader, not hidden")
    }

    @Test func aDesignWithOneSideIsOnePage() async throws {
        let svg = DesignDoc.page(svg: #"<svg xmlns="http://www.w3.org/2000/svg" width="300" height="100"><rect width="300" height="100" fill="rgb(0,128,128)"/></svg>"#)
        let pictures = DesignExport.pictures(fromPDF: try await DesignExport.pdf([svg, svg]))
        #expect(pictures.count == 2, "a page each")
        #expect(near(pixel(pictures[0], at: CGPoint(x: 0.5, y: 0.5)), [0, 128, 128]))
    }

    @Test func theChatShowsOneSideAtATime() async throws {
        let config = WKWebViewConfiguration()
        config.userContentController.addUserScript(WKUserScript(source: DesignDoc.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 360, height: 600), configuration: config)
        let loaded = Loaded()
        view.navigationDelegate = loaded
        // As the chat frames it: drawn for the reply's width.
        view.loadHTMLString(PageChrome.framed(ticket, prelude: ""), baseURL: nil)
        await loaded.wait()
        func js(_ script: String) async throws -> String {
            String(describing: try await view.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient) ?? "")
        }
        #expect(try await js("__reddeSides()") == "2")
        let zoom = Double(try await js("document.documentElement.style.zoom")) ?? 1
        #expect(abs(zoom - 360.0 / 616) < 0.01, "616 wide with its margin, in 360: shrunk to fit")
        _ = try await js("__reddeSide(1); 1")
        #expect(try await js("getComputedStyle(document.querySelector('.ticket-front')).display") == "none")
        #expect(try await js("getComputedStyle(document.querySelector('.ticket-back')).display") == "block")
        _ = try await js("__reddeSide(-1); 1")
        #expect(try await js("getComputedStyle(document.querySelector('.ticket-front')).display") == "block", "as written again")
        // The page's own world can't reach the app's.
        #expect(String(describing: try await view.evaluateJavaScript("typeof window.__reddeSide") ?? "") == "undefined")
    }

    private final class Loaded: NSObject, WKNavigationDelegate {
        private var done = false
        private var waiting: CheckedContinuation<Void, Never>?
        func wait() async { if !done { await withCheckedContinuation { waiting = $0 } } }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done = true; waiting?.resume(); waiting = nil }
    }
}
