import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ShelbyError: LocalizedError {
    case cannotDecode
    case cannotEncode

    public var errorDescription: String? {
        switch self {
        case .cannotDecode: return "No se pudo abrir la imagen."
        case .cannotEncode: return "No se pudo generar el archivo de la imagen."
        }
    }
}

/// Abre la imagen a resolución completa, sin comprimir. Si viene rotada (EXIF),
/// la endereza con Core Image.
public enum ImageLoader {
    public static func load(_ data: Data) throws -> CGImage {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw ShelbyError.cannotDecode }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let raw = (props?[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        guard raw != 1, let orientation = CGImagePropertyOrientation(rawValue: raw) else { return img }
        let ci = CIImage(cgImage: img).oriented(orientation)
        let cs = img.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CIContext(options: [.workingColorSpace: cs])
        guard let out = ctx.createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: cs) else {
            throw ShelbyError.cannotDecode
        }
        return out
    }
}

public enum ExportFormat: Equatable {
    case png
    case jpeg(quality: Double)

    public var fileExtension: String {
        switch self { case .png: return "png"; case .jpeg: return "jpg" }
    }
}

/// Codifica en PNG (sin pérdida) o JPEG con las mismas dimensiones y la marca en los metadatos.
public enum ImageExporter {
    public static func encode(_ image: CGImage, as format: ExportFormat) throws -> Data {
        let data = NSMutableData()
        let type: UTType = format == .png ? .png : .jpeg
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString, 1, nil) else {
            throw ShelbyError.cannotEncode
        }
        let software = "SHELBY PHOTO EDIT"
        var props: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFImageDescription: Provenance.metadataText,
                kCGImagePropertyTIFFSoftware: software
            ] as [CFString: Any]
        ]
        switch format {
        case .png:
            props[kCGImagePropertyPNGDictionary] = [
                kCGImagePropertyPNGDescription: Provenance.metadataText,
                kCGImagePropertyPNGSoftware: software
            ] as [CFString: Any]
        case .jpeg(let q):
            props[kCGImageDestinationLossyCompressionQuality] = q
            props[kCGImagePropertyExifDictionary] = [
                kCGImagePropertyExifUserComment: Provenance.metadataText
            ] as [CFString: Any]
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ShelbyError.cannotEncode }
        return data as Data
    }
}
