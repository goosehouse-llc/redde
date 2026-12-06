import Foundation
import UniformTypeIdentifiers

/// A zip someone attaches (a design's files, a website, a folder sent as one) is taken apart on
/// the device: its pictures go to the agent as pictures and its pages, styles and other text as
/// text, so the agent sees what is in it on every connection, without unzipping anything. A
/// design zip sent whole reached the Hermes API as nothing it could send, and the Dashboard as a
/// file the agent had to think to unzip (2026-11-30: "an adventure admissions ticket like this").
nonisolated extension Attachment {
    /// What a picked file came to.
    struct Unpacked: Sendable {
        var attachments: [Attachment] = []
        /// The zip's name, when it was one that was taken apart.
        var zip: String?
        /// Files in it that weren't attached, as the zip names them.
        var left: [String] = []

        /// Said under the composer when something was left out.
        var note: String? {
            guard let zip, !left.isEmpty else { return nil }
            let names = left.map { ($0 as NSString).lastPathComponent }
            guard names.count > 3 else {
                let list = ListFormatter.localizedString(byJoining: names)
                return String(localized: "Left out of \(zip): \(list)", comment: "Under the composer: files in an attached zip that weren't attached (fonts, videos, too many). The list is file names")
            }
            let list = names.prefix(2).joined(separator: ", ")
            return String(localized: "Left out of \(zip): \(list) and \(names.count - 2) more", comment: "Under the composer: files in an attached zip that weren't attached (fonts, videos, too many). The list is two file names")
        }
    }

    /// At most this many files are taken out of one zip.
    static let maxFromZip = 12
    /// A zip this big is read straight off the disk, never into memory whole.
    static let maxZipBytes = 200 * 1_048_576
    /// A picture's bytes before it is made small, and a text file's (a page, a stylesheet): text
    /// goes into the prompt as it is on connections that take no files.
    static let maxPictureInZip = 30 * 1_048_576
    static let maxTextInZip = 512 * 1024

    static func isZip(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "zip" || (UTType(filenameExtension: url.pathExtension)?.conforms(to: .zip) ?? false)
    }

    /// A picked file as attachments: a zip's files taken out of it, or the file itself. A zip
    /// that can't be read, or holds nothing that can be sent, is attached whole as before.
    static func files(url: URL) throws -> Unpacked {
        guard isZip(url) else { return Unpacked(attachments: [try file(url: url)]) }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxZipBytes,
           let data = try? Data(contentsOf: url, options: .alwaysMapped),
           let unpacked = try? unpacked(zip: data, named: url.lastPathComponent), !unpacked.attachments.isEmpty {
            return unpacked
        }
        return Unpacked(attachments: [try file(url: url)])
    }

    /// What can be sent out of a zip's bytes: pages and text first (what the agent reads to
    /// rebuild a design), then pictures, then PDFs, up to `maxFromZip`.
    static func unpacked(zip data: Data, named name: String) throws -> Unpacked {
        let zip = try Zip(data)
        var out = Unpacked(zip: name)
        let files = zip.entries.filter { !isJunk($0.name) }
            .sorted { a, b in
                let ra = rank(a.name), rb = rank(b.name)
                return ra != rb ? ra < rb : a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        var names = Set<String>()
        for entry in files {
            guard out.attachments.count < maxFromZip, !entry.encrypted, entry.size > 0,
                  var made = try? attachment(entry, in: zip) else {
                out.left.append(entry.name)
                continue
            }
            made.filename = unique(entry.name, made.filename, taken: &names)
            out.attachments.append(made)
        }
        return out
    }

    /// Folders, the Finder's and Windows' leftovers, and hidden files.
    static func isJunk(_ path: String) -> Bool {
        if path.hasSuffix("/") || path.hasPrefix("__MACOSX/") { return true }
        let parts = path.split(separator: "/")
        if parts.contains(where: { $0.hasPrefix(".") }) { return true }
        return ["thumbs.db", "desktop.ini"].contains(parts.last?.lowercased() ?? "")
    }

    /// Text the agent reads whatever the connection: a page and its parts, data, notes. An SVG is
    /// a picture written as text, which the agent can read and copy where a drawing of it couldn't.
    private static let textExts: Set<String> = ["html", "htm", "xhtml", "css", "scss", "sass", "less", "js", "mjs", "cjs", "ts",
                                                "tsx", "jsx", "json", "svg", "md", "markdown", "txt", "csv", "tsv", "xml", "yaml",
                                                "yml", "toml", "ini", "py", "swift", "sh", "rb", "go", "rs", "java", "kt", "c", "h",
                                                "cpp", "m", "php", "sql", "log", "rtf"]
    private static let pictureExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff"]

    /// Which come first: pages, other text, pictures, PDFs, and the rest (left out).
    private static func rank(_ path: String) -> Int {
        let ext = (path as NSString).pathExtension.lowercased()
        if ["html", "htm", "xhtml"].contains(ext) { return 0 }
        if textExts.contains(ext) { return 1 }
        if pictureExts.contains(ext) { return 2 }
        if ext == "pdf" { return 3 }
        return 4
    }

    private static func attachment(_ entry: Zip.Entry, in zip: Zip) throws -> Attachment? {
        let name = (entry.name as NSString).lastPathComponent
        let ext = (name as NSString).pathExtension.lowercased()
        if pictureExts.contains(ext) {
            return image(data: try zip.contents(of: entry, limit: maxPictureInZip), filename: name)
        }
        if textExts.contains(ext) {
            let data = try zip.contents(of: entry, limit: maxTextInZip)
            guard String(data: data, encoding: .utf8) != nil else { return nil }
            let mime = ext == "svg" ? "image/svg+xml" : UTType(filenameExtension: ext)?.preferredMIMEType ?? "text/plain"
            return Attachment(kind: .text, filename: name, mimeType: mime, data: data)
        }
        if ext == "pdf" {
            return Attachment(kind: .pdf, filename: name, mimeType: "application/pdf", data: try zip.contents(of: entry, limit: maxFileBytes))
        }
        return nil
    }

    /// Two files of one name in different folders (`front/art.png`, `back/art.png`) keep their
    /// folder in the name, so neither is taken for the other.
    private static func unique(_ path: String, _ filename: String, taken: inout Set<String>) -> String {
        var name = filename
        if taken.contains(name.lowercased()) {
            let folders = path.split(separator: "/").dropLast().suffix(2).joined(separator: "-")
            name = folders.isEmpty ? name : "\(folders)-\(name)"
            var n = 2
            let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
            while taken.contains(name.lowercased()) {
                name = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"
                n += 1
            }
        }
        taken.insert(name.lowercased())
        return name
    }
}
