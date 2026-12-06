import Compression
import Foundation
import Testing
import UIKit
@testable import Echo

/// A zip someone attaches is taken apart on the phone: pictures as pictures, pages and other text
/// as text, so the agent sees a design's files on every connection (2026-11-30, the adventure ticket).
struct ZipAttachmentsTests {
    private func picture(_ color: UIColor) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20), format: format).pngData { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
    }

    @Test func aDesignComesApartIntoPagesTextAndPictures() throws {
        let zip = zipFile([
            ("Ticket/img/front.png", picture(.red), true, false),
            ("Ticket/index.html", Data("<!doctype html><div class=front></div><div class=back></div>".utf8), true, false),
            ("Ticket/css/style.css", Data(".front { color: gold }".utf8), false, false),
            ("Ticket/img/back.png", picture(.blue), false, false),
            ("Ticket/fonts/Pixel.woff2", Data(repeating: 7, count: 300), false, false),
            ("__MACOSX/Ticket/._index.html", Data("x".utf8), false, false),
            ("Ticket/.DS_Store", Data("x".utf8), false, false),
            ("Ticket/img/", Data(), false, false),
        ])
        let unpacked = try Attachment.unpacked(zip: zip, named: "Ticket.zip")
        #expect(unpacked.attachments.map(\.filename) == ["index.html", "style.css", "back.jpg", "front.jpg"])
        #expect(unpacked.attachments.map(\.kind) == [.text, .text, .image, .image])
        #expect(unpacked.attachments[0].mimeType == "text/html")
        #expect(unpacked.attachments[0].inlineText?.hasPrefix("<!doctype html>") == true, "a page goes into the prompt where files can't")
        #expect(unpacked.attachments[2].mimeType == "image/jpeg")
        #expect(unpacked.left == ["Ticket/fonts/Pixel.woff2"], "the Finder's leftovers and folders aren't even mentioned")
        #expect(unpacked.note == "Left out of Ticket.zip: Pixel.woff2")
    }

    @Test func anSVGIsReadAsTextAndNamesStayApart() throws {
        let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><circle r="4"/></svg>"#.utf8)
        let zip = zipFile([("front/art.svg", svg, true, false), ("back/art.svg", svg, false, false), ("notes.txt", Data([0xFF, 0xFE, 0x00, 0xD8]), false, false)])
        let unpacked = try Attachment.unpacked(zip: zip, named: "Art.zip")
        #expect(unpacked.attachments.map(\.filename) == ["art.svg", "front-art.svg"])
        #expect(unpacked.attachments.allSatisfy { $0.kind == .text && $0.mimeType == "image/svg+xml" })
        #expect(unpacked.left == ["notes.txt"], "text that isn't text")
    }

    @Test func aBigZipGivesTheFirstTwelveAndSaysTheRest() throws {
        let zip = zipFile((1 ... 16).map { ("part\($0).md", Data("# Part \($0)".utf8), false, false) })
        let unpacked = try Attachment.unpacked(zip: zip, named: "Notes.zip")
        #expect(unpacked.attachments.count == Attachment.maxFromZip)
        #expect(unpacked.attachments.first?.filename == "part1.md", "in the order a person reads them: part2 before part10")
        #expect(unpacked.attachments.map(\.filename).contains("part9.md"))
        #expect(unpacked.left == ["part13.md", "part14.md", "part15.md", "part16.md"])
        #expect(unpacked.note == "Left out of Notes.zip: part13.md, part14.md and 2 more")
    }

    @Test func aLockedFileIsLeftOut() throws {
        let zip = zipFile([("secret.txt", Data("hi".utf8), false, true), ("open.txt", Data("hello".utf8), false, false)])
        let unpacked = try Attachment.unpacked(zip: zip, named: "Mixed.zip")
        #expect(unpacked.attachments.map(\.filename) == ["open.txt"])
        #expect(unpacked.left == ["secret.txt"])
    }

    @Test func whatCantBeTakenApartIsAttachedWholeAsBefore() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "zip-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let plain = folder.appending(path: "plan.md")
        try Data("# Plan".utf8).write(to: plain)
        let one = try Attachment.files(url: plain)
        #expect(one.attachments.map(\.filename) == ["plan.md"])
        #expect(one.zip == nil && one.note == nil)

        let broken = folder.appending(path: "broken.zip")
        try Data("PK not really a zip".utf8).write(to: broken)
        #expect(try Attachment.files(url: broken).attachments.map(\.filename) == ["broken.zip"])

        let fonts = folder.appending(path: "fonts.zip")
        try zipFile([("a.woff2", Data(repeating: 1, count: 50), false, false)]).write(to: fonts)
        let whole = try Attachment.files(url: fonts)
        #expect(whole.attachments.map(\.filename) == ["fonts.zip"], "nothing in it to send: the zip, as before")
        #expect(whole.note == nil)

        let design = folder.appending(path: "Design.zip")
        try zipFile([("index.html", Data("<p>hi</p>".utf8), true, false)]).write(to: design)
        #expect(try Attachment.files(url: design).attachments.map(\.filename) == ["index.html"])
    }

    @Test func junkIsKnownByItsPath() {
        #expect(Attachment.isJunk("__MACOSX/a/._b.png"))
        #expect(Attachment.isJunk("a/.DS_Store"))
        #expect(Attachment.isJunk("a/.git/config"))
        #expect(Attachment.isJunk("a/b/"))
        #expect(Attachment.isJunk("Thumbs.db"))
        #expect(!Attachment.isJunk("a/b.png"))
        #expect(Attachment.isZip(URL(filePath: "/tmp/A.ZIP")))
        #expect(!Attachment.isZip(URL(filePath: "/tmp/a.png")))
    }

    /// A zip with each file stored or deflated (raw deflate, as zip has it), and marked as locked
    /// with a password when asked.
    private func zipFile(_ files: [(name: String, data: Data, deflate: Bool, encrypted: Bool)]) -> Data {
        var out = Data(), central = Data()
        func le16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
        func le32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
        for file in files {
            var packed = file.data
            if file.deflate, !file.data.isEmpty {
                var buffer = [UInt8](repeating: 0, count: file.data.count + 1024)
                let n = file.data.withUnsafeBytes { source in
                    compression_encode_buffer(&buffer, buffer.count, source.bindMemory(to: UInt8.self).baseAddress!, file.data.count, nil, COMPRESSION_ZLIB)
                }
                packed = Data(buffer.prefix(n))
            }
            let name = Data(file.name.utf8), offset = out.count, method = file.deflate && !file.data.isEmpty ? 8 : 0
            let flags = file.encrypted ? 1 : 0
            let local: [Data] = [le32(0x0403_4B50), le16(20), le16(flags), le16(method), le16(0), le16(0), le32(0),
                                 le32(packed.count), le32(file.data.count), le16(name.count), le16(0), name, packed]
            local.forEach { out.append($0) }
            let header: [Data] = [le32(0x0201_4B50), le16(20), le16(20), le16(flags), le16(method), le16(0), le16(0), le32(0),
                                  le32(packed.count), le32(file.data.count), le16(name.count), le16(0), le16(0), le16(0), le16(0),
                                  le32(0), le32(offset), name]
            header.forEach { central.append($0) }
        }
        let start = out.count
        out += central
        let end: [Data] = [le32(0x0605_4B50), le16(0), le16(0), le16(files.count), le16(files.count), le32(central.count), le32(start), le16(0)]
        end.forEach { out.append($0) }
        return out
    }
}
