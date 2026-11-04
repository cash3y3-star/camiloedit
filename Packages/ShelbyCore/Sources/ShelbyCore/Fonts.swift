import CoreGraphics
import CoreText
import Foundation
#if canImport(UIKit)
import UIKit
public typealias PlatformFont = UIFont
typealias PlatformFontDescriptor = UIFontDescriptor
#elseif canImport(AppKit)
import AppKit
public typealias PlatformFont = NSFont
typealias PlatformFontDescriptor = NSFontDescriptor
#endif

public enum FontWeight: String, CaseIterable, Codable, Comparable {
    case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black

    public var label: String {
        switch self {
        case .ultraLight: return "Ultrafina"
        case .thin: return "Delgada"
        case .light: return "Ligera"
        case .regular: return "Regular"
        case .medium: return "Media"
        case .semibold: return "Seminegrita"
        case .bold: return "Negrita"
        case .heavy: return "Gruesa"
        case .black: return "Negra"
        }
    }

    public var rank: Int { FontWeight.allCases.firstIndex(of: self)! }

    public static func < (a: FontWeight, b: FontWeight) -> Bool { a.rank < b.rank }

    var platform: PlatformFont.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        }
    }
}

/// Familias que trae iOS sin instalar nada. Las capturas de iPhone usan casi siempre SF Pro.
public enum FontFamily: String, CaseIterable, Codable {
    case system, rounded, monospaced, serif, helveticaNeue, avenirNext, arial, georgia, courierNew

    public var label: String {
        switch self {
        case .system: return "Sistema (SF Pro)"
        case .rounded: return "Sistema redondeada"
        case .monospaced: return "Monoespaciada (SF Mono)"
        case .serif: return "Serif (New York)"
        case .helveticaNeue: return "Helvetica Neue"
        case .avenirNext: return "Avenir Next"
        case .arial: return "Arial"
        case .georgia: return "Georgia"
        case .courierNew: return "Courier New"
        }
    }

    /// Nombres PostScript de cada grosor disponible (familias con nombre propio).
    var postScriptNames: [FontWeight: String] {
        switch self {
        case .helveticaNeue:
            return [.ultraLight: "HelveticaNeue-UltraLight", .thin: "HelveticaNeue-Thin",
                    .light: "HelveticaNeue-Light", .regular: "HelveticaNeue",
                    .medium: "HelveticaNeue-Medium", .bold: "HelveticaNeue-Bold"]
        case .avenirNext:
            return [.ultraLight: "AvenirNext-UltraLight", .regular: "AvenirNext-Regular",
                    .medium: "AvenirNext-Medium", .semibold: "AvenirNext-DemiBold",
                    .bold: "AvenirNext-Bold", .heavy: "AvenirNext-Heavy"]
        case .arial:
            return [.regular: "ArialMT", .bold: "Arial-BoldMT"]
        case .georgia:
            return [.regular: "Georgia", .bold: "Georgia-Bold"]
        case .courierNew:
            return [.regular: "CourierNewPSMT", .bold: "CourierNewPS-BoldMT"]
        default:
            return [:]
        }
    }

    public var weights: [FontWeight] {
        let names = postScriptNames
        if names.isEmpty { return FontWeight.allCases }
        return FontWeight.allCases.filter { names[$0] != nil }
    }

    public func nearestWeight(_ w: FontWeight) -> FontWeight {
        weights.min(by: { abs($0.rank - w.rank) < abs($1.rank - w.rank) }) ?? .regular
    }

    /// Pequeña preferencia por la fuente del sistema cuando dos candidatas empatan.
    var prior: Double {
        switch self {
        case .system: return 0
        case .rounded, .monospaced: return 0.01
        default: return 0.015
        }
    }
}

public enum TextAlign: String, CaseIterable, Codable {
    case left, center, right

    public var label: String {
        switch self {
        case .left: return "Izquierda"
        case .center: return "Centro"
        case .right: return "Derecha"
        }
    }
}

/// Todo lo que define cómo se ve un texto. El tamaño y el espaciado están en píxeles de la imagen.
public struct FontStyle: Equatable, Codable {
    public var family: FontFamily
    public var weight: FontWeight
    public var size: CGFloat
    public var tracking: CGFloat
    public var color: RGBA
    public var opacity: CGFloat
    public var alignment: TextAlign

    public init(family: FontFamily = .system, weight: FontWeight = .regular, size: CGFloat = 17,
                tracking: CGFloat = 0, color: RGBA = .black, opacity: CGFloat = 1,
                alignment: TextAlign = .left) {
        self.family = family; self.weight = weight; self.size = size
        self.tracking = tracking; self.color = color; self.opacity = opacity
        self.alignment = alignment
    }
}

public enum FontFactory {
    public static func font(_ family: FontFamily, _ weight: FontWeight, size: CGFloat) -> PlatformFont {
        let size = max(1, size)
        switch family {
        case .system:
            return PlatformFont.systemFont(ofSize: size, weight: weight.platform)
        case .rounded:
            return designed(.rounded, weight, size)
        case .monospaced:
            return designed(.monospaced, weight, size)
        case .serif:
            return designed(.serif, weight, size)
        default:
            let w = family.nearestWeight(weight)
            if let name = family.postScriptNames[w], let f = PlatformFont(name: name, size: size) {
                return f
            }
            return PlatformFont.systemFont(ofSize: size, weight: weight.platform)
        }
    }

    private static func designed(_ design: PlatformFontDescriptor.SystemDesign,
                                 _ weight: FontWeight, _ size: CGFloat) -> PlatformFont {
        let base = PlatformFont.systemFont(ofSize: size, weight: weight.platform)
        guard let d = base.fontDescriptor.withDesign(design) else { return base }
        #if canImport(UIKit)
        return UIFont(descriptor: d, size: size)
        #else
        return NSFont(descriptor: d, size: size) ?? base
        #endif
    }
}
