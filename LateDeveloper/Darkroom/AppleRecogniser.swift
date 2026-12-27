import CoreGraphics
import CoreML
import Foundation
import MediaIntelligence
import Rules
import Vision

enum RecogniserError: Error { case noModel, noTool, unreadable }

/// Apple's own tool for people, and two bundled models for animals, because Apple's only knows cats and dogs, and not which one it is.
actor AppleRecogniser: Recogniser {
    private var tool: (folder: URL, analyzer: FaceGroupAnalyzer)?
    private var finder: ThingFinder?
    private var who: AnimalModel?
    private static let copy = "copy-"

    func animals(in image: CGImage) async throws -> (animals: [SeenAnimal], people: [Box]) {
        let finder = try self.finder ?? ThingFinder()
        self.finder = finder
        let things = try finder.things(in: image)
        let animals = try things.filter { $0.isAnimal && $0.isSure }.map(\.box).filter {
            // Smaller ones have too little left to tell them apart by.
            min($0.width * Double(image.width), $0.height * Double(image.height)) >= 100
        }.map { box in
            let who = try self.who ?? AnimalModel()
            self.who = who
            return SeenAnimal(box: box, look: try who.look(of: box, in: image))
        }
        return (animals, things.filter { !$0.isAnimal && $0.isSure }.map(\.box))
    }

    func faces(in image: CGImage, photo: String, folder: URL) async throws -> [SeenFace] {
        #if targetEnvironment(simulator)
        // Vision can't look for faces here the way the tool does. The tool then answers twice, and that stops the whole app.
        throw RecogniserError.noTool
        #else
        // It could happen on a phone too, so the same question is asked here first, where a failure is only an error,
        // and the photo is tried again later. It is a help and no guarantee, so `AddressBook` also keeps count of the stops.
        // Not with `runnable`, which moves the question to the processor. The tool can't be moved, so it could still fail.
        try VNImageRequestHandler(cgImage: image).perform([VNDetectFaceRectanglesRequest()])
        // First, because it also clears away old copies.
        let analyzer = try analyzer(in: folder)
        // The tool only takes files. This one is gone again as soon as it has been read.
        let file = folder.appending(path: "\(Self.copy)\(UUID().uuidString).jpg")
        guard let data = jpeg(image, quality: 0.95) else { throw RecogniserError.unreadable }
        try data.write(to: file, options: .completeFileProtectionUntilFirstUserAuthentication)
        defer { try? FileManager.default.removeItem(at: file) }

        var faces: [SeenFace] = []
        for try await found in try await analyzer.insertOrUpdateAssets([.init(id: .init(photo), kind: .url(file))]) {
            // Apple counts from the bottom, and the app from the top.
            faces += found.faces.map {
                SeenFace(id: $0.id.rawValue, box: Box(x: $0.bounds.minX, y: 1 - $0.bounds.maxY, width: $0.bounds.width, height: $0.bounds.height))
            }
        }
        return faces
        #endif
    }

    func groups(in folder: URL) async throws -> [String: String] {
        let analyzer = try analyzer(in: folder)
        try await analyzer.update()
        var groups: [String: String] = [:]
        for try await face in analyzer.allFaces { groups[face.id.rawValue] = face.entityID?.rawValue }
        return groups
    }

    func forget(photos: [String], in folder: URL) async throws {
        try await analyzer(in: folder).deleteAssets(photos.map { .init($0) })
    }

    func close() {
        tool = nil
        finder = nil
        who = nil
    }

    private func analyzer(in folder: URL) throws -> FaceGroupAnalyzer {
        if let tool, tool.folder == folder { return tool.analyzer }
        // Copies of photos from a run that was stopped.
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(Self.copy) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
        let analyzer = try FaceGroupAnalyzer(workingDirectory: folder)
        tool = (folder, analyzer)
        return analyzer
    }
}

/// Something that `ThingFinder` found, with its place from 0 to 1 of the photo. `kind` is a number in the COCO list.
struct FoundThing: Equatable {
    var kind: Int
    var box: Box
    var sureness: Double

    var isSure: Bool { sureness >= 0.4 }
    /// From bird to giraffe. Zero is a person.
    var isAnimal: Bool { (14...23).contains(kind) }
}

/// YOLOX-Nano, the same model as on Android. Made for Core ML by us from Megvii's own file, release 0.1.1rc0.
/// Licence: LateDeveloper/Licences/YOLOX-LICENSE.txt
struct ThingFinder {
    static let size = 416
    private let model: MLModel

    init() throws { model = try bundled("Things") }

    /// People and animals. Looks at the whole photo, and then closer at each corner for animals too small to be seen at first.
    func things(in image: CGImage) throws -> [FoundThing] {
        var found = try look(at: image)
        for corner in VisionEyes.corners {
            let place = CGRect(
                x: corner.x * Double(image.width), y: corner.y * Double(image.height),
                width: corner.width * Double(image.width), height: corner.height * Double(image.height)
            )
            guard let part = image.cropping(to: place) else { continue }
            for thing in try look(at: part) where thing.isAnimal && thing.sureness >= 0.6 {
                var boxes = found.filter { $0.isAnimal && $0.isSure }.map(\.box)
                let count = boxes.count
                VisionEyes.add([thing.box], from: corner, to: &boxes)
                if boxes.count > count { found.append(FoundThing(kind: thing.kind, box: boxes[count], sureness: thing.sureness)) }
            }
        }
        return Self.withoutDoubles(found)
    }

    private func look(at image: CGImage) throws -> [FoundThing] {
        let scale = Double(Self.size) / Double(max(image.width, image.height))
        let width = min(max(Int(Double(image.width) * scale), 1), Self.size), height = min(max(Int(Double(image.height) * scale), 1), Self.size)
        // In the top left corner of a grey square, and blue before red.
        let question = try numbers(image, width: width, height: height, square: Self.size, order: [2, 1, 0])
        let answer = try ask(model, question, side: Self.size, name: "found")
        guard answer.count == Self.cells * Self.values else { throw RecogniserError.unreadable }
        return Self.read(answer, width: Double(width), height: Double(height))
    }

    private static let values = 85
    static let cells = [8, 16, 32].reduce(0) { $0 + (size / $1) * (size / $1) }

    /// `width` and `height` are the part of the square that the photo fills.
    static func read(_ answer: [Float], width: Double, height: Double) -> [FoundThing] {
        var found: [FoundThing] = []
        var start = -values
        for stride in [8, 16, 32] {
            for row in 0..<size / stride {
                for column in 0..<size / stride {
                    start += values
                    guard answer[start + 4] >= 0.1 else { continue }
                    let kind = (0..<values - 5).max { answer[start + 5 + $0] < answer[start + 5 + $1] }!
                    let sureness = Double(answer[start + 4]) * Double(answer[start + 5 + kind])
                    guard sureness >= 0.1, kind == 0 || (14...23).contains(kind) else { continue }
                    let x = (Double(column) + Double(answer[start])) * Double(stride), y = (Double(row) + Double(answer[start + 1])) * Double(stride)
                    let across = exp(Double(answer[start + 2])) * Double(stride), down = exp(Double(answer[start + 3])) * Double(stride)
                    func part(_ value: Double, of whole: Double) -> Double { min(max(value / whole, 0), 1) }
                    let left = part(x - across / 2, of: width), right = part(x + across / 2, of: width)
                    let top = part(y - down / 2, of: height), bottom = part(y + down / 2, of: height)
                    if right > left, bottom > top {
                        found.append(FoundThing(kind: kind, box: Box(x: left, y: top, width: right - left, height: bottom - top), sureness: sureness))
                    }
                }
            }
        }
        // The surest of each bunch of boxes that cover the same thing.
        var kept: [FoundThing] = []
        for thing in found.sorted(by: { $0.sureness > $1.sureness }) where !kept.contains(where: { $0.kind == thing.kind && sharedPart($0.box, thing.box) > 0.45 }) {
            kept.append(thing)
        }
        return kept
    }

    /// A rabbit, which the model doesn't know, is often a little like a cat, a dog and a bear at once.
    /// That is one animal, and as sure as they are together.
    static func withoutDoubles(_ found: [FoundThing]) -> [FoundThing] {
        var groups: [[FoundThing]] = []
        for thing in found.filter(\.isAnimal).sorted(by: { $0.sureness > $1.sureness }) {
            if let i = groups.firstIndex(where: { sharedPart($0[0].box, thing.box) > 0.5 }) { groups[i].append(thing) } else { groups.append([thing]) }
        }
        return found.filter { !$0.isAnimal } + groups.map { group in
            let kinds = Dictionary(group.map { ($0.kind, $0.sureness) }, uniquingKeysWith: max)
            return FoundThing(kind: group[0].kind, box: group[0].box, sureness: min(1, kinds.values.reduce(0, +)))
        }
    }

    private static func sharedPart(_ a: Box, _ b: Box) -> Double {
        let width = min(a.x + a.width, b.x + b.width) - max(a.x, b.x), height = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
        let shared = max(width, 0) * max(height, 0)
        return shared / (a.width * a.height + b.width * b.height - shared)
    }
}

/// Avito's DINOv2 for telling animals apart, made smaller by us, see android/photos/MODELS.md.
/// Licence: LateDeveloper/Licences/DINOv2Animals-LICENSE.txt
struct AnimalModel {
    static let size = 224
    private let model: MLModel

    init() throws { model = try bundled("Who") }

    /// Alike animals have nearly the same numbers.
    func look(of box: Box, in image: CGImage) throws -> [Float] {
        let place = CGRect(
            x: box.x * Double(image.width), y: box.y * Double(image.height),
            width: box.width * Double(image.width), height: box.height * Double(image.height)
        )
        guard let part = image.cropping(to: place) else { throw RecogniserError.unreadable }
        let question = try numbers(part, width: Self.size, height: Self.size, square: Self.size, order: [0, 1, 2])
        return try ask(model, question, side: Self.size, name: "look")
    }
}

private func bundled(_ name: String) throws -> MLModel {
    guard let file = Bundle.main.url(forResource: name, withExtension: "mlmodelc") else { throw RecogniserError.noModel }
    let settings = MLModelConfiguration()
    // The graphics chip isn't there for an app in the background.
    settings.computeUnits = hasNeuralEngine ? .cpuAndNeuralEngine : .cpuOnly
    return try MLModel(contentsOf: file, configuration: settings)
}

/// The picture drawn to `width` by `height` in the top left corner of a grey square, as numbers from 0 to 255. `order` is which colour comes first.
private func numbers(_ image: CGImage, width: Int, height: Int, square: Int, order: [Int]) throws -> [Float] {
    var bytes = [UInt8](repeating: 0, count: square * square * 4)
    let isDrawn = bytes.withUnsafeMutableBytes { buffer in
        guard let context = CGContext(
            data: buffer.baseAddress, width: square, height: square, bitsPerComponent: 8, bytesPerRow: square * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return false }
        context.setFillColor(red: 114.0 / 255, green: 114.0 / 255, blue: 114.0 / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: square, height: square))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: square - height, width: width, height: height))
        return true
    }
    guard isDrawn else { throw RecogniserError.unreadable }
    var numbers = [Float](repeating: 0, count: square * square * 3)
    for i in 0..<square * square { for channel in 0..<3 { numbers[i * 3 + channel] = Float(bytes[i * 4 + order[channel]]) } }
    return numbers
}

private func ask(_ model: MLModel, _ question: [Float], side: Int, name: String) throws -> [Float] {
    let picture = MLMultiArray(MLShapedArray(scalars: question, shape: [1, side, side, 3]))
    let answer = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["picture": picture]))
    guard let numbers = answer.featureValue(for: name)?.multiArrayValue else { throw RecogniserError.unreadable }
    return MLShapedArray<Float>(converting: numbers).scalars
}
