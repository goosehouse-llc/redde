import Foundation

/// Cooking mode's reading of a recipe's steps (asked 2026-12-11, "step through the recipe
/// hands-free by voice"): the times a step gives, to set a timer for with a tap or a word, and
/// which of the recipe's ingredients it uses, to show beside it with their amounts.
nonisolated enum CookingSteps {
    struct Timer: Equatable, Hashable, Sendable {
        /// As the step says it ("10 minutes", "25–30 min").
        var said: String
        /// How long it runs: the least the step allows ("25" of "25–30 min"), to look then.
        var seconds: TimeInterval
    }

    /// The times in a step, in order, each a timer: "simmer 10 minutes", "bake 25–30 min",
    /// "1 hour 30 minutes", "an hour". Not an amount ("2 medium onions"), not a temperature.
    static func timers(in step: String) -> [Timer] {
        // "Half an hour" first: its "an hour" isn't another.
        let halves = step.matches(of: /(?i)\bhalf an hour\b/).map(\.range)
        var found: [(range: Range<String.Index>, seconds: TimeInterval)] = halves.map { ($0, 1800) }
        let whole = NSRange(step.startIndex..., in: step)
        // NSRegularExpression: Swift's own Regex has no lookbehind (it threw, 2026-12-11).
        for match in timeRegex?.matches(in: step, range: whole) ?? [] {
            guard let range = Range(match.range, in: step), !halves.contains(where: { $0.overlaps(range) }),
                  let lowRange = Range(match.range(at: 1), in: step), let unitRange = Range(match.range(at: 3), in: step) else { continue }
            let low = String(step[lowRange]), unit = step[unitRange].lowercased()
            guard let amount = number(low), let each = seconds(per: unit) else { continue }
            // "h" alone only after digits: "a h" isn't an hour.
            if unit == "h", Double(low) == nil { continue }
            let total = amount * each
            // An hour then its minutes is one time: "1 hour 30 minutes", "1 hr and 15 min".
            found.sort { $0.range.lowerBound < $1.range.lowerBound }
            if let last = found.last, last.range.upperBound <= range.lowerBound, each == 60,
               last.seconds.truncatingRemainder(dividingBy: 3600) == 0,
               step[last.range.upperBound ..< range.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()
                .replacing(/^(and|und|y|et|e|en|og|och|i|и|ve)$/, with: "").isEmpty {
                found[found.count - 1] = (last.range.lowerBound ..< range.upperBound, last.seconds + total)
                continue
            }
            found.append((range, total))
        }
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
            .filter { $0.seconds >= 5 && $0.seconds <= 86_400 }
            .map { Timer(said: String(step[$0.range]).trimmingCharacters(in: .whitespaces), seconds: $0.seconds) }
    }

    private static let numberPattern = #"(\d+(?:[.,]\d+)?|\d*[½¼¾]|an?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty|thirty|forty|forty-five|fifty|sixty|ninety)"#
    private static let hours = #"hours?|hrs?|h|stunden?|std|horas?|heures?|ore|ora|uur|timmar|timme|godzin[ay]?|godzina|часов|часа|час|saat|годин[иа]?|година|小时|小時|時間|시간"#
    private static let minutes = #"minutes?|mins?|minuten?|minutos?|minuti|minuto|minutter|minuter|minut|minuty|минут[уы]?|мин|dakika|dk|хвилин[иу]?|хв|分钟|分鐘|分|분"#
    private static let secondsWords = #"seconds?|secs?|sekunden?|segundos?|secondes?|secondi|sekunder|sekund[y]?|секунд[уы]?|сек|saniye|секунди?|秒|초"#

    /// A number, maybe a range ("25–30", "25 to 30"), then a unit of time; not inside a word.
    private static var timeRegex: NSRegularExpression? {
        let range = #"(?:\s*(?:-|–|—|to|bis|a|à|tot|till|do|до|ila)\s*"# + numberPattern + ")?"
        let unit = "(" + hours + "|" + minutes + "|" + secondsWords + ")"
        return try? NSRegularExpression(pattern: #"(?<![a-zA-Zà-žÀ-Žа-яА-ЯёЁіїєґ\d.,])"# + numberPattern + range + #"\s*"# + unit
                                            + #"(?![a-zA-Zà-žÀ-Žа-яА-ЯёЁіїєґ])"#, options: .caseInsensitive)
    }

    private static func seconds(per unit: String) -> TimeInterval? {
        func whole(_ pattern: String) -> Bool { unit.range(of: "^(?:" + pattern + ")$", options: [.regularExpression, .caseInsensitive]) != nil }
        if whole(hours) { return 3600 }
        if whole(minutes) { return 60 }
        if whole(secondsWords) { return 1 }
        return nil
    }

    private static let words: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "forty-five": 45, "fifty": 50, "sixty": 60, "ninety": 90,
    ]

    private static func number(_ written: String) -> Double? {
        let text = written.lowercased()
        if let word = words[text] { return word }
        if let last = text.last, let part = ["½": 0.5, "¼": 0.25, "¾": 0.75][String(last)] { return (Double(text.dropLast()) ?? 0) + part }
        return Double(text.replacingOccurrences(of: ",", with: "."))
    }

    // MARK: - Ingredients a step uses

    /// The ingredients (by index) whose name a step says: "Add the onions" names "1 large onion,
    /// diced". By each name's last word, made one ("tomatoes" → "tomato"), at a word's start.
    static func uses(_ step: String, names: [String]) -> [Int] {
        let text = step.lowercased()
        let heads = names.map(head(of:))
        return names.indices.filter { index in
            guard let head = heads[index] else { return false }
            if VoiceWords.isWide(head) { return text.contains(head) }
            let pattern = try? NSRegularExpression(pattern: #"(?<![\p{L}])"# + NSRegularExpression.escapedPattern(for: head) + #"\p{L}*\s+(\p{L}+)?"#)
            let plain = try? NSRegularExpression(pattern: #"(?<![\p{L}])"# + NSRegularExpression.escapedPattern(for: head))
            let whole = NSRange(text.startIndex..., in: text)
            guard let plain, plain.firstMatch(in: text, range: whole) != nil else { return false }
            // "pepper flakes" is the red pepper flakes', not the black pepper's: an ingredient whose
            // name has this word before its own names what follows.
            let claimed = (pattern?.matches(in: text, range: whole) ?? []).map { match -> Bool in
                guard let range = Range(match.range(at: 1), in: text) else { return false }
                let next = String(text[range])
                return heads.indices.contains { other in
                    other != index && heads[other].map { next.hasPrefix($0) } == true && names[other].lowercased().contains(head)
                }
            }
            let found = plain.numberOfMatches(in: text, range: whole)
            return claimed.filter { $0 }.count < found
        }
    }

    /// The word a recipe calls an ingredient by later: "flour" of "all-purpose flour", "onion"
    /// of "1 large onion, diced", "tomato" of "diced tomatoes (14 oz)".
    static func head(of name: String) -> String? {
        var text = name.lowercased().replacing(/\([^)]*\)/, with: " ")
        if let comma = text.firstIndex(where: { $0 == "," || $0 == ";" }) { text = String(text[..<comma]) }
        if let or = text.range(of: " or ") { text = String(text[..<or.lowerBound]) }
        let words = text.split { !$0.isLetter && $0 != "-" }.map(String.init).filter { $0.count > 2 || VoiceWords.isWide($0) }
        guard let last = words.last else { return nil }
        // A part of something is called by the something: "basil" of "basil leaves".
        let head = singular(last)
        if parts.contains(head), words.count > 1 { return singular(words[words.count - 2]) }
        return head
    }

    private static let parts: Set<String> = ["leave", "leaf", "clove", "sprig", "stalk", "juice", "zest"]

    private static func singular(_ word: String) -> String {
        if word.hasSuffix("ies"), word.count > 4 { return String(word.dropLast(3)) + "y" }
        if word.hasSuffix("oes") || word.hasSuffix("ches") || word.hasSuffix("shes") || word.hasSuffix("sses") { return String(word.dropLast(2)) }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), word.count > 3 { return String(word.dropLast()) }
        return word
    }
}

/// What can be said to cooking mode, hands-free.
nonisolated enum CookingCommand: Equatable, Sendable {
    case next, back, again, ingredients, timer, stop
    /// "Step 4", "go to step four".
    case step(Int)
    /// "How much flour?": the rest, to find among the ingredients.
    case howMuch(String)

    /// What was heard, if it was one. Only short sayings count: talk in the kitchen that happens to
    /// have "next" in it isn't one. English is always heard too, as everywhere else.
    static func parse(_ said: String, words: CookingWords = .current) -> CookingCommand? {
        var text = StopPhrase.normalize(said)
        guard !text.isEmpty else { return nil }
        // "Okay, next please": the words around it peeled.
        while let peeled = VoiceWords.peel(text, leading: words.before) { text = peeled }
        while let peeled = VoiceWords.peel(text, trailing: words.after) { text = peeled }
        for prefix in words.howMuch {
            if let rest = VoiceWords.peel(text, leading: [prefix]), !rest.isEmpty { return .howMuch(rest) }
        }
        for prefix in words.step {
            if let rest = VoiceWords.peel(text, leading: [prefix]), let n = number(rest, words: words) { return .step(n) }
        }
        guard text.split(separator: " ").count <= 5 || VoiceWords.isWide(text) && text.count <= 10 else { return nil }
        let groups: [(CookingCommand, [String])] = [(.stop, words.stop), (.back, words.back), (.next, words.next), (.again, words.again),
                                                     (.ingredients, words.ingredients), (.timer, words.timer)]
        for (command, phrases) in groups where phrases.contains(text) { return command }
        // A command with a word or two besides it ("the next one", "go back now").
        for (command, phrases) in groups {
            for phrase in phrases where phrase.count > 2 {
                if text.hasPrefix(phrase + " ") || text.hasSuffix(" " + phrase) || text.contains(" " + phrase + " ") { return command }
                if VoiceWords.isWide(phrase), text.contains(phrase) { return command }
            }
        }
        return nil
    }

    private static func number(_ text: String, words: CookingWords) -> Int? {
        if let n = Int(text), n > 0 { return n }
        if let n = SpokenRequest.numbers.firstIndex(of: text) { return n + 1 }
        return VoiceWords.current.number(text)
    }
}

/// The words cooking mode listens for, in the listening language and in English
/// (`CookingWords.json`, by base language code as `VoiceWords.json` is).
nonisolated struct CookingWords: Sendable {
    var next, back, again, ingredients, timer, stop, step, howMuch, before, after: [String]

    static let english = CookingWords(
        next: ["next", "next step", "continue", "go on", "keep going", "move on", "go ahead", "forward", "whats next", "done", "ready", "got it", "okay next", "ok next"],
        back: ["back", "go back", "previous", "previous step", "last step", "step back", "back one"],
        again: ["repeat", "again", "say that again", "say again", "repeat that", "one more time", "come again", "what was that", "read it again", "pardon", "what"],
        ingredients: ["ingredients", "the ingredients", "what do i need", "what do we need", "read the ingredients", "list the ingredients"],
        timer: ["timer", "start the timer", "set a timer", "set the timer", "start timer", "start a timer", "set timer"],
        stop: ["stop", "stop listening", "exit", "quit", "close", "thats all", "im finished", "were done", "all done", "goodbye", "bye"],
        step: ["go to step", "jump to step", "step"],
        howMuch: ["how much", "how many"],
        before: ["okay", "ok", "alright", "hey", "so", "um", "uh", "and", "now", "please"],
        after: ["please", "thanks", "thank you", "now"])

    /// The listening language's, with English's after it.
    static var current: CookingWords { words(for: VoiceWords.current.locale) }

    static func words(for locale: Locale) -> CookingWords {
        let english = english.normalized
        guard let code = VoiceWords.code(of: locale), code != "en", let own = tables[code] else { return english }
        let mine = own.normalized
        return CookingWords(next: mine.next + english.next, back: mine.back + english.back, again: mine.again + english.again,
                            ingredients: mine.ingredients + english.ingredients, timer: mine.timer + english.timer,
                            stop: mine.stop + english.stop, step: mine.step + english.step, howMuch: mine.howMuch + english.howMuch,
                            before: mine.before + english.before, after: mine.after + english.after)
    }

    /// As what's heard is compared: `StopPhrase.normalize`d, longest first where peeled.
    private var normalized: CookingWords {
        let plain = { (words: [String]) in words.map(StopPhrase.normalize).filter { !$0.isEmpty } }
        let longest = { (words: [String]) in plain(words).sorted { $0.count > $1.count } }
        return CookingWords(next: plain(next), back: plain(back), again: plain(again), ingredients: plain(ingredients), timer: plain(timer),
                            stop: plain(stop), step: longest(step), howMuch: longest(howMuch), before: longest(before), after: longest(after))
    }

    private struct File: Decodable {
        var next, back, again, ingredients, timer, stop, step, howMuch, before, after: [String]
    }

    private static let tables: [String: CookingWords] = {
        guard let url = Bundle.main.url(forResource: "CookingWords", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let files = try? JSONDecoder().decode([String: File].self, from: data) else { return [:] }
        return files.mapValues { CookingWords(next: $0.next, back: $0.back, again: $0.again, ingredients: $0.ingredients, timer: $0.timer,
                                              stop: $0.stop, step: $0.step, howMuch: $0.howMuch, before: $0.before, after: $0.after) }
    }()
}
