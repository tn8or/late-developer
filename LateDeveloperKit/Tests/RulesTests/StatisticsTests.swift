import Foundation
import Testing
@testable import Rules

/// The Kotlin counterpart is StatisticsTest.kt.
struct StatisticsTests {
    private let edit = Edit(style: "warm", light: .some, colour: .little, crop: .undone, series: false, kept: true)

    private func cases(_ key: String) throws -> [JSON] { try Shared.cases("statistics.json", key) }

    @Test func roundsOffTheEdits() throws {
        for item in try cases("light") {
            let balance = Balance(exposure: item["exposure"].number!, shadows: item["shadows"].number!, red: 1, green: 1, blue: 1)
            #expect(Edit.Light(balance).rawValue == item["light"].text, "\(item)")
        }
        for item in try cases("colour") {
            var balance = Balance(exposure: 0, shadows: 0, red: item["red"].number!, green: 1, blue: item["blue"].number!)
            balance.colour = item["broughtOut"].number!
            #expect(Edit.Colour(balance).rawValue == item["colour"].text, "\(item)")
        }
        for item in try cases("crop") {
            let size = item["size"].numbers
            let crop = size.isEmpty ? nil : Crop(x: 0, y: 0, width: size[0], height: size[1], angle: 0)
            #expect(Edit.Crop(crop, isUndone: item["undone"].flag).rawValue == item["crop"].text, "\(item)")
        }
    }

    @Test func countsWhatWasDecided() throws {
        for item in try cases("decided") {
            let ids = (1...Int(item["photos"].number!)).map { "p\($0)" }
            var suggestion = Suggestion(id: "id", kind: .init(rawValue: item["kind"].text!)!, photos: ids, now: 0, device: "test")
            for id in ids {
                suggestion = suggestion.developed(id, recipe: Recipe(balance: .none, style: StyleName.muted.style), now: 0)!
            }
            let keep = Set(item["keep"].texts), uncropped = Set(item["undone"].texts)
            #expect(Edit.decided(suggestion, keep: keep, uncropped: uncropped).isEmpty, "not shown yet")
            let edits = Edit.decided(suggestion.shown(now: 0)!, keep: keep, uncropped: uncropped)
            #expect(edits == item["edits"].array.map {
                Edit(style: "muted", light: .little, colour: .little, crop: .init(rawValue: $0[0].text!)!, series: $0[1].flag, kept: $0[2].flag)
            }, "\(item["name"])")
        }
    }

    @Test func asksOnce() throws {
        for item in try cases("ask") {
            let statistics = item["choice"].isNull ? Statistics() : Statistics().choosing(item["choice"].flag)
            #expect(statistics.shouldAsk(decisions: Int(item["decisions"].number!)) == item["ask"].flag, "\(item)")
        }
    }

    /// Each step is [what, day, photos waiting after it, whether they are due].
    @Test func countsOnlyAfterAYesAndSendsWeekly() throws {
        for item in try cases("steps") {
            var statistics = Statistics()
            var report: Report?
            for step in item["steps"].array {
                let now = Int64(step[1].number!) * 86_400
                switch step[0].text {
                case "yes": statistics = statistics.choosing(true)
                case "no": statistics = statistics.choosing(false)
                case "count": statistics = statistics.counting([edit], now: now)
                case "report": report = Report(statistics, platform: .iphone, app: "1.0")
                case "sent": statistics = statistics.sent(try #require(report), now: now)
                default: #expect(step[0].text == "wait")
                }
                #expect(Double(statistics.edits.map(\.count).reduce(0, +)) == step[2].number, "\(item["name"]) \(step)")
                #expect(statistics.isDue(now: now) == step[3].flag, "\(item["name"]) \(step)")
            }
        }
    }

    @Test func storesTheStatistics() throws {
        for stored in try cases("stored") {
            #expect(try JSON(encoding: stored.decoded(Statistics.self)) == stored)
        }
    }

    @Test func sendsExactlyThis() throws {
        for report in try cases("reports") { #expect(try JSON(encoding: report.decoded(Report.self)) == report) }
        let statistics = Statistics().choosing(true).counting([edit], now: 0)
        #expect(try JSON(encoding: Report(statistics, platform: .iphone, app: "1.0")) == cases("reports")[0])
    }

    /// The website is tested with these reports, and refuses a whole report with a style it doesn't know.
    @Test func reportsHoldEveryStyle() throws {
        let styles = try cases("reports").flatMap { try $0.decoded(Report.self).edits.map(\.edit.style) }
        #expect(Set(styles) == Set(StyleName.allCases.map(\.rawValue)))
    }
}
