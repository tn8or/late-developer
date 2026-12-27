import Testing
@testable import Rules

/// The Kotlin counterpart is FreedomTest.kt.
struct FreedomTests {
    @Test func eachStepAllowsWhatItSays() throws {
        let steps = try Shared.cases("freedom.json", "steps")
        #expect(Freedom.allCases.map(\.rawValue) == steps.map { $0["name"].text })
        for (freedom, step) in zip(Freedom.allCases, steps) {
            #expect(freedom.isReady == step["ready"].flag, "\(freedom)")
            #expect(freedom.mayRepair == step["mayRepair"].flag, "\(freedom)")
        }
        #expect(try Freedom.isChoice == Shared.read("freedom.json")["isChoice"].flag)
    }

    @Test func readsAStoredChoice() throws {
        for item in try Shared.cases("freedom.json", "chosen") {
            #expect(Freedom.chosen(item["stored"].text).rawValue == item["freedom"].text, "\(item)")
        }
    }

    @Test func comesBackWhenTheChoiceChanges() throws {
        for item in try Shared.cases("freedom.json", "comesBack") {
            let from = try #require(item["from"].text.flatMap(Freedom.init)), to = try #require(item["to"].text.flatMap(Freedom.init))
            var suggestion = Suggestion(id: "id", kind: .single, photos: ["p"], now: 0, device: "test")
                .developed("p", recipe: Recipe(balance: .none, style: StyleName.muted.style), at: from, now: 0)!
            suggestion.state = try #require(item["state"].text.flatMap(Suggestion.State.init))
            suggestion.decidedAt = 0
            #expect(suggestion.maySuggestAgain(now: 0, at: to, isClearlyDifferent: item["different"].flag) == item["again"].flag, "\(item)")
        }
    }
}
