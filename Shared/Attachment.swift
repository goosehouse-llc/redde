import Foundation
import ImageIO
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import UniformTypeIdentifiers

/// Something the user attached to a message. Images are downscaled to keep the transcript file
/// and the request small; other files are carried as-is up to a cap.
nonisolated struct Attachment: Identifiable, Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case image, pdf, text, other }

    var id: UUID = UUID()
    var kind: Kind
    var filename: String
    var mimeType: String
    /// Bytes as created; stays resident for this value's lifetime. A value decoded from the
    /// transcript has no inline bytes and reads them from the attachment store instead.
    private var inline: Data?
    private var byteCount: Int
    /// A page the agent made for the chat (`::preview{file=…}`), shown live in its reply rather
    /// than as a file: where it is on the server, as the reply named it, to read it again from.
    var page: String?

    /// The bytes, from memory or from the attachment store on disk.
    var data: Data {
        get { inline ?? AttachmentFiles.read(id: id) ?? Data() }
        set { inline = newValue; byteCount = newValue.count }
    }

    init(id: UUID = UUID(), kind: Kind, filename: String, mimeType: String, data: Data) {
        self.id = id
        self.kind = kind
        self.filename = filename
        self.mimeType = mimeType
        self.inline = data
        self.byteCount = data.count
    }

    static func == (a: Attachment, b: Attachment) -> Bool {
        a.id == b.id && a.kind == b.kind && a.filename == b.filename && a.mimeType == b.mimeType && a.byteCount == b.byteCount
            && a.page == b.page
    }

    // MARK: - Codable
    // Transcript storage keeps only metadata and writes the bytes to AttachmentFiles; the share
    // inbox (a different process) asks for the bytes inline via `CodingUserInfoKey.inlineAttachmentData`.

    private enum CodingKeys: String, CodingKey { case id, kind, filename, mimeType, data, byteCount, page }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(Kind.self, forKey: .kind)
        filename = try c.decode(String.self, forKey: .filename)
        mimeType = try c.decode(String.self, forKey: .mimeType)
        inline = try c.decodeIfPresent(Data.self, forKey: .data)
        byteCount = try c.decodeIfPresent(Int.self, forKey: .byteCount) ?? inline?.count ?? 0
        page = try c.decodeIfPresent(String.self, forKey: .page)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(filename, forKey: .filename)
        try c.encode(mimeType, forKey: .mimeType)
        try c.encode(byteCount, forKey: .byteCount)
        try c.encodeIfPresent(page, forKey: .page)
        if encoder.userInfo[.inlineAttachmentData] as? Bool == true {
            try c.encode(data, forKey: .data)
        }
        // No side effects here: the bytes reach AttachmentFiles via persistToStore(), called
        // explicitly on ConversationStore's save path — encoding must stay pure.
    }

    /// Writes in-memory bytes to the attachment store so a metadata-only encode can be decoded
    /// later. Idempotent (the store skips existing files); a no-op once bytes live on disk.
    func persistToStore() {
        if let inline { AttachmentFiles.write(id: id, data: inline) }
    }

    static let maxImageEdge: CGFloat = 2560   // enough to read text off a photographed screen
    static let maxFileBytes = 8 * 1024 * 1024

    var dataURL: String { "data:\(mimeType);base64,\(data.base64EncodedString())" }
    /// A video is a file like any other to the server (`.other`); the app only shows it as one.
    var isVideo: Bool { mimeType.hasPrefix("video/") }
    /// Sound, likewise: played where it stands in the conversation.
    var isAudio: Bool {
        mimeType.hasPrefix("audio/") || (kind == .other && ServeMedia.audioExts.contains((filename as NSString).pathExtension.lowercased()))
    }
    var sizeLabel: String { ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file) }

    /// Text-like files can be inlined into the prompt on transports that don't take files.
    var inlineText: String? {
        guard kind == .text, let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    /// Text files can be inlined into the prompt on transports that don't take files.
    var promptAddendum: String? {
        inlineText.map { "--- \(filename) ---\n\($0)" }
    }

    // MARK: - Builders

    #if os(iOS)   // no camera or paste on the wrist, and watchOS has no UIGraphicsImageRenderer
    /// For callers that already hold a decoded bitmap (camera, paste). Files and shared photos
    /// go through `image(fileURL:)`, which never decodes the full-size image.
    static func image(_ image: UIImage, filename: String = "photo.jpg") -> Attachment? {
        let scale = min(1, maxImageEdge / max(image.size.width, image.size.height))
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
        let scaled = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        guard let jpeg = scaled.jpegData(compressionQuality: 0.88) else { return nil }
        return Attachment(kind: .image, filename: jpegName(filename), mimeType: "image/jpeg", data: jpeg)
    }
    #elseif os(macOS)
    /// For a picture already in hand (pasted, dropped on the window): made small and sent as JPEG.
    static func image(_ image: NSImage, filename: String = "photo.jpg") -> Attachment? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(1, maxImageEdge / CGFloat(max(cg.width, cg.height)))
        let width = max(1, Int(CGFloat(cg.width) * scale)), height = max(1, Int(CGFloat(cg.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage(),
              let jpeg = NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: 0.88]) else { return nil }
        return Attachment(kind: .image, filename: jpegName(filename), mimeType: "image/jpeg", data: jpeg)
    }
    #endif

    /// A picture's name for the JPEG it became: a photo shared as IMG_0412.HEIC is sent as
    /// IMG_0412.jpg. Hermes takes an attached picture's kind from its name and turns a .heic down.
    static func jpegName(_ filename: String) -> String {
        let ext = (filename as NSString).pathExtension.lowercased()
        guard ext != "jpg", ext != "jpeg" else { return filename }
        let stem = ext.isEmpty ? filename : (filename as NSString).deletingPathExtension
        return (stem.isEmpty ? "photo" : stem) + ".jpg"
    }

    /// Downsamples an image file through ImageIO: a 48 MP photo never becomes a 190 MB bitmap,
    /// which matters inside the share extension's memory limit.
    static func image(fileURL: URL, filename: String? = nil) -> Attachment? {
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return image(source: source, filename: filename ?? fileURL.lastPathComponent)
    }

    /// The same, for a picture's bytes in hand (one taken out of a zip).
    static func image(data: Data, filename: String) -> Attachment? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return image(source: source, filename: filename)
    }

    private static func image(source: CGImageSource, filename: String) -> Attachment? {
        guard let cg = downsample(source, maxPixelSize: Int(maxImageEdge)) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return Attachment(kind: .image, filename: jpegName(filename), mimeType: "image/jpeg", data: out as Data)
    }

    /// A small copy for a row thumbnail, decoded from the stored JPEG at the size it is shown.
    func thumbnail(maxPixelSize: Int) -> CGImage? {
        guard kind == .image, let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return Self.downsample(source, maxPixelSize: maxPixelSize)
    }

    /// Orientation applied, never upscaled.
    private static func downsample(_ source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary)
    }

    /// A long paste, carried as a text file rather than typed into the message ("Pasted text.txt",
    /// then "Pasted text 2.txt" beside one already there). Every connection takes it: the
    /// Dashboard as a file, the others with its words in the prompt under its name.
    static func pastedText(_ text: String, alongside others: [Attachment] = []) -> Attachment {
        let stem = String(localized: "Pasted text", comment: "The name of the file a long paste becomes (\"Pasted text.txt\"), shown on its chip and given to the agent")
        let taken = Set(others.map { $0.filename.lowercased() })
        var number = 1
        var name = "\(stem).txt"
        while taken.contains(name.lowercased()) {
            number += 1
            name = "\(stem) \(number).txt"
        }
        return Attachment(kind: .text, filename: name, mimeType: "text/plain", data: Data(text.utf8))
    }

    static func file(url: URL) throws -> Attachment {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        // Check the size before reading: a share extension has ~120 MB and a big video would kill it first.
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxFileBytes {
            throw AttachmentError.tooLarge(url.lastPathComponent)
        }
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        if type.conforms(to: .image), let att = image(fileURL: url) { return att }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= maxFileBytes else { throw AttachmentError.tooLarge(url.lastPathComponent) }
        let mime = type.preferredMIMEType ?? "application/octet-stream"
        let kind: Kind
        if type.conforms(to: .pdf) { kind = .pdf }
        else if type.conforms(to: .text) || type.conforms(to: .sourceCode) || type.conforms(to: .json) || type.conforms(to: .xml) || mime.hasPrefix("text/") { kind = .text }
        else { kind = .other }
        return Attachment(kind: kind, filename: url.lastPathComponent, mimeType: mime, data: data)
    }
}

nonisolated enum AttachmentError: LocalizedError {
    case tooLarge(String)
    case unsupported(String, transport: String)
    /// A video that is over the limit even at the smallest size it can be re-encoded to.
    case videoTooLong(String)

    var errorDescription: String? {
        switch self {
        case let .tooLarge(name): String(localized: "\(name) is over the \(Self.limit) attachment limit.")
        // `transport` is the caller's name for the connection, compared here in English.
        case let .unsupported(kind, transport) where transport == "the Hermes API":
            String(localized: "\(kind) attachments aren't supported on the Hermes API alone. Save the Hermes Dashboard login in Settings → Connection → Connection details, and they go to the server through it.")
        case let .unsupported(kind, transport) where transport == "the OpenAI-compatible server":
            String(localized: "\(kind) attachments aren't supported on the OpenAI-compatible server. Switch to the Hermes Dashboard in Settings.")
        case let .unsupported(kind, transport):
            String(localized: "\(kind) attachments aren't supported on \(transport). Switch to the Hermes Dashboard in Settings.")
        case let .videoTooLong(name):
            String(localized: "\(name) is too long to attach: even at low quality it is over the \(Self.limit) limit. Trim it in Photos first.")
        }
    }

    /// "8 MB".
    private static var limit: String { Int64(Attachment.maxFileBytes).formatted(.byteCount(style: .memory)) }
}


extension CodingUserInfoKey {
    /// Set to `true` on an encoder to embed attachment bytes in the JSON (share inbox hand-off).
    nonisolated static let inlineAttachmentData = CodingUserInfoKey(rawValue: "inlineAttachmentData")!
}

/// Attachment bytes on disk, one file per attachment, so the transcript JSON stays small.
nonisolated enum AttachmentFiles {
    // NSCache is thread-safe by contract; the annotation just tells Swift so.
    nonisolated(unsafe) private static let cache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 64 * 1024 * 1024   // bytes; a transcript full of photos must not pin them all
        return cache
    }()

    /// Resolved once: the lookup is two FileManager calls and happens on every read and write.
    static let directory: URL? = {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) else { return nil }
        let dir = base.appending(path: "attachments")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func url(for id: UUID) -> URL? { directory?.appending(path: id.uuidString) }

    static func write(id: UUID, data: Data) {
        guard let url = url(for: id), !FileManager.default.fileExists(atPath: url.path) else { return }
        // Same class as the transcript that references it; a turn's attachment can be written after lock.
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func read(id: UUID) -> Data? {
        let key = id.uuidString as NSString
        if let hit = cache.object(forKey: key) { return hit as Data }
        guard let url = url(for: id), let data = try? Data(contentsOf: url) else { return nil }
        cache.setObject(data as NSData, forKey: key, cost: data.count)
        return data
    }

    static func delete(id: UUID) {
        cache.removeObject(forKey: id.uuidString as NSString)
        if let url = url(for: id) { try? FileManager.default.removeItem(at: url) }
    }

    /// Everything, including orphans no transcript references any more. The directory itself
    /// stays: its URL is resolved once, and the next attachment writes into it.
    static func deleteAll() {
        cache.removeAllObjects()
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files { try? FileManager.default.removeItem(at: file) }
    }
}
