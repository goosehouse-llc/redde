import Testing
import UIKit
@testable import Echo

/// Every icon Settings → Appearance → App icon offers is built into the app as an alternate (listed in
/// ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES, or `setAlternateIconName` fails) and has its small
/// copy under IconPreviews/ for the tile.
@MainActor
struct AppIconChoiceTests {
    static var alternates: Set<String> {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let alternate = icons?["CFBundleAlternateIcons"] as? [String: Any]
        return Set(alternate?.keys.map { $0 } ?? [])
    }

    @Test func everyIconOfferedIsBuiltInAndHasItsPreview() {
        let alternates = Self.alternates
        let offered = AppIconChoice.allCases.map(AppIconPick.other)
            + BotIcon.Shape.allCases.flatMap { shape in BotIcon.Tint.allCases.map { AppIconPick.bot(BotIcon(shape: shape, tint: $0)) } }
        for icon in offered {
            if let name = icon.alternateName {
                #expect(alternates.contains(name), "\(name) isn't an alternate icon in the app")
            }
            #expect(UIImage(named: "IconPreviews/\(icon.name)") != nil, "\(icon.name) has no preview")
        }
    }

    @Test func codeBlueIsAFaceColourInPurplesPlace() {
        #expect(BotIcon.Tint.allCases.map(\.rawValue) == ["Blue", "Green", "CodeBlue", "Orange", "Pink", "Graphite", "Yellow", "Gold"])
        // The bubble keeps the name it had as an icon of its own, so a pick of it stays.
        #expect(BotIcon(shape: .bubble, tint: .codeBlue).name == "AppIconCodeBlue")
        #expect(BotIcon(name: "AppIconCodeBlue") == BotIcon(shape: .bubble, tint: .codeBlue))
        #expect(BotIcon(shape: .star, tint: .codeBlue).name == "AppIconStarCodeBlue")
        #expect(BotIcon(shape: .ghost, tint: .codeBlue).name == "AppIconGhostCodeBlue")
        #expect(BotIcon(shape: .ghost, tint: .codeBlue).label == String(localized: "\(String(localized: "Code Blue", comment: "A bot face's colour: the Code theme's pale blue")) \(String(localized: "Ghost", comment: "An app icon's shape"))", comment: "An app icon's name: its colour, then its shape, e.g. Pink Ghost"))
        #expect(!AppIconChoice.allCases.map(\.rawValue).contains("AppIconCodeBlue"))
    }

    /// Purple's faces (Code Blue took their place) and the icons taken out 2026-11-29: gone from the
    /// app and the picker, so one still picked from before shows as the primary.
    @Test func theRetiredIconsAreGone() {
        let alternates = Self.alternates
        for name in ["AppIconBubblePurple", "AppIconStarPurple", "AppIconGhostPurple", "AppIcon", "AppIconGraphiteBlock",
                     "AppIconSteelBlock", "AppIconMist", "AppIconNavyBlock", "AppIconPaperNavy"] {
            #expect(BotIcon(name: name) == nil && AppIconChoice(rawValue: name) == nil, "\(name) is still offered")
            #expect(!alternates.contains(name), "\(name) is still in the app")
            #expect(UIImage(named: "IconPreviews/\(name)") == nil, "\(name) still has a preview")
        }
        #expect(AppIconChoice.allCases.map(\.rawValue) == ["AppIconGraphiteFlat", "AppIconGraphiteBlockFlat", "AppIconSteelFlat",
                                                          "AppIconMistFlat", "AppIconInk", "AppIconGold", "AppIconClassic"])
    }
}
