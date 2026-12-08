import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Settings → Appearance → Chat background (asked 2026-12-08: "allow the option to set your own
/// picture as the chat background"): a picture of your own behind every chat, one-to-one and
/// group, under the theme's page colour so replies stay readable (`Settings.chatBackgroundShows`
/// says how much of it shows; `ChatBackdrop` draws it). Kept on this device alone, in Application
/// Support: at most 2400 px on its long side, saved again as JPEG with nothing of where or with
/// what it was taken. Not synced: a phone's screen and an iPad's want different pictures, and a
/// photo is too big for the settings iCloud carries. Erase All Data deletes it.
@MainActor @Observable
final class ChatBackground {
    static let shared = ChatBackground()

    /// The picture, read once; nil when none is set.
    private(set) var image: PlatformImage?
    @ObservationIgnored let file: URL

    init(file: URL = URL.applicationSupportDirectory.appending(path: "chat-background.jpg")) {
        self.file = file
        image = (try? Data(contentsOf: file)).flatMap { PlatformImage(data: $0) }
    }

    var isSet: Bool { image != nil }

    /// A picked photo, shrunk and saved in place of the last; false when it can't be read.
    func set(_ data: Data) async -> Bool {
        let jpeg = await Task.detached(priority: .userInitiated) { Self.prepare(data) }.value
        guard let jpeg, let picture = PlatformImage(data: jpeg) else { return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try jpeg.write(to: file, options: .atomic)
        } catch {
            return false
        }
        image = picture
        return true
    }

    func remove() {
        try? FileManager.default.removeItem(at: file)
        image = nil
    }

    /// At most `maxPixel` on its long side, turned the way it was taken, as JPEG. ImageIO's
    /// thumbnail is the pixels alone, so no place, date or camera goes with it.
    nonisolated static func prepare(_ data: Data, maxPixel: Int = 2400) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, picture, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return out as Data
    }
}
