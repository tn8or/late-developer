import Foundation

/// What is known about one photo. Stays in the work folder.
struct Seen: Codable {
    var file: String
    var number: Int
    /// Nil if the file holds no time. Then the photo can't be part of a series.
    var seconds: Int64?
    var offset: Int
    var latitude: Double?
    var longitude: Double?
    var score: Double?
    var look: UInt64?
    var isDocument: Bool
    var isScreenshot: Bool
    /// Whether the file says which time zone the time is in.
    var hasZone: Bool?
    /// Apple's description of the picture, as 32-bit numbers.
    var print: Data?
    /// How well each face came out, from 0 to 1. Not who it is, or where.
    var faces: [Double]?
    /// The camera's model.
    var camera: String?
}

struct Failure: Error, CustomStringConvertible { var description: String }

#if canImport(Vision)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Looks at every photo the way the iPhone and Mac app does, and writes small copies for the page. The photos are only read.
func look(at folder: URL, into work: URL) async throws -> [Seen] {
    let kinds: Set = ["jpg", "jpeg", "heic", "heif", "png", "dng", "tif", "tiff"]
    guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else {
        throw Failure(description: "Can't read \(folder.path)")
    }
    let files = walk.compactMap { $0 as? URL }.filter { kinds.contains($0.pathExtension.lowercased()) }.sorted { $0.path < $1.path }
    let small = work.appending(path: "small")
    try FileManager.default.createDirectory(at: small, withIntermediateDirectories: true)

    return try await withThrowingTaskGroup(of: Seen?.self) { group in
        var waiting = files.enumerated().makeIterator()
        for _ in 0..<4 { if let (index, file) = waiting.next() { group.addTask { try await see(file, number: index + 1, small: small) } } }
        var seen: [Seen] = []
        while let one = try await group.next() {
            if let one { seen.append(one) }
            if let (index, file) = waiting.next() { group.addTask { try await see(file, number: index + 1, small: small) } }
        }
        return seen.sorted { $0.number < $1.number }
    }
}

private func see(_ file: URL, number: Int, small: URL) async throws -> Seen? {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 480,
          ] as CFDictionary)
    else { return nil }
    let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    let exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
    let gps = all[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]
    let (seconds, offset) = time(exif)
    let place = place(gps)
    let print = try? await GenerateImageFeaturePrintRequest().perform(on: image)
    let result = try? await CalculateImageAestheticsScoresRequest().perform(on: image)

    let copy = small.appending(path: "\(number).jpg")
    if let target = CGImageDestinationCreateWithURL(copy as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        if !CGImageDestinationFinalize(target) { throw Failure(description: "Can't write \(copy.path)") }
    }
    let comment = exif[kCGImagePropertyExifUserComment] as? String
    return Seen(
        file: file.path, number: number, seconds: seconds, offset: offset, latitude: place?.0, longitude: place?.1,
        score: result.map { Double($0.overallScore) }, look: differenceHash(of: image),
        isDocument: result?.isUtility ?? false, isScreenshot: comment == "Screenshot",
        hasZone: exif[kCGImagePropertyExifOffsetTimeOriginal] != nil,
        print: print?.elementType == .float ? print?.data : nil,
        faces: faces(in: source),
        camera: (all[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String
    )
}

/// Faces in a group are small, so this looks at a larger copy. Very small ones are strangers in the background.
private func faces(in source: CGImageSource) -> [Double]? {
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 1_440,
    ] as CFDictionary) else { return nil }
    let request = VNDetectFaceCaptureQualityRequest()
    guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return nil }
    return (request.results ?? []).filter { $0.boundingBox.height >= 0.05 }.map { Double($0.faceCaptureQuality ?? 0) }
}

/// Only the time the photo was taken. The date of a file says when it was copied.
private func time(_ exif: [CFString: Any]) -> (Int64?, Int) {
    guard let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return (nil, 0) }
    let reader = DateFormatter()
    reader.locale = Locale(identifier: "en_US_POSIX")
    if let zone = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String {
        reader.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
        let parts = zone.dropFirst().split(separator: ":").compactMap { Int($0) }
        if let date = reader.date(from: text + zone), parts.count == 2 {
            let size = parts[0] * 3_600 + parts[1] * 60
            return (Int64(date.timeIntervalSince1970), zone.hasPrefix("-") ? -size : size)
        }
    }
    reader.dateFormat = "yyyy:MM:dd HH:mm:ss"
    guard let date = reader.date(from: text) else { return (nil, 0) }
    return (Int64(date.timeIntervalSince1970), TimeZone.current.secondsFromGMT(for: date))
}

private func place(_ gps: [CFString: Any]) -> (Double, Double)? {
    guard let latitude = gps[kCGImagePropertyGPSLatitude] as? Double, let longitude = gps[kCGImagePropertyGPSLongitude] as? Double,
          latitude != 0 || longitude != 0 else { return nil }
    return (
        gps[kCGImagePropertyGPSLatitudeRef] as? String == "S" ? -latitude : latitude,
        gps[kCGImagePropertyGPSLongitudeRef] as? String == "W" ? -longitude : longitude
    )
}

/// The same as in the app (Pictures.swift).
private func differenceHash(of image: CGImage) -> UInt64? {
    var grey = [UInt8](repeating: 0, count: 72)
    let isDrawn = grey.withUnsafeMutableBytes { buffer in
        guard let context = CGContext(
            data: buffer.baseAddress, width: 9, height: 8, bitsPerComponent: 8, bytesPerRow: 9,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return false }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: 9, height: 8))
        return true
    }
    guard isDrawn else { return nil }
    var bits: UInt64 = 0
    for row in 0..<8 { for column in 0..<8 { bits = bits << 1 | (grey[row * 9 + column] < grey[row * 9 + column + 1] ? 1 : 0) } }
    return bits
}
#else
func look(at folder: URL, into work: URL) async throws -> [Seen] { throw Failure(description: "Looking at photos needs a Mac.") }
#endif
