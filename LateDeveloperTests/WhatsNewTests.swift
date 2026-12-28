import Foundation
import Testing
@testable import LateDeveloper

struct WhatsNewTests {
    @Test func readsTheListFromTheWorkflow() {
        let news = WhatsNew(Data(#"{"since": "115", "changes": [{"da": "Nyt", "en": "New"}]}"#.utf8))
        #expect(news?.since == "115")
        #expect(news?.changes.map(\.da) == ["Nyt"])
        #expect(news?.changes.map(\.en) == ["New"])
    }

    @Test func hasNothingToTellWithoutAList() {
        #expect(WhatsNew(nil) == nil)
        #expect(WhatsNew(Data(#"{"since": "115", "changes": []}"#.utf8)) == nil)
        #expect(WhatsNew(Data("{".utf8)) == nil)
    }

    @Test func tellsOnceForEachBuild() throws {
        let defaults = try #require(UserDefaults(suiteName: "whats-new-test"))
        defaults.removePersistentDomain(forName: "whats-new-test")
        #expect(!SeenNews(defaults: defaults, build: "116").isSeen)
        SeenNews(defaults: defaults, build: "116").markSeen()
        #expect(SeenNews(defaults: defaults, build: "116").isSeen)
        #expect(!SeenNews(defaults: defaults, build: "117").isSeen)
    }
}
