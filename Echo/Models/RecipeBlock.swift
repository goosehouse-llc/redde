import Foundation

/// A recipe from any agent (2026-12-11): a ```recipe block of JSON drawn as the recipe card, with
/// its servings, units and cooking mode, as the plugin's `recipe` card is on Hermes. The card's
/// own fields (title, servings, ingredients, steps, source, url…), or a recipe page's schema.org
/// Recipe as found (`recipeIngredient`, `recipeInstructions`, `recipeYield`; in an `@graph` too).
nonisolated enum RecipeBlock {
    static func card(_ code: String) -> ReplyCard? {
        guard let parsed = try? JSONValue.parse(Data(code.utf8)), var fields = recipe(in: parsed) else { return nil }
        if fields["recipeIngredient"] != nil || fields["recipeInstructions"] != nil { fields = fromSchema(fields) }
        fields["type"] = .string("recipe")
        guard case let .recipe(recipe)? = ReplyCards.card(.object(fields)) else { return nil }
        return .recipe(recipe)
    }

    /// The recipe in what was written: itself, or the one Recipe in a list or a page's `@graph`.
    private static func recipe(in value: JSONValue) -> [String: JSONValue]? {
        if case let .object(fields) = value {
            if let graph = fields["@graph"]?.array { return graph.lazy.compactMap(recipe(in:)).first }
            if let kind = fields["@type"] {
                let kinds = kind.array?.compactMap(\.string) ?? kind.string.map { [$0] } ?? []
                guard kinds.contains(where: { $0.caseInsensitiveCompare("Recipe") == .orderedSame }) else { return nil }
            }
            if let kind = fields["type"]?.string, kind.caseInsensitiveCompare("recipe") != .orderedSame { return nil }
            return fields
        }
        return value.array?.lazy.compactMap(recipe(in:)).first
    }

    /// schema.org's names as the card's.
    private static func fromSchema(_ schema: [String: JSONValue]) -> [String: JSONValue] {
        var fields = schema
        if let list = schema["recipeIngredient"] { fields["ingredients"] = list }
        var steps: [JSONValue] = []
        func add(_ value: JSONValue) {
            if let text = value.string { steps.append(.string(text)); return }
            if let list = value.array { list.forEach(add); return }
            if let items = value["itemListElement"] { add(items); return }
            if let text = value["text"]?.string ?? value["name"]?.string { steps.append(.string(text)) }
        }
        if let written = schema["recipeInstructions"] { add(written) }
        if !steps.isEmpty { fields["steps"] = .array(steps) }
        if let yield = schema["recipeYield"] { fields["servings"] = yield.array?.first ?? yield }
        if let image = schema["image"] {
            let first = image.array?.first ?? image
            if let url = first.string ?? first["url"]?.string { fields["image"] = .string(url) }
        }
        let author = schema["author"]?.array?.first ?? schema["author"]
        if fields["source"] == nil, let name = schema["publisher"]?["name"]?.string ?? author?["name"]?.string ?? author?.string {
            fields["source"] = .string(name)
        }
        return fields
    }
}
