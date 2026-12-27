import Accelerate
import CoreGraphics
import CoreML
import Rules
import Vision

/// Depth Anything V2 Small, the same model as on Android, so both pick the same photos. The build puts it in the app, see ci/depth-model.sh.
/// It is large and not needed for every photo, so it doesn't stay in memory.
func seenDepth(in image: CGImage) -> Depth? {
    guard let file = Bundle.main.url(forResource: "Depth", withExtension: "mlmodelc") else { return nil }
    let settings = MLModelConfiguration()
    // The graphics chip isn't there for an app in the background.
    settings.computeUnits = hasNeuralEngine ? .cpuAndNeuralEngine : .cpuOnly
    guard let model = try? MLModel(contentsOf: file, configuration: settings),
          let size = model.modelDescription.inputDescriptionsByName["image"]?.imageConstraint,
          // The whole photo, stretched to the model's size.
          let question = try? MLFeatureValue(cgImage: image, constraint: size, options: [.cropAndScale: VNImageCropAndScaleOption.scaleFill.rawValue]),
          let input = try? MLDictionaryFeatureProvider(dictionary: ["image": question]),
          let answer = try? model.prediction(from: input).featureValue(for: "depth")?.imageBufferValue
    else { return nil }
    return depth(from: answer)
}

/// The answer is a grey picture of half precision numbers.
private func depth(from buffer: CVPixelBuffer) -> Depth? {
    guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent16Half,
          CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    var half = vImage_Buffer(
        data: CVPixelBufferGetBaseAddress(buffer), height: vImagePixelCount(height), width: vImagePixelCount(width),
        rowBytes: CVPixelBufferGetBytesPerRow(buffer)
    )
    var values = [Float](repeating: 0, count: width * height)
    let isRead = values.withUnsafeMutableBytes { bytes in
        var full = vImage_Buffer(data: bytes.baseAddress, height: half.height, width: half.width, rowBytes: width * MemoryLayout<Float>.stride)
        return vImageConvert_Planar16FtoPlanarF(&half, &full, 0) == kvImageNoError
    }
    return isRead ? Depth(width: width, height: height, answer: values) : nil
}

/// About how many metres long things are, by Vision's names for them. Only what is big for sure.
enum BigThings {
    static let person = 1.7
    /// The rest, as in the rules for the extras.
    private static let small = 0.4
    static let metres: [String: Double] = [
        "bicycle": 1.7, "scooter": 1.7, "motorcycle": 2.1, "atv": 2.1, "jetski": 3, "go_kart": 2,
        "car": 4.5, "automobile": 4.5, "van": 5, "truck": 7, "tractor": 4, "bulldozer": 6, "motorhome": 7, "bus": 10,
        "train_real": 20, "streetcar": 20, "monorail": 20, "airplane": 30, "helicopter": 12,
        "boat": 5, "watercraft": 5, "sailboat": 8, "yacht": 15, "cruise_ship": 200,
        "horse": 2.4, "donkey": 2, "cow": 2.4, "bison": 3, "deer": 1.8, "elk": 2.4, "moose": 2.8, "camel": 3, "zebra": 2.4,
        "giraffe": 4, "elephant": 5, "rhinoceros": 3.5, "hippopotamus": 3.5, "sheep": 1.3, "llama": 1.6,
    ]
    private static let toys: Set = ["vehicle_toy", "train_toy", "toy"]
    private static let sureEnough: Float = 0.3

    /// Nil for anything else, and for toys, which look like the real thing.
    static func metres(_ seen: [(name: String, sureness: Float)]) -> Double? {
        let sure = seen.filter { $0.sureness >= sureEnough }
        if sure.contains(where: { toys.contains($0.name) }) { return nil }
        return sure.filter { metres[$0.name] != nil }.max { $0.sureness < $1.sureness }.flatMap { metres[$0.name] }
    }

    /// A herd is longer than each of the cows. `metres` is how long the largest one is, and `shape` the photo's width over its height.
    static func metres(across subject: Box, largest: Box, metres: Double?, shape: Double) -> Double {
        func length(_ box: Box) -> Double { max(box.width * shape, box.height) }
        return (metres ?? small) * length(subject) / length(largest)
    }
}
