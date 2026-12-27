import Foundation
import Testing
@testable import Rules

struct ShakenTests {
    @Test func tellsAShakenPhotoFromASharpOne() throws {
        for item in try Shared.cases("shaken.json", "pictures") {
            let chance = Shaken.chance(in: squares(item))
            #expect((chance > 0.5) == item["isShaken"].flag, "\(item["name"]): \(chance)")
            #expect(abs(chance - item["chance"].number!) < 0.0001, "\(item["name"]): \(chance)")
        }
    }

    /// Grey squares, smeared by a camera that moves while the picture is taken. What is in `still` moves along with it.
    private func squares(_ item: JSON) -> Picture {
        let width = Int(item["size"].numbers[0]), height = Int(item["size"].numbers[1])
        let side = Int(item["square"].number!), across = width / side + 1
        var random = SeededRandom(seed: 1)
        let greys = (0..<across * (height / side + 1)).map { _ in random.nextIndex(256) }
        let move = item["move"].isNull ? [0, 0, 1] : item["move"].numbers.map { Int($0) }
        let still = item["still"].numbers.map { Int($0) }
        var pixels: [UInt8] = []
        pixels.reserveCapacity(width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let isStill = !still.isEmpty && x >= still[0] && y >= still[1] && x < still[2] && y < still[3]
                let steps = isStill ? 1 : move[2]
                var sum = 0
                for step in 0..<steps {
                    sum += greys[min(y + move[1] * step, height - 1) / side * across + min(x + move[0] * step, width - 1) / side]
                }
                let grey = UInt8(sum / steps)
                pixels += [grey, grey, grey, 255]
            }
        }
        return Picture(width: width, height: height, rgba: pixels)
    }
}
