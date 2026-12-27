import CoreVideo
import Foundation
import ImageIO
import Rules

/// The layer in a photo that says how much brighter than white each spot is, for screens that can show it.
/// It is a small grey picture beside the photo itself.
struct HDRLayer {
    private var type: CFString
    private var picture: Picture
    /// How the brightness is to be read, and in which colours. Kept as the camera wrote it.
    private var reading: [CFString: Any]

    /// Both the kind iPhones have written for years and the newer standard, in that order, if the photo has them.
    static func layers(of source: CGImageSource) -> [HDRLayer] {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = properties?[kCGImagePropertyOrientation] as? Int ?? 1
        return [kCGImageAuxiliaryDataTypeHDRGainMap, kCGImageAuxiliaryDataTypeISOGainMap].compactMap { type in
            (CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, type) as? [CFString: Any]).flatMap { HDRLayer($0, type, orientation) }
        }
    }

    /// Nil if it isn't plain grey, one byte for each spot.
    private init?(_ info: [CFString: Any], _ type: CFString, _ orientation: Int) {
        guard let data = info[kCGImageAuxiliaryDataInfoData] as? Data,
              let description = info[kCGImageAuxiliaryDataInfoDataDescription] as? [CFString: Any],
              let width = description[kCGImagePropertyWidth] as? Int, let height = description[kCGImagePropertyHeight] as? Int,
              let rowLength = description[kCGImagePropertyBytesPerRow] as? Int,
              let format = description[kCGImagePropertyPixelFormat] as? Int, format == Int(kCVPixelFormatType_OneComponent8),
              width > 0, height > 0, rowLength >= width, data.count >= rowLength * (height - 1) + width
        else { return nil }
        self.type = type
        reading = info
        reading[kCGImageAuxiliaryDataInfoData] = nil
        reading[kCGImageAuxiliaryDataInfoDataDescription] = nil
        let grey = [UInt8](data)
        picture = Picture(width: width, height: height, orientation: orientation) { x, y in grey[y * rowLength + x] }
    }

    /// Cropped, turned and bent like the photo. How bright each spot is stays as it was.
    func following(_ recipe: Recipe) -> HDRLayer {
        var shape = Recipe(balance: .none, style: .none, crop: recipe.crop)
        if recipe.touch?.kind == .fisheye { shape.touch = recipe.touch }
        var layer = self
        layer.picture = Renderer(picture, shape).picture()
        return layer
    }

    func add(to destination: CGImageDestination) {
        var info = reading
        info[kCGImageAuxiliaryDataInfoData] = Data(stride(from: 0, to: picture.rgba.count, by: 4).map { picture.rgba[$0] })
        info[kCGImageAuxiliaryDataInfoDataDescription] = [
            kCGImagePropertyWidth: picture.width, kCGImagePropertyHeight: picture.height, kCGImagePropertyBytesPerRow: picture.width,
            kCGImagePropertyPixelFormat: Int(kCVPixelFormatType_OneComponent8), kCGImagePropertyOrientation: 1,
        ] as [CFString: Any]
        CGImageDestinationAddAuxiliaryDataInfo(destination, type, info as CFDictionary)
    }
}

private extension Picture {
    /// Upright and grey, from a picture that is stored the way `orientation` says (1 to 8, as in Exif).
    init(width: Int, height: Int, orientation: Int, grey: (Int, Int) -> UInt8) {
        let isOnItsSide = orientation >= 5
        let across = isOnItsSide ? height : width, down = isOnItsSide ? width : height
        var rgba: [UInt8] = []
        rgba.reserveCapacity(width * height * 4)
        for y in 0..<down {
            for x in 0..<across {
                let value = switch orientation {
                case 2: grey(width - 1 - x, y)
                case 3: grey(width - 1 - x, height - 1 - y)
                case 4: grey(x, height - 1 - y)
                case 5: grey(y, x)
                case 6: grey(y, height - 1 - x)
                case 7: grey(width - 1 - y, height - 1 - x)
                case 8: grey(width - 1 - y, x)
                default: grey(x, y)
                }
                rgba += [value, value, value, 255]
            }
        }
        self.init(width: across, height: down, rgba: rgba)
    }
}
