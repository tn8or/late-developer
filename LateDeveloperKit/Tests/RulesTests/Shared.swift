import Foundation
import Testing
@testable import Rules

/// The data in shared-tests/, which the Kotlin tests check too.
enum Shared {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // RulesTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // LateDeveloperKit
        .deletingLastPathComponent() // repository
        .appendingPathComponent("shared-tests")

    static func read(_ name: String) throws -> JSON {
        try JSONDecoder().decode(JSON.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    static func cases(_ name: String, _ key: String) throws -> [JSON] {
        let cases = try read(name)[key].array
        try #require(!cases.isEmpty)
        return cases
    }
}

enum JSON: Codable, Equatable {
    case null, bool(Bool), number(Double), string(String), list([JSON]), object([String: JSON])

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let bool = try? value.decode(Bool.self) { self = .bool(bool) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else if let string = try? value.decode(String.self) { self = .string(string) }
        else if let list = try? value.decode([JSON].self) { self = .list(list) }
        else { self = .object(try value.decode([String: JSON].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .bool(let bool): try value.encode(bool)
        case .number(let number): try value.encode(number)
        case .string(let string): try value.encode(string)
        case .list(let list): try value.encode(list)
        case .object(let object): try value.encode(object)
        }
    }

    init(encoding value: some Encodable) throws {
        self = try JSONDecoder().decode(JSON.self, from: JSONEncoder().encode(value))
    }

    subscript(key: String) -> JSON { object[key] ?? .null }
    subscript(index: Int) -> JSON { array[index] }
    var isNull: Bool { self == .null }
    var object: [String: JSON] { if case .object(let object) = self { object } else { [:] } }
    var array: [JSON] { if case .list(let list) = self { list } else { [] } }
    var text: String? { if case .string(let string) = self { string } else { nil } }
    var number: Double? { if case .number(let number) = self { number } else { nil } }
    var flag: Bool { self == .bool(true) }
    var numbers: [Double] { array.compactMap(\.number) }
    var texts: [String] { array.compactMap(\.text) }
    var data: Data { get throws { try JSONEncoder().encode(self) } }

    func decoded<T: Decodable>(_ type: T.Type) throws -> T { try JSONDecoder().decode(type, from: data) }

    var box: Box? {
        let n = numbers
        return n.count == 4 ? Box(x: n[0], y: n[1], width: n[2], height: n[3]) : nil
    }
    var colour: Colour { Colour(red: Int(numbers[0]), green: Int(numbers[1]), blue: Int(numbers[2])) }
    var point: Point { Point(x: numbers[0], y: numbers[1]) }

    var moment: Moment? {
        guard let text, let date = try? Date(text, strategy: .iso8601) else { return nil }
        let zone = text.suffix(6)
        let hours = Int(zone.dropFirst().prefix(2)) ?? 0, minutes = Int(zone.suffix(2)) ?? 0
        let offset = (hours * 3600 + minutes * 60) * (zone.first == "-" ? -1 : 1)
        return Moment(seconds: Int64(date.timeIntervalSince1970), offset: offset)
    }

    /// Same structure and text, and numbers within 0.0001.
    func isSame(as other: JSON) -> Bool {
        switch (self, other) {
        case (.number(let a), .number(let b)): abs(a - b) <= 1e-4
        case (.list(let a), .list(let b)): a.count == b.count && zip(a, b).allSatisfy { $0.isSame(as: $1) }
        case (.object(let a), .object(let b)): a.keys == b.keys && a.allSatisfy { $1.isSame(as: b[$0]!) }
        default: self == other
        }
    }
}

func photos(_ items: JSON) throws -> [PhotoFacts] {
    try items.array.flatMap { item in
        let start = try #require(item["at"].moment)
        let id = try #require(item["id"].text)
        let place = item["place"].numbers
        let flags = item["flags"].texts
        let count = item["repeat"]["count"].number.map { Int($0) }
        return (0..<(count ?? 1)).map { i in
            PhotoFacts(
                id: count == nil ? id : "\(id)-\(i + 1)",
                taken: Moment(seconds: start.seconds + Int64(i) * Int64(item["repeat"]["every"].number ?? 0), offset: start.offset),
                latitude: place.first,
                longitude: place.last,
                rank: item["rank"].number ?? 0.5,
                look: item["look"].text.flatMap { UInt64($0, radix: 16) },
                camera: item["camera"].text,
                faces: item["faces"].numbers,
                isScreenshot: flags.contains("screenshot"),
                isDocument: flags.contains("document"),
                isUnavailable: flags.contains("unavailable"),
                wasInSeries: flags.contains("inSeries"),
                mayJoinSeries: flags.contains("shownAlone"),
                isSeen: !flags.contains("unseen")
            )
        }
    }
}

/// Nil if the case has no `limit`.
func likeness(_ item: JSON) -> PictureLikeness? {
    guard let limit = item["limit"].number else { return nil }
    let described = item["photos"].array.map { ($0["id"].text!, $0["description"].numbers.map { Float($0) }) }
    return PictureLikeness(Dictionary(uniqueKeysWithValues: described), limit: limit)
}

func measured(_ json: JSON) throws -> Measured {
    func value(_ key: String) throws -> Double { try #require(json[key].number) }
    return Measured(
        p5: try value("p5"), p25: try value("p25"), p50: try value("p50"), p95: try value("p95"),
        saturation: try value("saturation"), red: try value("red"), green: try value("green"), blue: try value("blue")
    )
}

/// By name. The one that changes nothing if there is none.
func style(_ json: JSON) -> Style { json.text.flatMap(StyleName.init(rawValue:))?.style ?? .none }

func taste(_ json: JSON) -> Taste { Taste(weights: json.object.compactMapValues(\.number)) }

func scene(_ json: JSON) -> SceneFacts {
    let size = json["size"].isNull ? [4000, 3000] : json["size"].numbers
    return SceneFacts(
        width: size[0], height: size[1], horizon: json["horizon"].number, subject: json["subject"].box,
        people: json["people"].array.compactMap(\.box), faces: json["faces"].array.compactMap(\.box),
        upright: json["upright"].number, things: json["things"].array.compactMap(\.box),
        clutter: json["clutter"].array.compactMap(\.box), metres: json["metres"].number,
        isExact: json["exact"].number == 1
    )
}

/// A grey picture with bars, each [x, y, length, thickness, degrees from upright, grey], with soft edges.
func drawing(_ json: JSON) -> Picture {
    let width = Int(json["size"].numbers[0]), height = Int(json["size"].numbers[1])
    var grey = Array(repeating: json["grey"].number!, count: width * height)
    for bar in json["bars"].array.map(\.numbers) {
        let alongX = sin(bar[4] * .pi / 180), alongY = -cos(bar[4] * .pi / 180)
        for i in grey.indices {
            let dx = Double(i % width) + 0.5 - bar[0], dy = Double(i / width) + 0.5 - bar[1]
            let along = min(max(bar[2] / 2 - abs(dx * alongX + dy * alongY) + 0.5, 0), 1)
            let aside = min(max(bar[3] / 2 - abs(dx * alongY - dy * alongX) + 0.5, 0), 1)
            grey[i] += (bar[5] - grey[i]) * (along * aside)
        }
    }
    return Picture(width: width, height: height, rgba: grey.flatMap { value -> [UInt8] in
        let level = UInt8(value + 0.5)
        return [level, level, level, 255]
    })
}

/// The picture that pictures.json describes.
func picture(width: Int, height: Int, stripes: Int?) -> Picture {
    var pixels: [UInt8] = []
    for y in 0..<height {
        for x in 0..<width {
            let quarters = stripes.map { x / $0 % 2 == 1 } == true ? 3 : 4
            pixels += [UInt8(x * 255 / (width - 1) * quarters / 4), UInt8(y * 255 / (height - 1) * quarters / 4), 128, 255]
        }
    }
    return Picture(width: width, height: height, rgba: pixels)
}

/// The depth that touches.json describes, if the case has one.
func depth(_ json: JSON) -> Depth? {
    let ground = json["ground"].numbers, near = json["thing"]["near"].numbers
    if ground.isEmpty { return nil }
    let box = json["thing"]["box"].box
    return Depth(width: 80, height: 60, near: (0..<80 * 60).map { i in
        let x = (Double(i % 80) + 0.5) / 80, y = (Double(i / 80) + 0.5) / 60
        let away = box.map { pow((x - $0.x) / $0.width * 2 - 1, 2) + pow((y - $0.y) / $0.height * 2 - 1, 2) } ?? 1
        return Float(away >= 1 ? ground[0] + (ground[1] - ground[0]) * y : near[1] + (near[0] - near[1]) * away)
    })
}

func isNear(_ a: Colour, _ b: Colour, within: Int = 1) -> Bool {
    abs(a.red - b.red) <= within && abs(a.green - b.green) <= within && abs(a.blue - b.blue) <= within
}
