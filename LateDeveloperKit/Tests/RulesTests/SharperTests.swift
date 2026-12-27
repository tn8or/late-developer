import Testing
@testable import Rules

/// The Kotlin counterpart is SharperTest.kt.
struct SharperTests {
    @Test func choosesASharperMoment() throws {
        for item in try Shared.cases("sharper.json", "choosing") {
            let frames = try item["frames"].array.map(frame)
            #expect(try Sharper.choose(insteadOf: frame(item["photo"]), among: frames) == item["chosen"].number.map { Int($0) }, "\(item["name"])")
        }
    }

    @Test func opensTheVideoOnlyWhenItCanHelp() throws {
        for item in try Shared.cases("sharper.json", "seeking") {
            #expect(try Sharper.isWorthSeeking(shaken: #require(item["shaken"].number)) == item["worth"].flag, "\(item)")
        }
    }

    private func frame(_ item: JSON) throws -> Sharper.Frame {
        try Sharper.Frame(
            fromPhoto: #require(item[0].number), shaken: #require(item[1].number),
            look: #require(item[2].text.flatMap { UInt64($0, radix: 16) }), faces: Sharper.Faces(item[3].array.map { Box(x: $0[0].number!, y: $0[1].number!, width: $0[2].number!, height: $0[3].number!) })
        )
    }
}
