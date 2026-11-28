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

    @Test func codeBlueLeadsTheMoreIcons() {
        #expect(AppIconChoice.allCases.first == .codeBlue)
        #expect(AppIconChoice.codeBlue.alternateName == "AppIconCodeBlue")
        #expect(AppIconPick.other(.codeBlue).label == String(localized: "Code Blue", comment: "A bot face's colour: the Code theme's pale blue"))
    }
}
