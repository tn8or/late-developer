import Foundation
import Testing
@testable import Rules

/// people.json. The Kotlin counterpart is AcquaintancesTest.kt.
struct AcquaintancesTests {
    @Test func looksAlike() throws {
        for item in try Shared.cases("people.json", "alike") {
            let answer = Likeness.find(
                item["look"].numbers.map(Float.init), kind: try #require(Sighting.Kind(rawValue: item["kind"].text!)),
                groups: item["groups"].object.mapValues { $0.array.map { $0.numbers.map(Float.init) } },
                owners: item["owners"].object.compactMapValues(\.text)
            )
            let expected: Likeness.Answer = switch item["is"].text! {
            case "new": .new
            case "unsure": .unsure
            case let group: .group(group)
            }
            #expect(answer == expected, "\(item["name"])")
        }
    }

    /// In the data someone's id is the name they got first, and g1-2 is the second one seen in group g1.
    @Test func knowsPeopleAndAnimals() throws {
        for item in try Shared.cases("people.json", "knowing") {
            var all = Acquaintances()
            if !item["off"].flag { all.turnOn() }
            for (group, seen) in item["seen"].object {
                let kind = try #require(Sighting.Kind(rawValue: seen.texts[0]))
                for (i, photo) in seen.texts.dropFirst().enumerated() {
                    all.add(Sighting(id: "\(group)-\(i + 1)", photo: photo, kind: kind, group: group))
                }
            }
            for step in item["steps"].array {
                let what = step.array.count > 1 ? step[1].text! : ""
                let only = step.array.last!.array.isEmpty ? nil : Set(step.array.last!.texts)
                switch step[0].text! {
                case "on": all.turnOn()
                case "off": all.turnOff()
                case "name": all.name(group: what, step[2].text!, id: step[2].text!, only: only)
                case "join": all.join(group: what, to: step[2].text!, only: only)
                case "leave": all.leave(group: what, only: only)
                case "wrong": all.notThem(sighting: what, step[2].text!)
                case "right": all.isThem(sighting: what, step[2].text!)
                case "notNow": all.notNow(group: what, today: 100)
                case "never": all.neverAsk(group: what)
                case "regroup": all.regroup(step[2].object.compactMapValues(\.text), kind: Sighting.Kind(rawValue: what)!)
                case "forget": all.forget(what)
                case "forgetForGood": all.forget(what, never: true)
                case "remove": all.remove(photo: what)
                case "hide": all.hide(what, true)
                case "show": all.hide(what, false)
                case "rename": all.rename(what, to: step[2].text!)
                case let step: Issue.record("unknown step \(step)")
                }
            }
            all = try JSON(encoding: all).decoded(Acquaintances.self)
            let name = "\(item["name"])"
            if let ask = item.object["ask"] { #expect(all.toAskAbout(today: 100).first == ask.text, "\(name)") }
            if let ask = item.object["askByItself"] { #expect(all.toAskAbout(today: 100, byItself: true).first == ask.text, "\(name)") }
            if let ask = item.object["askAll"] { #expect(all.toAskAbout(today: 100) == ask.texts, "\(name)") }
            for (days, ask) in item["askLater"].object { #expect(all.toAskAbout(today: 100 + Int64(days)!, byItself: true).first == ask.text, "\(name)") }
            for before in item["before"].array {
                let finds = before["finds"].array.map { Set($0.texts) }, today = Int64(before["day"].number ?? 100)
                #expect(all.toAskBefore(finds, today: today) == before["ask"].texts, "\(name)")
                #expect(finds.map { all.mustWait($0, today: today) } == before["wait"].array.map(\.flag), "\(name)")
            }
            for (sighting, who) in item["who"].object { #expect(all.who(sighting)?.name == who.text, "\(name): \(sighting)") }
            for (group, names) in item["choices"].object { #expect(all.choices(for: group).map(\.name) == names.texts, "\(name)") }
            for (group, names) in item["likely"].object { #expect(all.likely(for: group).map(\.name) == names.texts, "\(name)") }
            for (photo, names) in item["named"].object {
                let corrected = item["corrected"].object.compactMapValues(\.text)
                #expect(all.named(in: photo, corrected: corrected).map { ($0.isCorrected ? "not " : "") + $0.someone.name } == names.texts, "\(name)")
            }
            for (photo, strangers) in item["strangers"].object {
                let corrected = item["corrected"].object.compactMapValues(\.text)
                #expect(all.strangers(in: photo, corrected: corrected).map { [$0.sighting] + $0.likely.map(\.name) } == strangers.array.map(\.texts), "\(name)")
            }
            for (group, ids) in item["unnamed"].object { #expect(all.unnamed(in: group).map(\.id) == ids.texts, "\(name)") }
            if !item["with"].isNull { #expect(all.company(in: item["with"]["photos"].texts).map(\.name) == item["with"]["names"].texts, "\(name)") }
            if !item["hidden"].isNull { #expect(all.hiddenPhotos == Set(item["hidden"].texts), "\(name)") }
        }
    }
}
