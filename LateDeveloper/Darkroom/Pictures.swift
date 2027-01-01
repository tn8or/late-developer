import CoreGraphics
import Foundation
import ImageIO
import Rules
import UniformTypeIdentifiers

/// Between the system's images and the plain pixels the rules work on.
/// Display P3 has the same curve as sRGB, which is what the rules expect, and room for the camera's colours.
extension Picture {
    private static let space = CGColorSpace(name: CGColorSpace.displayP3)!
    private static let layout = CGImageAlphaInfo.noneSkipLast.rawValue   // red, green, blue, unused

    init(_ image: CGImage) throws {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: Self.space, bitmapInfo: Self.layout
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard isDrawn else { throw PhotoLibraryError.unreadable }
        self.init(width: image.width, height: image.height, rgba: bytes)
    }

    /// The whole photo in a file, upright.
    init(file: Data) throws {
        guard let source = CGImageSourceCreateWithData(file as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(width, height),
              ] as CFDictionary)
        else { throw PhotoLibraryError.unreadable }
        try self.init(image)
    }

    /// How far down the camera on the back of an iPhone pointed. Nil for other cameras.
    static func degreesDown(in file: Data) -> Double? {
        guard let source = CGImageSourceCreateWithData(file as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let notes = properties[kCGImagePropertyMakerAppleDictionary] as? [String: Any],
              // Which way the phone was pulled: to the right, up and out of the screen.
              let pull = notes["8"] as? [Double], pull.count == 3 else { return nil }
        let length = (pull[0] * pull[0] + pull[1] * pull[1] + pull[2] * pull[2]).squareRoot()
        // Further from 1 than this, the phone was being swung.
        return (0.8...1.2).contains(length) ? asin(-pull[2] / length) * 180 / .pi : nil
    }

    func image() throws -> CGImage {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(
                  width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                  space: Self.space, bitmapInfo: CGBitmapInfo(rawValue: Self.layout), provider: provider,
                  decode: nil, shouldInterpolate: false, intent: .defaultIntent
              )
        else { throw PhotoLibraryError.unreadable }
        return image
    }

    /// A HEIC file with the camera's details from the original: date, place, lens and so on.
    /// With the recipe that this picture was made by, the original's HDR comes along too.
    /// `video` is the name of the video it makes a Live Photo with, if that is another than the original's.
    func file(detailsFrom original: Data? = nil, recipe: Recipe? = nil, video: String? = nil, quality: Double) throws -> Data {
        var details: [CFString: Any] = [:]
        var layers: [HDRLayer] = [], notes: [String: Any]?
        if let original, let source = CGImageSourceCreateWithData(original as CFData, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            for key in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary] {
                details[key] = properties[key]
            }
            if let recipe { layers = HDRLayer.layers(of: source).map { $0.following(recipe) } }
            // The iPhone notes here how bright its HDR may get, and under 17 which video belongs to a Live Photo.
            notes = properties[kCGImagePropertyMakerAppleDictionary] as? [String: Any]
            // These describe the original's pixels, not ours.
            if var exif = details[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                exif[kCGImagePropertyExifPixelXDimension] = nil
                exif[kCGImagePropertyExifPixelYDimension] = nil
                details[kCGImagePropertyExifDictionary] = exif
            }
            if var tiff = details[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = nil
                details[kCGImagePropertyTIFFDictionary] = tiff
            }
        }
        if let video { notes = (notes ?? [:]).merging(["17": video]) { $1 } }
        details[kCGImageDestinationLossyCompressionQuality] = quality

        // Not every device can write the newer kind of HDR (the simulator can't), so do with the older or none rather than no copy.
        let image = try self.image()
        for count in (0...layers.count).reversed() {
            details[kCGImagePropertyMakerAppleDictionary] = count > 0 ? notes : notes?.filter { $0.key == "17" }
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else { break }
            CGImageDestinationAddImage(destination, image, details as CFDictionary)
            for layer in layers.prefix(count) { layer.add(to: destination) }
            if CGImageDestinationFinalize(destination) { return data as Data }
        }
        throw PhotoLibraryError.notSaved
    }

    /// About 20,000 pixels spread over the photo, which is plenty to measure light and colour.
    var measured: Measured {
        let step = max(1, width * height / 20_000)
        return Measured(pixels: stride(from: 0, to: width * height, by: step).map { i in
            Colour(red: Int(rgba[i * 4]), green: Int(rgba[i * 4 + 1]), blue: Int(rgba[i * 4 + 2]))
        })
    }
}

/// What a photo calls the video it makes a Live Photo with.
func livePhotoName(in photo: Data) -> String? {
    guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
    return (properties[kCGImagePropertyMakerAppleDictionary] as? [String: Any])?["17"] as? String
}

/// A 64-bit difference hash: is each spot in a tiny grey copy darker than the one to its right?
func differenceHash(of image: CGImage) -> UInt64? {
    var grey = [UInt8](repeating: 0, count: 9 * 8)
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
    for row in 0..<8 {
        for column in 0..<8 { bits = bits << 1 | (grey[row * 9 + column] < grey[row * 9 + column + 1] ? 1 : 0) }
    }
    return bits
}

/// A small version of a picture file, without reading all of it into memory first.
func thumbnail(of file: URL, longestSide: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: longestSide,
    ] as CFDictionary)
}

func jpeg(_ image: CGImage, quality: Double) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
}
