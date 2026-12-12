import Foundation
import Testing
@testable import Echo

/// A recipe in the other measuring system (2026-12-11): amounts, oven temperatures and pans,
/// rounded as a cook measures, and nothing guessed from what a thing weighs.
struct RecipeUnitsTests {
    private let en = Locale(identifier: "en_US")

    private func recipe(_ lines: [String], steps: [String] = [], servings: Int? = 4) -> ReplyCard.Recipe {
        .init(title: "Test", servings: servings, ingredients: lines.map { ReplyCard.Recipe.ingredient($0) }, steps: steps)
    }

    private func shown(_ card: ReplyCard.Recipe, servings: Int? = nil, units: ReplyCard.Recipe.Units?) -> [String] {
        RecipeCard.lines(card, servings: servings ?? card.servings ?? 1, units: units, locale: en).map(\.spoken)
    }

    @Test func aRecipeIsInTheSystemMostOfItIsIn() {
        #expect(recipe(["2 cups flour", "1 lb butter", "250 g sugar"]).units == .us)
        #expect(recipe(["500 g flour", "250 ml milk", "1 cup sugar"]).units == .metric)
        #expect(recipe(["2 eggs", "1 tsp salt", "Pepper to taste"]).units == nil, "spoons and eggs are the same everywhere")
        #expect(recipe(["2 eggs"], steps: ["Heat the oven to 180°C."]).units == .metric, "an oven's heat says it too")
        #expect(recipe(["2 eggs"], steps: ["Rest it 10 degrees for luck"]).units == nil)
    }

    @Test func usAmountsAreMadeMetric() {
        let card = recipe(["2 cups flour", "1 lb butter", "8 oz cream cheese", "1/2 cup milk", "2 tbsp sugar", "1 tsp salt", "3 eggs", "1 quart stock"])
        #expect(shown(card, units: .metric) == ["470 ml flour", "455 g butter", "225 g cream cheese", "120 ml milk", "2 tbsp sugar",
                                                "1 tsp salt", "3 eggs", "950 ml stock"])
        #expect(shown(card, units: .us) == shown(card, units: nil), "its own system is as written")
        #expect(shown(card, servings: 8, units: .metric).prefix(2) == ["950 ml flour", "905 g butter"], "scaled first, then rounded")
        #expect(shown(recipe(["5 cups stock"]), units: .metric) == ["1.2 l stock"])
    }

    @Test func metricAmountsAreMadeUS() {
        let card = recipe(["500 g flour", "250 ml milk", "1 kg potatoes", "30 ml oil", "5 ml vanilla", "2 eggs"])
        #expect(shown(card, units: .us) == ["1 lb flour", "1 cup milk", "2¼ lb potatoes", "2 tbsp oil", "1 tsp vanilla", "2 eggs"])
        #expect(shown(recipe(["2-3 cups water"]), units: .metric) == ["470–710 ml water"], "a range in the unit of its bottom")
    }

    @Test func stepsTakeTheOtherSystemsHeatPansAndAmounts() {
        let to = { (step: String, units: ReplyCard.Recipe.Units) in ReplyCard.Recipe.converted(step: step, to: units, locale: self.en) }
        #expect(to("Heat the oven to 350°F. Grease a 9-inch pan.", .metric) == "Heat the oven to 175°C. Grease a 23 cm pan.")
        #expect(to("Bake at 425 degrees F in a 9 x 13-inch dish", .metric) == "Bake at 220°C in a 23 × 33 cm dish")
        #expect(to("Heat the oven to 180°C and line a 20 cm tin.", .us) == "Heat the oven to 350°F and line a 8-inch tin.")
        #expect(to("Stir in 2 cups of stock and 1 lb shrimp.", .metric) == "Stir in 470 ml of stock and 455 g shrimp.")
        #expect(to("Add 250 ml milk.", .us) == "Add 1 cup milk.")
        #expect(to("Simmer for 10 minutes, then add 2 large eggs and 1 garlic clove.", .us) == "Simmer for 10 minutes, then add 2 large eggs and 1 garlic clove.",
                "words that only start like a unit stay")
    }
}
