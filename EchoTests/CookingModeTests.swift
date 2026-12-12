import Foundation
import Testing
@testable import Echo

/// Cooking mode (2026-12-11): the timers a step gives, the ingredients it uses, what's said to it
/// hands-free, and a recipe from any agent as a ```recipe block.
@MainActor
struct CookingModeTests {
    private func timers(_ step: String) -> [String] {
        CookingSteps.timers(in: step).map { "\($0.said)=\(Int($0.seconds))" }
    }

    @Test func aStepsTimesAreTimers() {
        #expect(timers("Simmer for 12 minutes, stirring now and then.") == ["12 minutes=720"])
        #expect(timers("Bake 25–30 min, until golden.") == ["25–30 min=1500"], "a range: the least, to look then")
        #expect(timers("Roast for 1 hour 30 minutes, then rest 10 min.") == ["1 hour 30 minutes=5400", "10 min=600"])
        #expect(timers("Cook for an hour, or half an hour if small.") == ["an hour=3600", "half an hour=1800"])
        #expect(timers("Cook the garlic until fragrant, about 1 minute.") == ["1 minute=60"])
        #expect(timers("Chill 8 hrs or overnight.") == ["8 hrs=28800"])
        #expect(timers("Köcheln lassen, 10 Minuten.") == ["10 Minuten=600"])
        #expect(timers("煮10分钟。") == ["10分钟=600"])
    }

    @Test func amountsAndTemperaturesArentTimes() {
        #expect(timers("Add 2 medium onions and 4 servings of rice.").isEmpty)
        #expect(timers("Heat the oven to 350°F.").isEmpty)
        #expect(timers("Add the eggs one at a time.").isEmpty)
        #expect(timers("Set a timer and wait.").isEmpty)
    }

    @Test func aStepShowsTheIngredientsItNames() {
        let names = ["spaghetti", "olive oil", "garlic, thinly sliced", "canned whole tomatoes", "red pepper flakes", "salt",
                     "fresh basil leaves", "grated Parmesan", "Black pepper, to taste"]
        let uses = { (step: String) in CookingSteps.uses(step, names: names).map { names[$0] } }
        #expect(uses("Warm the oil and cook the garlic and pepper flakes until fragrant.") == ["olive oil", "garlic, thinly sliced", "red pepper flakes"])
        #expect(uses("Crush the tomatoes into the pan, add the salt.") == ["canned whole tomatoes", "salt"])
        #expect(uses("Tear in the basil, finish with the Parmesan and black pepper.") == ["fresh basil leaves", "grated Parmesan", "Black pepper, to taste"])
        #expect(uses("Bring the water to a boil.").isEmpty)
        #expect(CookingSteps.head(of: "2 cans (14 oz) diced tomatoes") == "tomato")
    }

    @Test func whatsSaidIsACommandOnlyWhenShort() {
        let en = CookingWords.words(for: Locale(identifier: "en_US"))
        #expect(CookingCommand.parse("Next.", words: en) == .next)
        #expect(CookingCommand.parse("Okay, next please", words: en) == .next)
        #expect(CookingCommand.parse("go back", words: en) == .back)
        #expect(CookingCommand.parse("Say that again?", words: en) == .again)
        #expect(CookingCommand.parse("What do I need?", words: en) == .ingredients)
        #expect(CookingCommand.parse("Start the timer", words: en) == .timer)
        #expect(CookingCommand.parse("Stop listening", words: en) == .stop)
        #expect(CookingCommand.parse("Go to step four", words: en) == .step(4))
        #expect(CookingCommand.parse("step 2", words: en) == .step(2))
        #expect(CookingCommand.parse("How much flour?", words: en) == .howMuch("flour"))
        #expect(CookingCommand.parse("I told her the next time we visit we should bring the big pot", words: en) == nil, "talk in the kitchen isn't one")
        #expect(CookingCommand.parse("", words: en) == nil)
    }

    @Test func otherLanguagesAreHeardWithEnglish() {
        let de = CookingWords.words(for: Locale(identifier: "de_DE"))
        #expect(CookingCommand.parse("Weiter", words: de) == .next)
        #expect(CookingCommand.parse("Zurück bitte", words: de) == .back)
        #expect(CookingCommand.parse("Wie viel Mehl", words: de) == .howMuch("mehl"))
        #expect(CookingCommand.parse("next", words: de) == .next, "English too")
        let ja = CookingWords.words(for: Locale(identifier: "ja_JP"))
        #expect(CookingCommand.parse("次へ", words: ja) == .next)
        #expect(CookingCommand.parse("タイマーをセットして", words: ja) == .timer)
        for code in ["da", "de", "es", "fr", "it", "ja", "ko", "nb", "nl", "pl", "pt", "ru", "sv", "tr", "uk", "zh"] {
            let words = CookingWords.words(for: Locale(identifier: code))
            #expect(words.next.count > CookingWords.english.next.count, "\(code) has its own words")
        }
    }

    @Test func howMuchFindsTheIngredient() {
        let names = ["all-purpose flour", "unsalted butter, softened", "eggs"]
        let lines = [RecipeCard.Line(amount: "2 cups", rest: "all-purpose flour"), RecipeCard.Line(amount: "½ cup", rest: "unsalted butter, softened"),
                     RecipeCard.Line(amount: "3", rest: "eggs")]
        #expect(CookingView.line(for: "flour", names: names, lines: lines)?.spoken == "2 cups all-purpose flour")
        #expect(CookingView.line(for: "butter", names: names, lines: lines)?.spoken == "½ cup unsalted butter, softened")
        #expect(CookingView.line(for: "the eggs", names: names, lines: lines)?.spoken == "3 eggs")
        #expect(CookingView.line(for: "sugar", names: names, lines: lines) == nil)
    }

    // MARK: Hands-free

    @Test func handsFreeReadsThenListensAndActs() async throws {
        let recognizer = VoiceSessionTests.FakeRecognizer()
        let speaker = VoiceSessionTests.FakeSpeaker()
        let audio = VoiceSessionTests.FakeAudio()
        let voice = CookingVoice(recognizer: { recognizer }, speech: { speaker }, audio: audio, requestPermissions: { true })
        var commands: [CookingCommand] = []
        voice.onCommand = { command in
            commands.append(command)
            if command == .next { voice.say("Step 2. Drain.") }
        }
        voice.turnOn(reading: "Step 1. Boil.")
        try await until { voice.phase == .reading }
        #expect(speaker.spoken == ["Step 1. Boil."])
        #expect(audio.activations == 1)
        #expect(recognizer.starts == 0, "not listening while it reads")

        speaker.finishSpeaking()
        try await until { recognizer.starts == 1 }
        #expect(voice.phase == .listening)

        recognizer.deliver("the pot is heavy")   // not a command: it listens on
        try await until { recognizer.starts == 2 }
        #expect(commands.isEmpty)

        recognizer.deliver("next")
        try await until { voice.phase == .reading }
        #expect(commands == [.next])
        #expect(speaker.spoken.last == "Step 2. Drain.")

        speaker.finishSpeaking()
        try await until { recognizer.starts == 3 }
        recognizer.deliver("repeat")   // nothing said back by the screen here: listening goes on
        try await until { recognizer.starts == 4 }
        #expect(commands == [.next, .again])

        recognizer.deliver("stop listening")
        try await until { voice.phase == .off }
        #expect(audio.deactivations == 1)
        #expect(commands == [.next, .again], "stop ends it; the screen isn't asked")
    }

    @Test func noMicrophoneSaysSoAndStaysOff() async throws {
        let voice = CookingVoice(recognizer: { VoiceSessionTests.FakeRecognizer() }, speech: { VoiceSessionTests.FakeSpeaker() },
                                 audio: VoiceSessionTests.FakeAudio(), requestPermissions: { false })
        voice.turnOn(reading: "Step 1.")
        try await until { voice.problem != nil }
        #expect(voice.phase == .off)
    }

    private func until(_ condition: @escaping () -> Bool, timeout: Duration = .seconds(2)) async throws {
        let end = ContinuousClock.now + timeout
        while !condition() {
            guard ContinuousClock.now < end else { Issue.record("timed out"); return }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: Any agent

    @Test func aRecipeBlockIsTheCard() throws {
        let card = try #require(RecipeBlock.card("""
        {"title": "Pancakes", "servings": 4, "ingredients": ["1 1/2 cups flour", "2 eggs"], "steps": ["Whisk.", "Cook 2 minutes a side."]}
        """))
        guard case let .recipe(recipe) = card else { Issue.record("not a recipe"); return }
        #expect(recipe.title == "Pancakes" && recipe.servings == 4 && recipe.ingredients.count == 2 && recipe.steps.count == 2)
        #expect(RecipeBlock.card(#"{"type": "map", "title": "x"}"#) == nil, "another kind of card isn't a recipe")
        #expect(RecipeBlock.card("not json") == nil)
    }

    @Test func aPagesSchemaRecipeIsTheCardToo() throws {
        let card = try #require(RecipeBlock.card("""
        {"@context": "https://schema.org", "@graph": [{"@type": "WebPage", "name": "Home"},
          {"@type": ["Recipe"], "name": "Shakshuka", "recipeYield": ["4", "4 servings"], "prepTime": "PT10M", "cookTime": "PT25M",
           "image": [{"url": "https://example.com/s.jpg"}], "author": [{"@type": "Person", "name": "Sam Cook"}],
           "recipeIngredient": ["2 tbsp olive oil", "1 onion, diced", "6 eggs"],
           "recipeInstructions": [{"@type": "HowToSection", "name": "Sauce", "itemListElement": [{"@type": "HowToStep", "text": "Soften the onion, 8 minutes."}]},
                                  {"@type": "HowToStep", "text": "Crack in the eggs and cover for 6 minutes."}]}]}
        """))
        guard case let .recipe(recipe) = card else { Issue.record("not a recipe"); return }
        #expect(recipe.title == "Shakshuka")
        #expect(recipe.servings == 4)
        #expect(recipe.prep == 600 && recipe.cook == 1500)
        #expect(recipe.image == "https://example.com/s.jpg" && recipe.source == "Sam Cook")
        #expect(recipe.steps == ["Soften the onion, 8 minutes.", "Crack in the eggs and cover for 6 minutes."])
        #expect(recipe.ingredients.map(\.name) == ["olive oil", "onion, diced", "eggs"])
    }

    @Test func agentsAreToldARecipeBlockIsDrawn() {
        #expect(VisualsNote.instruction.contains("```recipe"))
    }
}
