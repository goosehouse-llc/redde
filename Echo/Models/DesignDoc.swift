import Foundation

/// A design the agent makes, an HTML page or an SVG picture, as the chat shows it: drawn, not as
/// code, a side at a time when it has a front and a back, and kept as a picture, a PDF or on
/// paper (2026-11-30: an adventure admissions ticket "with the fish and squid on the back").
nonisolated enum DesignDoc {
    /// Files the agent names that are shown drawn in its reply, like a `::preview` page.
    static let fileExts: Set<String> = ["html", "htm", "xhtml", "svg"]

    static func isDesignFile(_ filename: String) -> Bool {
        fileExts.contains((filename as NSString).pathExtension.lowercased())
    }

    static func isSVG(filename: String, mimeType: String = "") -> Bool {
        mimeType == "image/svg+xml" || (filename as NSString).pathExtension.lowercased() == "svg"
    }

    /// How a code block in a reply opens: drawn (an SVG, a whole page), as code with a button to
    /// draw it (a piece of a page, which is more often an answer about code than a design), or nil
    /// for code that isn't a design at all.
    static func opensDrawn(language: String?, code: String) -> Bool? {
        switch language?.lowercased() {
        case "svg": return code.range(of: "<svg", options: .caseInsensitive) != nil ? true : nil
        case "xml": return code.range(of: "<svg", options: .caseInsensitive) != nil ? true : nil
        case "html", "htm", "xhtml": return isWholePage(code)
        case let language? where ReactArtifact.languages.contains(language): return ReactArtifact.isDrawable(language: language, code: code) ? true : nil
        default: return nil
        }
    }

    static func isWholePage(_ html: String) -> Bool {
        html.range(of: #"<!doctype\s+html|<html[\s>]|<body[\s>]"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The page an SVG is drawn in: as wide as the reply at most, keeping its shape. The XML
    /// prologue and doctype go; inside HTML they are only noise.
    static func page(svg: String) -> String {
        var drawing = svg
        for pattern in [#"<\?xml[^>]*\?>"#, #"<!DOCTYPE[^>\[]*(\[[^\]]*\])?\s*>"#] {
            if let range = drawing.range(of: pattern, options: [.regularExpression, .caseInsensitive]) { drawing.removeSubrange(range) }
        }
        drawing = sized(drawing)
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html,body{margin:0}svg{display:block;max-width:100%;height:auto}</style></head><body>\(drawing.trimmingCharacters(in: .whitespacesAndNewlines))</body></html>
        """
    }

    /// A drawing that gives only its `viewBox` fills whatever holds it: a small badge was drawn
    /// across the whole reply. It is given the width its `viewBox` says, and shrinks from there.
    static func sized(_ svg: String) -> String {
        guard let tag = svg.range(of: #"<svg\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) else { return svg }
        let open = String(svg[tag])
        guard open.range(of: #"\swidth\s*="#, options: [.regularExpression, .caseInsensitive]) == nil,
              let box = open.firstMatch(of: /(?i)viewBox\s*=\s*["']\s*[-\d.]+[\s,]+[-\d.]+[\s,]+([\d.]+)[\s,]+[\d.]+\s*["']/),
              let width = Double(box.output.1), width > 0 else { return svg }
        let sized = open.replacingOccurrences(of: #"^<svg"#, with: "<svg width=\"\(Int(width.rounded()))\"", options: [.regularExpression, .caseInsensitive])
        return svg.replacingCharacters(in: tag, with: sized)
    }

    /// A piece of a page, made a page.
    static func page(fragment: String) -> String {
        "<!doctype html><html><head><meta charset=\"utf-8\"></head><body>\(fragment)</body></html>"
    }

    /// What a code block draws. A page's charts and the like, loaded from a CDN, come from the
    /// app (`WebLibraries`): it is sealed, and from the web they'd never load.
    static func page(language: String?, code: String) -> String {
        if ["svg", "xml"].contains(language?.lowercased() ?? "") { return page(svg: code) }
        if ReactArtifact.languages.contains(language?.lowercased() ?? "") { return ReactArtifact.page(code: code) }
        return WebLibraries.local(isWholePage(code) ? code : page(fragment: code))
    }

    /// What a page file draws.
    static func page(file data: Data, filename: String, mimeType: String) -> String {
        let text = String(decoding: data, as: UTF8.self)
        return isSVG(filename: filename, mimeType: mimeType) ? page(svg: text) : text
    }

    /// A code block reaches nothing outside itself: no pictures, fonts or scripts from the web.
    /// It is whatever a reply happened to hold (a page quoted from a website, say), and a picture
    /// loaded from a web address tells that site the chat was opened. A page the agent wrote to a
    /// file is its own, and loads what it names, as `::preview` pages do. The libraries in the
    /// app (`redde-web:`, `Web/artifacts`: React, charts, icons) it may load: they're on the phone,
    /// and stand in for the same ones from a CDN (`WebLibraries`).
    static let sealed = #"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data: blob:; media-src data: blob:; font-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline' redde-web:">"#

    // MARK: Front and back

    enum Side: Equatable { case front, back }

    /// The side a file's name says it is (`ticket-front.svg`, `Back.html`), if it says.
    static func side(of filename: String) -> Side? {
        let stem = (filename as NSString).deletingPathExtension.lowercased()
        let words = stem.split(whereSeparator: { !$0.isLetter })
        if words.contains("front") { return .front }
        if words.contains("back") { return .back }
        return nil
    }

    /// A reply's pages as they are shown: a front and a back of one design (`ticket-front.svg`,
    /// `ticket-back.svg`) as one, the front first; every other page on its own, in order.
    static func groups<Page>(_ pages: [Page], name: (Page) -> String) -> [[Page]] {
        func base(_ page: Page) -> String {
            let stem = (name(page) as NSString).deletingPathExtension.lowercased()
            return stem.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { $0 != "front" && $0 != "back" }.joined(separator: " ")
        }
        var groups: [[Page]] = []
        var used = Set<Int>()
        for (i, page) in pages.enumerated() where !used.contains(i) {
            guard let side = side(of: name(page)) else { groups.append([page]); continue }
            let other: Side = side == .front ? .back : .front
            let candidates = pages.indices.filter { !used.contains($0) && $0 != i && self.side(of: name(pages[$0])) == other }
            guard let j = candidates.first(where: { base(pages[$0]) == base(page) }) ?? (candidates.count == 1 ? candidates[0] : nil) else {
                groups.append([page]); used.insert(i); continue
            }
            used.formUnion([i, j])
            groups.append(side == .front ? [page, pages[j]] : [pages[j], page])
        }
        return groups
    }

    /// In the app's own world beside the page (out of the page's reach): finds a design's front
    /// and back (an element whose id, class or `data-side` says `front`, and another `back`, as a
    /// flip card or a ticket is written), shows one of them at a time when asked, and shrinks a
    /// page wider than the reply to fit (to half, then it scrolls sideways).
    ///
    /// - `__reddeSides()`: how many sides there are (2, or 0).
    /// - `__reddeSide(i)`: show that side alone (-1: as written). A face turned away (a flip
    ///   card's back, rotated and hidden from behind) is turned to face the reader.
    /// - `__reddeBounds()`: what to cut out for a picture or a PDF: the side shown, or all of it.
    /// - `__reddeFit()`: fit the width again, after the reply is drawn wider or narrower.
    static let script = """
    (function(){
      var found = null, shown = -1, stacked = true, started = false;
      function words(el) {
        return ((el.id || '') + ' ' + (el.getAttribute('class') || '') + ' ' + (el.getAttribute('data-side') || '')).toLowerCase();
      }
      function has(el, w) { return new RegExp('(^|[^a-z])' + w + '($|[^a-z])').test(words(el)); }
      function find() {
        if (!document.body) return null;
        var all = document.body.querySelectorAll('[id],[class],[data-side]'), front = null, back = null;
        for (var i = 0; i < all.length && !(front && back); i++) {
          if (!front && has(all[i], 'front')) front = all[i];
          else if (!back && has(all[i], 'back')) back = all[i];
        }
        if (!front || !back || front.contains(back) || back.contains(front)) return null;
        var a = front.getBoundingClientRect();
        if (a.width < 24 || a.height < 24) return null;
        return [front, back];
      }
      function fit() {
        var root = document.documentElement;
        root.style.zoom = '';
        var w = root.scrollWidth, room = window.innerWidth;
        if (room > 0 && w > room + 1) root.style.zoom = String(Math.max(0.5, room / w));
      }
      function measure() { if (window.__reddeMeasure) window.__reddeMeasure(); }
      function restore(el) {
        if (el.__reddeStyle === undefined) el.__reddeStyle = el.getAttribute('style');
        if (el.__reddeStyle === null) el.removeAttribute('style'); else el.setAttribute('style', el.__reddeStyle);
      }
      function start() {
        if (started) return;
        started = true;
        found = find();
        if (found) {
          var a = found[0].getBoundingClientRect(), b = found[1].getBoundingClientRect();
          var x = Math.max(0, Math.min(a.right, b.right) - Math.max(a.left, b.left));
          var y = Math.max(0, Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top));
          stacked = !(x * y > 0.5 * a.width * a.height);
        }
        var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.pageSides;
        if (h) h.postMessage(found ? 2 : 0);
        fit(); measure();
      }
      window.__reddeSides = function () { start(); return found ? 2 : 0; };
      window.__reddeSide = function (i) {
        start();
        if (!found) return;
        shown = i;
        found.forEach(function (el, k) {
          restore(el);
          if (i >= 0 && k !== i) { el.style.setProperty('display', 'none', 'important'); return; }
          if (i >= 0 && !stacked) {
            el.style.setProperty('transform', 'none', 'important');
            el.style.setProperty('backface-visibility', 'visible', 'important');
            el.style.setProperty('-webkit-backface-visibility', 'visible', 'important');
          }
        });
        fit(); measure();
      };
      window.__reddeBounds = function () {
        var rects = [];
        if (found && shown >= 0) rects = [found[shown].getBoundingClientRect()];
        else if (document.body) for (var i = 0; i < document.body.children.length; i++) {
          var r = document.body.children[i].getBoundingClientRect();
          if (r.width > 0 && r.height > 0) rects.push(r);
        }
        if (!rects.length) return null;
        var L = Infinity, T = Infinity, R = -Infinity, B = -Infinity;
        rects.forEach(function (r) { L = Math.min(L, r.left); T = Math.min(T, r.top); R = Math.max(R, r.right); B = Math.max(B, r.bottom); });
        return { x: L + scrollX, y: T + scrollY, width: R - L, height: B - T };
      };
      window.__reddeFit = function () { fit(); measure(); };
      if (document.readyState === 'complete') start(); else addEventListener('load', start);
    })();
    """
}
