import Testing
@testable import Rules

/// The Kotlin counterpart is ChangeTest.kt.
struct ChangeTests {
    @Test func tellsWhetherACopyIsAnythingNew() throws {
        for item in try Shared.cases("change.json", "changes") {
            let original = picture(width: 300, height: 200, stripes: item["stripes"].number.map { Int($0) })
            let recipe = Recipe(
                balance: item["balance"].isNull ? .none : try item["balance"].decoded(Balance.self),
                style: StyleName(rawValue: item["style"].text!)?.style ?? Style(name: "neutral", curve: [0, 0.25, 0.5, 0.75, 1], saturation: 1, warmth: 0),
                crop: item["crop"].isNull ? nil : try item["crop"].decoded(Crop.self),
                touch: item["touch"].isNull ? nil : try item["touch"].decoded(Touch.self),
                moment: item["moment"].number
            )
            #expect(Change.isEnough(from: original, by: recipe) == item["enough"].flag, "\(item["name"])")
            if let expected = item["amount"].number {
                let amount = Change.amount(from: original, by: recipe)
                #expect(abs(amount - expected) <= 0.02, "\(item["name"]) gave \(amount)")
            }
        }
    }
}
