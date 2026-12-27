import Foundation

/// From 0 at `none` to 1 at `full`, and even in between.
func ramp(_ value: Double, _ none: Double, _ full: Double) -> Double { min(max((value - none) / (full - none), 0), 1) }

extension Touch {
    /// What no extra at all is worth.
    private static let noExtra = 0.5

    /// The extra that suits this photo, or nil, which is what most photos get. Each extra has a grade from 0 to 1: all that
    /// speaks for it multiplied, so one good reason against it is enough. The best one wins if it beats no extra at all.
    public static func choose(for scene: SceneFacts, picture: Picture, depth: Depth?) -> Touch? {
        guard let depth else { return nil }
        let judge = Judge(scene, picture, depth)
        let bend = judge.bend
        let fisheye = judge.fisheye(bend: bend), bokeh = judge.bokeh()
        if max(fisheye, bokeh) <= noExtra { return nil }
        return fisheye > bokeh ? Touch(kind: .fisheye, strength: bend) : judge.lens()
    }
}

struct Judge {
    private static let lookAt = 640
    /// In metres: how wide the opening of the lens is, as in a 50 mm lens at f/1.1 or an 85 mm at f/1.9.
    private static let lens = 0.045
    private static let face = 0.24
    /// A subject of unknown size, such as a pet.
    private static let small = 0.4
    private static let most = 0.021

    private let scene: SceneFacts
    private let depth: Depth
    private let width: Int
    private let height: Int
    private let light: [Double]
    /// Nil too for something endlessly far away, like a bird in the sky.
    private let body: Body?

    init(_ scene: SceneFacts, _ picture: Picture, _ depth: Depth) {
        let small = picture.shrunk(to: Self.lookAt)
        self.scene = scene
        self.depth = depth
        width = small.width
        height = small.height
        light = (0..<small.width * small.height).map { i in
            brightness(Double(small.rgba[i * 4]), Double(small.rgba[i * 4 + 1]), Double(small.rgba[i * 4 + 2]))
        }
        body = scene.subject.map { Body(depth, box: $0) }.flatMap { $0.near > 0 ? $0 : nil }
    }

    /// Something clear and close, with an untidy background far behind it.
    func bokeh() -> Double {
        guard let body else { return 0 }
        var room = 0.0, unrest = 0.0
        for y in 1..<max(height - 1, 1) {
            for x in 1..<max(width - 1, 1) {
                let i = y * width + x
                let share = behind(depth.at((Double(x) + 0.5) / Double(width), (Double(y) + 0.5) / Double(height)), limit: body.limit)
                room += share
                unrest += share * min(hypot(light[i + 1] - light[i - 1], light[i + width] - light[i - width]), 40)
            }
        }
        let places = body.places
        let lost = places.reduce(0) { $0 + min(3 * behind(depth.at($1.x, $1.y), limit: body.limit), 1) }
        var grade = ramp(body.box.area, 0.02, 0.12)
        grade *= ramp(room / Double(width * height), 0.05, 0.3)
        // In a crate or a corner nothing is far away, and blur looks wrong.
        grade *= ramp(depth.share(0.05) / body.near, 0.13, 0.04)
        grade *= ramp(unrest / max(room, 1), 3, 12)
        // The subject must not have holes.
        grade *= ramp(lost / Double(places.count), 0.35, 0.1)
        // A lens can't blur much behind something big. Then it's not worth it.
        return grade * ramp(radius, 0.001, 0.004)
    }

    /// The blur a real, fast lens would give. All faces stay sharp.
    func lens() -> Touch? {
        guard let body else { return nil }
        let faces = scene.faces.map { faceDepth($0) + 0.03 }.min() ?? 1
        // Where people are is never stored.
        let subject = scene.faces.isEmpty && scene.people.isEmpty ? body.box : nil
        return Touch(
            kind: .bokeh, strength: radius.toFourDecimals, x: subject?.x.toFourDecimals, y: subject?.y.toFourDecimals,
            width: subject?.width.toFourDecimals, height: subject?.height.toFourDecimals, focus: min(body.focus, faces).toFourDecimals
        )
    }

    /// Something large in the middle that comes towards the camera, like a nose. Never people.
    func fisheye(bend: Double) -> Double {
        guard let body, scene.faces.isEmpty, scene.people.isEmpty else { return 0 }
        let box = body.box
        return ramp(hypot(box.x + box.width / 2 - 0.5, box.y + box.height / 2 - 0.5), 0.2, 0.07)
            * ramp(box.area, 0.1, 0.35)
            // Something flat, seen from the side, gets hard to recognise.
            * ramp(nose(of: body), 0.1, 0.22)
            * ramp(bend, 0.15, 0.4)
    }

    /// The strongest bend that keeps the subject in the picture.
    var bend: Double {
        guard let body else { return 0 }
        let box = body.box
        let aspect = Double(height) / Double(width)
        let corner = hypot(1, aspect) / 2
        /// What the frame cuts already is not lost by the bend.
        func counts(_ x: Double, _ y: Double) -> Bool {
            if abs(x) > abs(y) { return x < 0 ? box.x > 0.02 : box.right < 0.98 }
            return y < 0 ? box.y > 0.02 : box.bottom < 0.98
        }
        // For each place, how far the frame is in that direction, and how far from the middle that is.
        var reaches: [(reach: Double, edge: Double)] = []
        var all = 0
        for row in 0..<60 {
            for column in 0..<60 {
                let x = box.x + box.width * (Double(column) + 0.5) / 60, y = box.y + box.height * (Double(row) + 0.5) / 60
                if depth.at(x, y) < body.limit - 0.03 { continue }
                all += 1
                if !counts(x - 0.5, y - 0.5) { continue }
                let reach = 0.5 / max(abs(x - 0.5), abs(y - 0.5), 1e-9)
                reaches.append((reach, hypot((x - 0.5) * reach, (y - 0.5) * reach * aspect) / corner))
            }
        }
        for percent in stride(from: 50, to: 0, by: -1) {
            let strength = Double(percent) / 100
            let lost = reaches.count { $0.reach * (1 - strength * (1 - $0.edge * $0.edge)) < 1 }
            if Double(lost) <= 0.02 * Double(all) { return strength }
        }
        return 0
    }

    /// How much nearer the middle of the subject is than its rim.
    private func nose(of body: Body) -> Double {
        var middle = 0.0, middles = 0.0, rim = 0.0, rims = 0.0
        for place in body.places {
            let away = hypot((place.x - body.box.x) / body.box.width * 2 - 1, (place.y - body.box.y) / body.box.height * 2 - 1)
            if away < 0.5 {
                middle += depth.at(place.x, place.y)
                middles += 1
            } else if away > 0.75 {
                rim += depth.at(place.x, place.y)
                rims += 1
            }
        }
        return middles == 0 || rims == 0 ? 0 : (middle / middles - rim / rims) / body.near
    }

    /// How blurred what is endlessly far away gets: the radius, as a share of the photo's longer side.
    private var radius: Double {
        guard let box = scene.subject else { return 0 }
        let longer = max(scene.width, scene.height)
        // How much of the longer side one metre at the subject covers.
        let metre = if let face = scene.faces.map({ $0.height * scene.height / longer }).max() { face / Self.face } else {
            max(box.width * scene.width, box.height * scene.height) / longer / (scene.metres ?? Self.small)
        }
        return min(Self.lens * metre / 2, Self.most)
    }

    /// The farther part of the middle of a face.
    private func faceDepth(_ face: Box) -> Double {
        (0..<25).map { i in
            depth.at(face.x + face.width * (0.3 + 0.1 * Double(i % 5)), face.y + face.height * (0.3 + 0.1 * Double(i / 5)))
        }.sorted()[2]
    }
}

extension Picture {
    /// A copy with the longer side at most `longest`. Each pixel is the average of those that fall in it.
    func shrunk(to longest: Int) -> Picture {
        if max(width, height) <= longest { return self }
        let shrink = Double(longest) / Double(max(width, height))
        let newWidth = max(Int(Double(width) * shrink + 0.5), 1), newHeight = max(Int(Double(height) * shrink + 0.5), 1)
        var sums = [Int](repeating: 0, count: newWidth * newHeight * 4)
        rgba.withUnsafeBufferPointer { pixels in
            for y in 0..<height {
                let row = y * newHeight / height * newWidth
                for x in 0..<width {
                    let p = (y * width + x) * 4, i = (row + x * newWidth / width) * 4
                    sums[i] += Int(pixels[p])
                    sums[i + 1] += Int(pixels[p + 1])
                    sums[i + 2] += Int(pixels[p + 2])
                    sums[i + 3] += 1
                }
            }
        }
        return Picture(width: newWidth, height: newHeight, rgba: sums.indices.map { i in
            i % 4 == 3 ? 255 : UInt8(sums[i] / sums[i / 4 * 4 + 3])
        })
    }
}
