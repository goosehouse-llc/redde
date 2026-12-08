import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Echo

/// Settings → Appearance → Chat background (`ChatBackground`): a picture of your own, shrunk and
/// stripped of where it was taken, kept on this device across launches, and gone with Remove Photo.
@MainActor
struct ChatBackgroundTests {
    private func file() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "chat-background-\(UUID().uuidString)/chat-background.jpg")
    }

    /// A plain `width`×`height` JPEG carrying a GPS position, as a phone photo would.
    nonisolated static func photo(width: Int, height: Int) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let out = NSMutableData()
        let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 45.5, kCGImagePropertyGPSLatitudeRef: "N",
                                    kCGImagePropertyGPSLongitude: 73.6, kCGImagePropertyGPSLongitudeRef: "W"]
        CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImagePropertyGPSDictionary: gps] as CFDictionary)
        CGImageDestinationFinalize(destination)
        return out as Data
    }

    nonisolated static func properties(_ data: Data) -> [CFString: Any] {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    }

    @Test func aBigPhotoIsShrunkAndLosesWhereItWasTaken() throws {
        let photo = Self.photo(width: 4000, height: 3000)
        #expect(Self.properties(photo)[kCGImagePropertyGPSDictionary] != nil, "the test photo does carry a place")
        let prepared = try #require(ChatBackground.prepare(photo))
        let properties = Self.properties(prepared)
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 2400, "at most 2400 on its long side")
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 1800, "in proportion")
        #expect(properties[kCGImagePropertyGPSDictionary] == nil, "no place goes with it")
    }

    @Test func notAPictureIsRefused() async {
        let background = ChatBackground(file: file())
        #expect(ChatBackground.prepare(Data("not a picture".utf8)) == nil)
        #expect(await !background.set(Data("not a picture".utf8)))
        #expect(!background.isSet)
    }

    @Test func keptAcrossLaunchesUntilRemoved() async throws {
        let file = file()
        let background = ChatBackground(file: file)
        #expect(!background.isSet, "none at first: the theme's colour, as before")
        #expect(await background.set(Self.photo(width: 800, height: 600)))
        #expect(background.isSet)
        #expect(FileManager.default.fileExists(atPath: file.path()))
        #expect(ChatBackground(file: file).isSet, "still there when Redde starts again")
        background.remove()
        #expect(!background.isSet)
        #expect(!FileManager.default.fileExists(atPath: file.path()), "Remove Photo deletes the file")
        #expect(!ChatBackground(file: file).isSet)
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test func howMuchShowsIsThisDevicesAndKeptInRange() {
        let tag = UUID().uuidString
        let settings = Settings(defaults: UserDefaults(suiteName: "chat-background-\(tag)")!)
        #expect(settings.chatBackgroundShows == Settings.chatBackgroundShowsDefault)
        settings.chatBackgroundShows = 0.6
        #expect(Settings(defaults: UserDefaults(suiteName: "chat-background-\(tag)")!).chatBackgroundShows == 0.6, "kept")
        UserDefaults(suiteName: "chat-background-\(tag)")!.set(5.0, forKey: Settings.Keys.chatBackgroundShows)
        #expect(Settings(defaults: UserDefaults(suiteName: "chat-background-\(tag)")!).chatBackgroundShows
                == Settings.chatBackgroundRange.upperBound, "never so clear the replies can't be read")
        #expect(!Settings.syncedKeys.contains(Settings.Keys.chatBackgroundShows), "the picture stays on this device, so this does too")
        settings.chatBackgroundShows = 0.2
        settings.reset()
        #expect(settings.chatBackgroundShows == Settings.chatBackgroundShowsDefault, "Erase All Data puts it back")
    }

    @Test func foundInSettingsSearch() {
        let settings = Settings(defaults: UserDefaults(suiteName: "chat-background-\(UUID().uuidString)")!)
        let hit = SettingsSearch.hits(for: "chat background", settings: settings).first
        #expect(hit?.row == .chatBackground && hit?.page == .appearance)
        #expect(SettingsSearch.hits(for: "photo", settings: settings).contains { $0.row == .chatBackground })
    }
}
