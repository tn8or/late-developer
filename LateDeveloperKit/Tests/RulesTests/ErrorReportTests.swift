import Foundation
import Testing
@testable import Rules

struct ErrorReportTests {
    /// The website is tested with these reports, and refuses anything else.
    @Test func sendsExactlyThis() throws {
        let reports = try Shared.cases("errors.json", "reports")
        for report in reports { #expect(try JSON(encoding: report.decoded(ErrorReport.self)) == report) }
        let text = try #require(reports[2]["text"].text)
        let made = ErrorReport(text, platform: .ipad, model: "iPad16,3", system: "27.2", app: "1.0", build: "136")
        #expect(try JSON(encoding: made) == reports[2])
    }

    @Test func theTextIsOneLineOfPlainLetters() throws {
        for item in try Shared.cases("errors.json", "text") {
            func text(_ key: String, _ times: String) throws -> String {
                String(repeating: try #require(item[key].text), count: Int(item[times].number ?? 1))
            }
            #expect(try ErrorReport.plain(text("from", "times")) == text("sent", "sentTimes"), "\(item["name"])")
        }
    }
}
