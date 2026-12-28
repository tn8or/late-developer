import Foundation
import Testing
@testable import Rules

/// The Kotlin counterpart is SharedRulesTest.kt.
struct SharedRulesTests {
    @Test func proposals() throws {
        #expect(try Shared.read("proposals.json").object.compactMapValues(\.number) == Proposals.all)
    }

    // basics.json

    @Test func randomNumbers() throws {
        for item in try Shared.cases("basics.json", "random") {
            var random = SeededRandom(seed: UInt64(item["seed"].number!))
            for bits in item["first"].texts { #expect(random.nextBits() == UInt64(bits, radix: 16)) }
        }
    }

    @Test func calendarDays() throws {
        for item in try Shared.cases("basics.json", "days") {
            let moment = try #require(item["at"].moment)
            #expect(Double(moment.day) == item["day"].number)
            #expect([moment.date.year, moment.date.month, moment.date.day].map(Double.init) == item["date"].numbers)
        }
    }

    @Test func sameWeekInAnEarlierYear() throws {
        for item in try Shared.cases("basics.json", "sameWeek") {
            let day = try #require(item["day"].moment), today = try #require(item["today"].moment)
            #expect(day.isSameWeekEarlier(than: today) == item["same"].flag, "\(item)")
        }
    }

    @Test func rankings() throws {
        for item in try Shared.cases("basics.json", "ranks") {
            #expect(ranks(item["scores"].numbers) == item["ranks"].numbers)
        }
    }

    @Test func nearDuplicates() throws {
        for item in try Shared.cases("basics.json", "duplicates") {
            func photo(_ key: String) throws -> PhotoFacts {
                PhotoFacts(id: key, taken: try #require(item[key][0].moment), look: item[key][1].text.flatMap { UInt64($0, radix: 16) })
            }
            #expect(try photo("a").isNearDuplicate(of: photo("b")) == item["same"].flag, "\(item["name"])")
        }
    }

    // picking.json

    @Test func picksOnePhoto() throws {
        for item in try Shared.cases("picking.json", "single") {
            var random = SeededRandom(seed: UInt64(item["seed"].number!))
            let pick = Picker.single(try photos(item["photos"]), now: try #require(item["now"].moment), taste: Taste(), random: &random)
            #expect(pick?.photo == item["pick"]["id"].text, "\(item["name"])")
            #expect(pick?.reason.rawValue == item["pick"]["reason"].text, "\(item["name"])")
        }
    }

    @Test func reasonsFitThePhotoAndComeAsOftenAsTheyShould() throws {
        for item in try Shared.cases("picking.json", "always") {
            let library = try photos(item["photos"]), now = try #require(item["now"].moment)
            let seeds = Int(item["seeds"].number!)
            let picks = (1...seeds).compactMap { seed in
                var random = SeededRandom(seed: UInt64(seed))
                return Picker.single(library, now: now, taste: Taste(), random: &random)
            }
            #expect(picks.count == seeds)
            for pick in picks { #expect(item["allowed"][pick.reason.rawValue].texts.contains(pick.photo), "\(pick)") }
            for (reason, range) in item["share"].object {
                let share = Double(picks.count { $0.reason.rawValue == reason }) / Double(seeds)
                #expect(share >= range.numbers[0] && share <= range.numbers[1], "\(reason) \(share)")
            }
        }
    }

    @Test func mixesSeriesAndSinglePhotos() throws {
        for item in try Shared.cases("picking.json", "next") {
            let library = try photos(item["photos"]), now = try #require(item["now"].moment)
            let seeds = Int(item["seeds"].number!)
            let plans = (1...seeds).compactMap { seed in
                var random = SeededRandom(seed: UInt64(seed))
                return Picker.next(library, now: now, taste: Taste(), random: &random)
            }
            let kinds = item["kinds"].object
            #expect(Set(plans.map(\.kind.rawValue)) == Set(kinds.keys), "\(item["name"])")
            for (kind, range) in kinds {
                let share = Double(plans.count { $0.kind.rawValue == kind }) / Double(seeds)
                #expect(share >= range.numbers[0] && share <= range.numbers[1], "\(item["name"]) \(kind) \(share)")
            }
            for plan in plans { #expect(plan.kind == .single ? plan.photos.count == 1 : plan.photos.count >= Proposals.seriesMin, "\(plan)") }
        }
    }

    @Test func seriesShare() throws {
        for item in try Shared.cases("picking.json", "seriesShare") {
            #expect(abs(Picker.seriesShare(taste(item["weights"])) - item["share"].number!) < 1e-9)
        }
    }

    @Test func learnsFromWhatIsKept() throws {
        for item in try Shared.cases("picking.json", "learning") {
            let learned = item["events"].array.reduce(taste(item["start"])) { taste, event in
                taste.after(event.texts[0], kept: event.texts[1] == "kept")
            }
            #expect(try item["weights"].isSame(as: JSON(encoding: learned.weights)), "\(learned)")
        }
    }

    @Test func startsFromTheNewPhotos() throws {
        for item in try Shared.cases("picking.json", "new") {
            let library = try photos(item["photos"]), now = try #require(item["now"].moment), since = try #require(item["since"].moment).seconds
            #expect(Picker.new(library, since: since, now: now)?.photo == item["pick"].text, "\(item["name"])")
            var random = SeededRandom(seed: 1)
            let plan = Picker.next(library, now: now, since: since, taste: Taste(), random: &random)
            if let pick = item["pick"].text { #expect(plan?.photos == [pick]) }
        }
    }

    // darkroom-time.json

    @Test func givesEachFindItsTime() throws {
        for item in try Shared.cases("darkroom-time.json", "next") {
            let (finds, taken) = try finds(item["finds"])
            let next = DarkroomTime.next(finds, now: try #require(item["now"].moment)) { taken[$0.id] }
            #expect(next?.suggestion.id == item["next"].text, "\(item["name"])")
            #expect(next?.opens == item["opens"].moment?.seconds, "\(item["name"])")
        }
    }

    @Test func hangsTheNextOnesUpToDry() throws {
        for item in try Shared.cases("darkroom-time.json", "line") {
            let (finds, taken) = try finds(item["finds"])
            let line = DarkroomTime.line(finds, now: try #require(item["now"].moment)) { taken[$0.id] }
            #expect(line.map(\.suggestion.id) == item["line"].array.compactMap { $0["id"].text }, "\(item["name"])")
            for (hanging, expected) in zip(line, item["line"].array) {
                let clarity = try #require(expected["clarity"].number)
                #expect(abs(hanging.clarity - clarity) < 1e-5, "\(item["name"])")
            }
        }
    }

    @Test func knowsWhichPhotosAreNew() throws {
        for item in try Shared.cases("darkroom-time.json", "newSince") {
            let (finds, taken) = try finds(item["finds"])
            #expect(DarkroomTime.newSince(finds) { taken[$0.id] } == item["since"].moment?.seconds, "\(item["name"])")
        }
    }

    private func finds(_ items: JSON) throws -> ([Suggestion], [String: Int64]) {
        var taken: [String: Int64] = [:]
        let finds = try items.array.map { item in
            let id = try #require(item["id"].text), made = try #require(item["made"].moment).seconds
            taken[id] = item["taken"].moment?.seconds
            var find = Suggestion(id: id, kind: item["kind"].text.flatMap(Suggestion.Kind.init) ?? .single, photos: [id], now: made, device: "phone")
            if item["state"].text == "undeveloped" { return find }
            find = try #require(find.developed(id, recipe: Recipe(balance: .none, style: StyleName.muted.style), now: made))
            if let shown = item["shown"].moment?.seconds { find = try #require(find.shown(now: shown)) }
            if item["state"].text == "rejected" { find = try #require(find.decided(keep: [], now: find.shownAt!)) }
            return find
        }
        return (finds, taken)
    }

    // series.json

    @Test func findsSeries() throws {
        for item in try Shared.cases("series.json", "find") {
            let found = SeriesFinder.find(try photos(item["photos"]), now: try #require(item["now"].moment))
            #expect(found.map(\.kind.rawValue) == item["series"].array.compactMap { $0["kind"].text }, "\(item["name"])")
            #expect(found.map { $0.photos.map(\.id) } == item["series"].array.map { $0["photos"].texts }, "\(item["name"])")
        }
    }

    @Test func choosesTheSeriesPhotos() throws {
        for item in try Shared.cases("series.json", "choose") {
            let chosen = SeriesFinder.choose(try photos(item["photos"]), likeness: likeness(item))?.map(\.id)
            if let count = item["count"].number { #expect(chosen?.count == Int(count), "\(item["name"])") }
            if !item["includes"].isNull {
                #expect(Set(chosen ?? []).isSuperset(of: item["includes"].texts), "\(item["name"]) \(chosen ?? [])")
                #expect(Set(chosen ?? []).isDisjoint(with: item["excludes"].texts), "\(item["name"]) \(chosen ?? [])")
            } else {
                #expect(chosen == (item["chosen"].isNull ? nil : item["chosen"].texts), "\(item["name"])")
            }
        }
    }

    @Test func measuresWhatIsAlike() throws {
        for item in try Shared.cases("series.json", "limit") {
            // One number for each photo, a day and a bit apart.
            let described = item["numbers"].numbers.enumerated().map { (taken: Moment(seconds: Int64($0) * 90_000), description: [Float($1)]) }
            let limit = PictureLikeness.limit(of: described)
            #expect(limit == nil ? item["limit"].isNull : abs(limit! - item["limit"].number!) < 1e-4, "\(item["name"]) \(limit ?? -1)")
        }
    }

    // developing.json

    @Test func measures() throws {
        for item in try Shared.cases("developing.json", "measure") {
            let expected = try measured(item["measured"]).values
            let actual = Measured(pixels: item["pixels"].array.map(\.colour)).values
            #expect(zip(expected, actual).allSatisfy { abs($0 - $1) <= 1e-4 }, "\(item["name"]) \(actual)")
        }
    }

    @Test func choosesAStyle() throws {
        for item in try Shared.cases("developing.json", "style") {
            let style = StyleName.choose(try item["measured"].array.map(measured), hasFaces: item["faces"].flag, taste: taste(item["weights"]))
            #expect(style.rawValue == item["style"].text, "\(item["name"])")
        }
    }

    @Test func choosesStylesForASeries() throws {
        for item in try Shared.cases("developing.json", "seriesStyles") {
            let styles = StyleName.chooseSeries(
                try item["measured"].array.map(measured), hasFaces: item["faces"].flag, taste: taste(item["weights"]),
                colour: item["colour"].text.flatMap(StyleName.init)
            )
            #expect(styles.map(\.rawValue) == item["styles"].texts, "\(item["name"])")
        }
    }

    @Test func aSeriesIsOneAnswerForEachStyle() throws {
        for item in try Shared.cases("buffer.json", "styleAnswers") {
            let answers = Taste.answers(item["photos"].array.map { ($0.texts[0], $0.texts[1] == "kept") })
            #expect(answers.map { [$0.style, $0.kept ? "kept" : "rejected"] } == item["answers"].array.map(\.texts), "\(item["name"])")
        }
    }

    @Test func balances() throws {
        for item in try Shared.cases("developing.json", "balance") {
            let balance = Balance(for: try measured(item["measured"]), faces: item["faces"].numbers, style: style(item["style"]))
            #expect(try item["balance"].isSame(as: JSON(encoding: balance)), "\(item["name"]) \(balance)")
        }
    }

    @Test func measuresTheLightOfAFace() throws {
        for item in try Shared.cases("developing.json", "faceLight") {
            let size = item["size"].numbers.map { Int($0) }
            let picture = Picture(width: size[0], height: size[1], rgba: item["greys"].numbers.flatMap { [UInt8($0), UInt8($0), UInt8($0), 255] })
            let light = picture.light(ofFace: try #require(item["face"].box))
            #expect(abs(light - item["light"].number!) < 1e-9, "\(item["name"]) \(light)")
        }
    }

    /// Half a stop in the original's light, whatever the colour of the skin and however dark the photo.
    @Test func noFaceIsLiftedMoreThanHalfAStop() throws {
        for item in try Shared.cases("developing.json", "balance") {
            for (face, style) in stride(from: 0.04, through: 1, by: 0.04).flatMap({ face in StyleName.allCases.map { (face, $0.style) } }) {
                var balance = Balance(for: try measured(item["measured"]), faces: [face], style: style)
                (balance.red, balance.blue) = (1, 1)
                let after = Developer(balance: balance, style: style).develop(red: face, green: face, blue: face, extraStops: 0).1
                #expect(toLight(after) <= toLight(face) * pow(2, 0.5) + 1e-3, "\(item["name"]) \(style.name) \(face) \(after)")
            }
        }
    }

    /// Not even in front of a bright window, where the photo comes down and the curve makes what is dark darker.
    @Test func noDarkFaceGetsDarker() throws {
        for item in try Shared.cases("developing.json", "balance") {
            for (face, style) in stride(from: 0.04, through: 0.4, by: 0.04).flatMap({ face in StyleName.allCases.map { (face, $0.style) } }) {
                var balance = Balance(for: try measured(item["measured"]), faces: [face], style: style)
                (balance.red, balance.blue) = (1, 1)
                let after = Developer(balance: balance, style: style).develop(red: face, green: face, blue: face, extraStops: 0).1
                #expect(after >= face - 1e-3, "\(item["name"]) \(style.name) \(face) \(after)")
            }
        }
    }

    /// The styles' curves make light faces lighter and dark ones darker, so the limit must take them into account.
    @Test func darkAndLightFacesAreLiftedAlikeInADarkPhoto() throws {
        let dark = try measured(#require(try Shared.cases("developing.json", "balance").first { $0["name"].text == "dark skin in a dark photo stays dark" })["measured"])
        for style in StyleName.allCases.map(\.style) {
            for face in stride(from: 0.15, through: 0.6, by: 0.05) {
                let after = Developer(balance: Balance(for: dark, faces: [face], style: style), style: style)
                    .develop(red: face, green: face, blue: face, extraStops: 0).1
                let stops = log2(toLight(after) / toLight(face))
                #expect(abs(stops - 0.5) < 0.01, "\(style.name) \(face) \(stops)")
            }
        }
    }

    @Test func developsColours() throws {
        for item in try Shared.cases("developing.json", "colours") {
            let developer = Developer(
                balance: try item["recipe"]["balance"].decoded(Balance.self), style: try item["recipe"]["style"].decoded(Style.self)
            )
            for (from, to) in zip(item["in"].array, item["out"].array) {
                #expect(isNear(developer.develop(from.colour), to.colour), "\(item["name"]) \(from.colour)")
            }
        }
    }

    @Test func stylesLookTheSame() throws {
        let cases = try Shared.cases("developing.json", "styles")
        #expect(cases.compactMap { $0["name"].text } == StyleName.allCases.map(\.rawValue))
        for item in cases {
            let name = try #require(item["name"].text.flatMap(StyleName.init))
            let developer = Developer(balance: .none, style: name.style)
            #expect(item["in"].array.count == item["out"].array.count)
            for (from, to) in zip(item["in"].array, item["out"].array) {
                let actual = developer.develop(from.colour)
                #expect(isNear(actual, to.colour), "\(name) \(from.colour) gave \(actual)")
            }
        }
    }

    // pictures.json

    @Test func drawsTheSamePicture() throws {
        for item in try Shared.cases("pictures.json", "pictures") {
            let width = Int(item["size"].numbers[0]), height = Int(item["size"].numbers[1])
            let stripes = item["stripes"].number.map { Int($0) }
            let neutral = Style(name: "neutral", curve: [0, 0.25, 0.5, 0.75, 1], saturation: 1, warmth: 0)
            let recipe = Recipe(
                balance: item["balance"].isNull ? .none : try item["balance"].decoded(Balance.self),
                style: StyleName(rawValue: item["style"].text!)?.style ?? neutral,
                crop: item["crop"].isNull ? nil : try item["crop"].decoded(Crop.self),
                touch: item["touch"].isNull ? nil : try item["touch"].decoded(Touch.self)
            )
            let renderer = Renderer(picture(width: width, height: height, stripes: stripes), recipe, depth: depth(item))
            let result = renderer.picture()
            #expect(renderer.rows(0..<10) + renderer.rows(10..<renderer.height) == result.rgba, "\(item["name"]) in strips")
            #expect([result.width, result.height].map(Double.init) == item["out"].numbers, "\(item["name"])")
            #expect(!item["samples"].array.isEmpty)
            for sample in item["samples"].array {
                let start = (Int(sample[1].number!) * result.width + Int(sample[0].number!)) * 4
                let p = result.rgba[start..<start + 4].map(Int.init)
                let actual = Colour(red: p[0], green: p[1], blue: p[2])
                #expect(isNear(actual, sample[2].colour, within: 2), "\(item["name"]) \(sample[2].colour) gave \(actual)")
            }
        }
    }

    @Test func theColourTableIsCloseToTheExactColours() {
        var random = SeededRandom(seed: 1)
        // A dark photo, and the haziest a photo can be. Haze that thick leaves no more shadows than this.
        let balances = [
            Balance(exposure: 0.5, shadows: 0.6, red: 0.95, green: 1, blue: 1.05),
            Balance(exposure: 0.5, shadows: 0.36, red: 0.95, green: 1, blue: 1.05, haze: 0.08, colour: 1.35),
            Balance(exposure: 0.5, shadows: 0.6, red: 0.95, green: 1, blue: 1.05, colour: 1.35, skin: 1),
        ]
        for (style, balance) in StyleName.allCases.flatMap({ style in balances.map { (style, $0) } }) {
            let developer = Developer(balance: balance, style: style.style)
            let table = ColourTable(developer)
            for _ in 0..<5_000 {
                let colour = Colour(red: random.nextIndex(256), green: random.nextIndex(256), blue: random.nextIndex(256))
                let (red, green, blue) = table.at(Float(colour.red), Float(colour.green), Float(colour.blue))
                let actual = Colour(red: Int(red), green: Int(green), blue: Int(blue))
                #expect(isNear(actual, developer.develop(colour), within: 2), "\(style) \(colour) gave \(actual)")
            }
        }
    }

    // cropping.json

    @Test func crops() throws {
        for item in try Shared.cases("cropping.json", "crop") {
            let crop = Cropper.choose(scene(item), turned: item["turned"].isNull ? nil : scene(item["turned"]))
            #expect(try item["crop"].isSame(as: crop.map { try JSON(encoding: $0) } ?? .null), "\(item["name"]) \(String(describing: crop))")
            if item["area"].isNull { continue }
            let found = try #require(crop, "\(item["name"])")
            let frame = Box(x: found.x, y: found.y, width: found.width, height: found.height)
            #expect(frame.area >= item["area"].numbers[0] && frame.area <= item["area"].numbers[1], "\(item["name"]) \(found)")
            #expect(abs(found.width - found.height) < 1e-3, "\(item["name"]) keeps its shape")
            for box in item["contains"].array.compactMap(\.box) { #expect(frame.contains(box), "\(item["name"]) \(found)") }
            for box in item["excludes"].array.compactMap(\.box) { #expect(!frame.overlaps(box), "\(item["name"]) \(found)") }
        }
    }

    @Test func knowsWhereEachPointComesFrom() throws {
        for item in try Shared.cases("cropping.json", "source") {
            let size = item["size"].numbers
            let geometry = Geometry(
                width: size[0], height: size[1],
                crop: item["crop"].isNull ? nil : try item["crop"].decoded(Crop.self),
                touch: item["touch"].isNull ? nil : try item["touch"].decoded(Touch.self)
            )
            for pair in item["points"].array {
                let source = geometry.source(of: pair[0].point), expected = pair[1].point
                #expect(abs(source.x - expected.x) < 1e-4 && abs(source.y - expected.y) < 1e-4, "\(item["name"]) \(source)")
            }
        }
    }

    @Test func lightFadesOutFromTheSubject() throws {
        for item in try Shared.cases("cropping.json", "light") {
            let size = item["size"].numbers
            let geometry = Geometry(width: size[0], height: size[1], crop: nil, touch: try item["touch"].decoded(Touch.self))
            for pair in item["stops"].array {
                #expect(abs(geometry.extraStops(at: pair[0].point) - pair[1].number!) < 1e-4, "\(pair)")
            }
        }
    }

    // level.json

    @Test func findsHowMuchAPhotoLeans() throws {
        for item in try Shared.cases("level.json", "level") {
            let lean = Level.of(drawing(item))
            if let expected = item["lean"].number {
                #expect(abs(expected - (lean ?? 99)) < 0.01, "\(item["name"]) \(String(describing: lean))")
            } else {
                #expect(lean == nil, "\(item["name"])")
            }
        }
    }

    // touches.json

    @Test func givesATouchOnlyWhereItSuits() throws {
        for item in try Shared.cases("touches.json", "choose") {
            let picture = picture(width: 160, height: 120, stripes: item["stripes"].number.map { Int($0) })
            let touch = Touch.choose(for: scene(item), picture: picture, depth: depth(item))
            #expect(try item["touch"].isSame(as: touch.map { try JSON(encoding: $0) } ?? .null), "\(item["name"]) \(String(describing: touch))")
        }
    }

    @Test func aFlatAnswerIsNoDepth() { #expect(Depth(width: 2, height: 1, answer: [0, 0]) == nil) }

    // recipes.json

    @Test func storesAndReadsSuggestions() throws {
        for stored in try Shared.cases("recipes.json", "roundTrip") {
            let read = try #require(try Suggestion.decode(stored.data))
            let written = try JSONDecoder().decode(JSON.self, from: read.encoded())
            #expect(stored.isSame(as: written), "\(written)")
        }
    }

    @Test func readsRecipesFromBeforeHazeAndColour() throws {
        let file = try Shared.read("recipes.json")
        let read = try file["olderBalance"].decoded(Balance.self)
        #expect(try file["olderBalanceRead"].isSame(as: JSON(encoding: read)))
    }

    @Test func readsPastFieldsItDoesNotKnow() throws {
        #expect(try Suggestion.decode(Shared.read("recipes.json")["newerField"].data)?.id == "c3")
    }

    @Test func leavesNewerVersionsAlone() throws {
        #expect(try Suggestion.decode(Shared.read("recipes.json")["tooNew"].data) == nil)
    }

    // buffer.json

    @Test func suggestionsMoveOnlyWhereTheyMay() throws {
        let crop = Crop(x: 0.1, y: 0.1, width: 0.8, height: 0.8, angle: 0)
        let recipe = Recipe(balance: .none, style: StyleName.muted.style, crop: crop)
        for item in try Shared.cases("buffer.json", "steps") {
            let ids = (1...Int(item["photos"].number!)).map { "p\($0)" }
            var suggestion = Suggestion(id: "id", kind: ids.count == 1 ? .single : .trip, photos: ids, now: 0, device: "test")
            for step in item["steps"].array {
                let now = Int64(step[1].number!) * 86_400
                let parts = step[0].text!.split(separator: ":", omittingEmptySubsequences: false)
                let names = parts.count > 1 ? parts[1].split(separator: ",").map(String.init) : nil
                let next: Suggestion? = switch parts[0] {
                case "develop": (names ?? ids).reduce(suggestion) { $0?.developed($1, recipe: recipe, now: now) }
                case "show": suggestion.shown(now: now)
                case "keep": suggestion.decided(keep: Set(names ?? []), now: now)
                case "saved": suggestion.saved(now: now)
                case "undo": suggestion.undone(now: now)
                case "expire": suggestion.expired(now: now)
                case "uncrop": suggestion.cropped(names![0], to: nil, now: now)
                case "crop": suggestion.cropped(names![0], to: crop, now: now)
                default: throw CocoaError(.coderInvalidValue)
                }
                #expect(next?.state.rawValue == step[2].text, "\(item["name"]) \(step)")
                if let next {
                    suggestion = next
                    #expect(suggestion.changedAt == now)
                }
            }
            if !item["kept"].isNull { #expect(suggestion.photos.filter { $0.kept == true }.map(\.photo) == item["kept"].texts, "\(item["name"])") }
            if !item["recipes"].isNull { #expect(suggestion.photos.filter { $0.recipe != nil }.map(\.photo) == item["recipes"].texts, "\(item["name"])") }
            if !item["cropped"].isNull { #expect(suggestion.photos.filter { $0.recipe?.crop != nil }.map(\.photo) == item["cropped"].texts, "\(item["name"])") }
            if !item["left"].isNull { #expect(suggestion.photos.map(\.photo) == item["left"].texts, "\(item["name"])") }
        }
    }

    @Test func suggestsAgainOnlyWhenNobodyAnswered() throws {
        for item in try Shared.cases("buffer.json", "suggestAgain") {
            var suggestion = Suggestion(id: "id", kind: .single, photos: ["p"], now: 0, device: "test")
            suggestion.state = try #require(item["state"].text.flatMap(Suggestion.State.init))
            suggestion.decidedAt = 0
            #expect(suggestion.maySuggestAgain(now: Int64(item["days"].number!) * 86_400) == item["again"].flag, "\(item)")
        }
    }

    @Test func roomInTheBuffer() throws {
        for pair in try Shared.cases("buffer.json", "room") {
            let waiting = Suggestion(id: "id", kind: .single, photos: ["p"], now: 0, device: "test")
            var shown = waiting
            shown.state = .shown
            let asked = Suggestion(id: "id", kind: .asked, photos: ["p"], now: 0, device: "test")
            #expect(Suggestion.hasRoom(in: Array(repeating: waiting, count: Int(pair[0].number!)) + [shown, asked]) == pair[1].flag, "\(pair)")
        }
    }

    @Test func learnsOnlyTheStyleFromWhatTheUserPicked() throws {
        for item in try Shared.cases("buffer.json", "learns") {
            let kind = try #require(item["kind"].text.flatMap(Suggestion.Kind.init))
            #expect(Taste.keys(kind, style: item["style"].text, reason: item["reason"].text) == item["keys"].texts, "\(item)")
        }
    }

    // telling.json

    @Test func notifiesAtMostOnceADayAndNeverAtNight() throws {
        for item in try Shared.cases("telling.json", "notify") {
            let time = Notifier.time(now: try #require(item["now"].moment), lastNotified: item["last"].moment?.seconds, hasSomethingReady: item["ready"].flag)
            #expect(time == item["at"].moment?.seconds, "\(item["name"])")
        }
    }

    private let languages: [(Language, String)] = [(.english, "text"), (.danish, "danish")]

    @Test func saysWhatItFound() throws {
        for item in try Shared.cases("telling.json", "found") {
            for (language, expected) in languages {
                let text = Caption.found(
                    try #require(item["kind"].text.flatMap(Suggestion.Kind.init)), taken: try #require(item["taken"].moment), now: try #require(item["now"].moment),
                    count: Int(item["count"].number!), place: item["place"].text, people: item["people"].isNull ? [] : item["people"].texts, in: language
                )
                #expect(text == item[expected].text)
            }
        }
    }

    @Test func saysWhatItDid() throws {
        for item in try Shared.cases("telling.json", "done") {
            let recipe = try toldRecipe(item["recipe"])
            for (language, expected) in languages {
                #expect(Caption.done(recipe, in: language) == item[expected].text, "\(item["name"])")
            }
        }
    }

    @Test func saysTheSameInSeveralWays() throws {
        for item in try Shared.cases("telling.json", "wordings") {
            let recipe = try toldRecipe(item["recipe"])
            for (language, expected) in languages {
                let wordings = item[expected].texts
                #expect(Set(wordings).count == wordings.count)
                for (turn, text) in wordings.enumerated() { #expect(Caption.done(recipe, turn: turn, in: language) == text) }
                #expect(Caption.done(recipe, turn: wordings.count, in: language) != wordings.last)
            }
        }
    }

    @Test func takesTurnsInTheOrderPhotosAreShown() throws {
        let recipe = Recipe(balance: .none, style: StyleName.muted.style)
        for item in try Shared.cases("telling.json", "turns") {
            let ids = ["a", "b", "c", "d"]
            var all: [Suggestion] = []
            for each in item["suggestions"].array {
                let photos = (1...Int(each["photos"].number!)).map(String.init)
                var suggestion = Suggestion(id: try #require(each["id"].text), kind: .trip, photos: photos, now: 0, device: "phone")
                for photo in photos { suggestion = try #require(suggestion.developed(photo, recipe: recipe, now: 0)) }
                if let shown = each["shown"].number { suggestion = try #require(suggestion.shown(now: Int64(shown))) }
                all.append(suggestion)
            }
            for id in ids {
                let turns = item["turns"][id].array.map { Int($0.number!) }
                if turns.isEmpty { continue }
                let suggestion = try #require(all.first { $0.id == id })
                #expect(suggestion.photos.map { Caption.turn(of: $0.photo, in: suggestion, among: all) } == turns, "\(item["name"])")
            }
        }
    }

    private func toldRecipe(_ r: JSON) throws -> Recipe {
        let side = (r["area"].number ?? 1).squareRoot()
        return Recipe(
            balance: Balance(exposure: r["exposure"].number ?? 0, shadows: r["shadows"].number ?? 0, red: 1, green: 1, blue: 1, haze: r["haze"].number ?? 0, clarity: r["clarity"].number ?? 0),
            style: try #require(StyleName(rawValue: r["style"].text ?? "muted")).style,
            crop: r["angle"].number.map { Crop(x: 0, y: 0, width: side, height: side, angle: $0) },
            touch: r["touch"].text.flatMap(Touch.Kind.init).map { Touch(kind: $0, strength: 0.3) },
            moment: r["moment"].number
        )
    }

    @Test func saysHowManyAreReady() throws {
        for pair in try Shared.cases("telling.json", "ready") {
            #expect(Caption.ready(Int(pair[0].number!), in: .english) == pair[1].text)
            #expect(Caption.ready(Int(pair[0].number!), in: .danish) == pair[2].text)
        }
    }
}

@Test func noStyleLeavesEveryGreyAsItIs() {
    let greys = Picture(width: 256, height: 1, rgba: (0..<256).flatMap { [UInt8($0), UInt8($0), UInt8($0), 255] })
    #expect(Renderer(greys, Recipe(balance: .none, style: .none)).picture().rgba == greys.rgba)
}
