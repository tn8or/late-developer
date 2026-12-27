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
            #expect(freedom.mayRepairFaces == step["mayRepairFaces"].flag, "\(freedom)")
        }
        #expect(try Freedom.isChoice == Shared.read("freedom.json")["isChoice"].flag)
    }

    @Test func readsAStoredChoice() throws {
        for item in try Shared.cases("freedom.json", "chosen") {
            #expect(Freedom.chosen(item["stored"].text).rawValue == item["freedom"].text, "\(item)")
        }
    }
}
