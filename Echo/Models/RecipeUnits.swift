import Foundation

/// A recipe in the other measuring system (asked 2026-12-11, "scale servings and units"): cups,
/// fluid ounces, pints, quarts and gallons as millilitres and litres, ounces and pounds as grams
/// and kilograms, and back; and in the steps, oven temperatures between °F and °C and pan sizes
/// between inches and centimetres. Teaspoons and tablespoons stay: they're the same spoons in
/// both. Nothing is guessed from what a thing weighs: a cup of flour isn't made grams.
nonisolated extension ReplyCard.Recipe {
    enum Units: String, CaseIterable, Sendable {
        case us, metric
        var other: Units { self == .us ? .metric : .us }
    }

    /// A unit one system measures in: how much of the base (millilitres or grams) one is.
    private struct Measure {
        enum Kind { case volume, weight }
        var kind: Kind
        var system: Units
        var base: Double
    }

    private static func measure(_ unit: String?) -> Measure? {
        guard let unit else { return nil }
        let plain = unit.lowercased().replacingOccurrences(of: ".", with: "")
        switch plain {
        case "cup", "cups", "c": return .init(kind: .volume, system: .us, base: 236.588)
        case "fl oz", "fluid oz", "fl ounce", "fl ounces", "fluid ounce", "fluid ounces": return .init(kind: .volume, system: .us, base: 29.5735)
        case "pint", "pints", "pt": return .init(kind: .volume, system: .us, base: 473.176)
        case "quart", "quarts", "qt": return .init(kind: .volume, system: .us, base: 946.353)
        case "gallon", "gallons": return .init(kind: .volume, system: .us, base: 3785.41)
        case "oz", "ounce", "ounces": return .init(kind: .weight, system: .us, base: 28.3495)
        case "lb", "lbs", "pound", "pounds": return .init(kind: .weight, system: .us, base: 453.592)
        case "ml", "milliliter", "milliliters", "millilitre", "millilitres": return .init(kind: .volume, system: .metric, base: 1)
        case "cl": return .init(kind: .volume, system: .metric, base: 10)
        case "dl": return .init(kind: .volume, system: .metric, base: 100)
        case "l", "liter", "liters", "litre", "litres": return .init(kind: .volume, system: .metric, base: 1000)
        case "g", "gram", "grams": return .init(kind: .weight, system: .metric, base: 1)
        case "kg", "kilogram", "kilograms": return .init(kind: .weight, system: .metric, base: 1000)
        default: return nil
        }
    }

    /// The system most of its amounts (and oven temperatures) are in; nil when nothing in it is
    /// measured in either, and the card offers no choice.
    var units: Units? {
        var us = 0, metric = 0
        for i in ingredients where i.amount != nil {
            switch Self.measure(i.unit)?.system {
            case .us?: us += 1
            case .metric?: metric += 1
            case nil: break
            }
        }
        for step in steps {
            if step.contains(/\d\s*(?:°\s*|degrees\s+)F(?:ahrenheit)?\b/.ignoresCase()) { us += 1 }
            if step.contains(/\d\s*(?:°\s*|degrees\s+)C(?:elsius)?\b/.ignoresCase()) { metric += 1 }
        }
        if us == 0 && metric == 0 { return nil }
        return us >= metric ? .us : .metric
    }

    /// An ingredient for `factor` times the recipe, in `system`: its amount worked out and
    /// rounded as a cook would measure it, in a unit of that system. One measured in neither,
    /// or already in it, only scaled.
    static func converted(_ i: Ingredient, by factor: Double, to system: Units) -> Ingredient {
        var out = i
        out.amount = i.amount.map { $0 * factor }
        out.upTo = i.upTo.map { $0 * factor }
        guard let amount = out.amount, let from = measure(i.unit), from.system != system else { return out }
        let (unit, value) = convert(amount * from.base, kind: from.kind, to: system)
        out.unit = unit
        out.amount = value
        // A range keeps the unit its bottom is in.
        out.upTo = out.upTo.map { top in convert(top * from.base, kind: from.kind, to: system, in: unit).1 }
        if let top = out.upTo, top <= value { out.upTo = nil }
        return out
    }

    /// An amount of the base (millilitres or grams) in `system`'s unit for it, rounded.
    private static func convert(_ base: Double, kind: Measure.Kind, to system: Units, in fixed: String? = nil) -> (String, Double) {
        func round(_ x: Double, to step: Double) -> Double { max(step, (x / step).rounded() * step) }
        switch (kind, system) {
        case (.volume, .metric):
            if fixed == "l" || fixed == nil && base >= 1000 { return ("l", round(base / 1000, to: 0.05)) }
            return ("ml", base < 20 ? round(base, to: 1) : base < 100 ? round(base, to: 5) : round(base, to: 10))
        case (.weight, .metric):
            if fixed == "kg" || fixed == nil && base >= 1000 { return ("kg", round(base / 1000, to: 0.05)) }
            return ("g", base < 20 ? round(base, to: 1) : round(base, to: 5))
        case (.volume, .us):
            if fixed == "tsp" || fixed == nil && base < 15 { return ("tsp", round(base / 4.92892, to: 0.25)) }
            if fixed == "tbsp" || fixed == nil && base < 60 { return ("tbsp", round(base / 14.7868, to: 0.5)) }
            return ("cup", round(base / 236.588, to: 0.25))
        case (.weight, .us):
            if fixed == "oz" || fixed == nil && base < 453.592 { return ("oz", round(base / 28.3495, to: 0.5)) }
            return ("lb", round(base / 453.592, to: 0.25))
        }
    }

    /// A step in `system`: its oven temperatures, pan sizes and amounts ("2 cups of stock"),
    /// in that system's own; anything else as written.
    static func converted(step: String, to system: Units, locale: Locale = .current) -> String {
        var text = step
        // Oven temperatures: 350°F → 175°C, 180 °C → 350°F, "350 degrees F".
        let from = system == .metric ? "F" : "C"
        let temperature = try! Regex(#"(\d{2,3})\s*(?:°\s*|degrees\s+)("# + from + #")(?:ahrenheit|elsius)?\b"#).ignoresCase()
        text = text.replacing(temperature) { match in
            guard let degrees = Double(match.output[1].substring ?? "") else { return String(match.output[0].substring ?? "") }
            if system == .metric {
                let c = ((degrees - 32) * 5 / 9 / 5).rounded() * 5
                return "\(Int(c))°C"
            }
            let f = degrees * 9 / 5 + 32
            return "\(Int((f / (f >= 250 ? 25 : 5)).rounded() * (f >= 250 ? 25 : 5)))°F"
        }
        // Pans: "9-inch", "9 x 13-inch", "23 cm".
        if system == .metric {
            text = text.replacing(/(\d+(?:\.\d+)?)(?:\s*(?:x|×|by)\s*(\d+(?:\.\d+)?))?(?:-|\s)?(?:inch|inches|in\.|")(?![a-z])/.ignoresCase()) { match in
                let cm = { (x: Substring) in Double(x).map { String(Int(($0 * 2.54).rounded())) } ?? String(x) }
                let a = cm(match.output.1)
                return match.output.2.map { "\(a) × \(cm($0)) cm" } ?? "\(a) cm"
            }
        } else {
            text = text.replacing(/(\d+(?:\.\d+)?)(?:\s*(?:x|×|by)\s*(\d+(?:\.\d+)?))?\s*cm\b/.ignoresCase()) { match in
                let inch = { (x: Substring) in Double(x).map { String(Int(($0 / 2.54).rounded())) } ?? String(x) }
                let a = inch(match.output.1)
                return match.output.2.map { "\(a) × \(inch($0))-inch" } ?? "\(a)-inch"
            }
        }
        // Amounts: a number and a unit of the other system.
        let amount = #"(\d+\s+\d+/\d+|\d+/\d+|\d*[½⅓⅔¼¾⅛⅜⅝⅞]|\d+(?:[.,]\d+)?)\s*"#
        let unitWords = system == .metric
            ? #"(fl\.?\s?oz|fluid ounces?|cups?|pints?|quarts?|gallons?|ounces?|oz|pounds?|lbs?|lb)"#
            : #"(ml|millilit(?:er|re)s?|cl|dl|lit(?:er|re)s?|l|grams?|g|kilograms?|kg)"#
        let measured = try! Regex(amount + unitWords + #"(?![a-zA-Z])"#).ignoresCase()
        text = text.replacing(measured) { match in
            let whole = String(match.output[0].substring ?? "")
            guard let number = match.output[1].substring, let unit = match.output[2].substring,
                  let found = quantity(String(number)), let from = measure(String(unit)) else { return whole }
            let (to, value) = convert(found.amount * from.base, kind: from.kind, to: system)
            let shown = quantity(value, unit: to, locale: locale)
            let plural = value > 1 && to == "cup" ? "cups" : to
            return shown + " " + plural
        }
        return text
    }
}
