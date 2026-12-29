import Testing
@testable import LateDeveloper

@MainActor
struct PhotoNameTests {
    @Test func voiceOverHearsTheNumberAndWhatDodgeSaid() {
        let words = "Found that trip from last July."
        #expect(LookScreen.name(of: nil, words: words) == words)
        let second = LookScreen.name(of: 2, words: words)
        #expect(second.contains("2") && second.hasSuffix(": " + words))
        #expect(!LookScreen.name(of: nil, words: nil).isEmpty, "until the words are there")
    }
}
