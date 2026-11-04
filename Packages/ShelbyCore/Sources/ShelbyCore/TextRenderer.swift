import CoreGraphics
import CoreText
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Dibuja texto con Core Text en píxeles de la imagen (sin escalas de pantalla de por medio).
public enum TextRenderer {
    static let colorFromContextKey = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)

    public static func attributed(_ text: String, style: FontStyle) -> NSAttributedString {
        let font = FontFactory.font(style.family, style.weight, size: style.size)
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .kern: style.tracking,
            colorFromContextKey: true
        ])
    }

    public static func line(_ text: String, style: FontStyle) -> CTLine {
        CTLineCreateWithAttributedString(attributed(text, style: style) as CFAttributedString)
    }

    /// Caja de la tinta (lo que realmente se pinta) relativa al origen de la línea,
    /// con el eje Y hacia arriba como en Core Text.
    public static func inkBounds(_ text: String, style: FontStyle) -> CGRect {
        guard !text.isEmpty else { return .zero }
        let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)
        let b = CTLineGetImageBounds(line(text, style: style), ctx)
        return b.isNull ? .zero : b
    }

    /// Pinta el texto en la imagen. `origin` está en coordenadas de imagen (origen arriba a la izquierda):
    /// x = inicio de la línea, y = línea base.
    public static func draw(_ text: String, style: FontStyle, origin: CGPoint, in buf: inout ImageBuffer) {
        guard !text.isEmpty else { return }
        let ln = line(text, style: style)
        let h = CGFloat(buf.height)
        let cs = buf.colorSpace
        let c = style.color
        let comps: [CGFloat] = [CGFloat(c.r) / 255, CGFloat(c.g) / 255, CGFloat(c.b) / 255,
                                max(0, min(1, style.opacity))]
        buf.draw { ctx in
            prepare(ctx)
            guard let color = CGColor(colorSpace: cs, components: comps) else { return }
            ctx.setFillColor(color)
            ctx.textPosition = CGPoint(x: origin.x, y: h - origin.y)
            CTLineDraw(ln, ctx)
        }
    }

    /// Cobertura (0...1) del texto dibujado en un lienzo de `width`×`height`.
    /// Sirve para comparar formas de letras al buscar la fuente.
    public static func coverage(_ text: String, style: FontStyle, width: Int, height: Int, origin: CGPoint) -> [Float] {
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        prepare(ctx)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.textPosition = CGPoint(x: origin.x, y: CGFloat(height) - origin.y)
        CTLineDraw(line(text, style: style), ctx)
        guard let raw = ctx.data else { return [] }
        let bpr = ctx.bytesPerRow
        let p = raw.bindMemory(to: UInt8.self, capacity: bpr * height)
        var out = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let row = y * bpr
            for x in 0..<width { out[y * width + x] = Float(p[row + x]) / 255 }
        }
        return out
    }

    private static func prepare(_ ctx: CGContext) {
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(false)
        ctx.setShouldSmoothFonts(false)
        ctx.setAllowsFontSubpixelPositioning(true)
        ctx.setShouldSubpixelPositionFonts(true)
        ctx.setAllowsFontSubpixelQuantization(false)
        ctx.setShouldSubpixelQuantizeFonts(false)
        ctx.textMatrix = .identity
    }
}

/// Posición y ajuste del texto nuevo respecto al original.
public enum TextLayout {
    /// Caja de tinta en coordenadas de imagen para un texto dibujado en `origin` (x, línea base).
    public static func inkRect(_ text: String, style: FontStyle, origin: CGPoint) -> CGRect {
        let b = TextRenderer.inkBounds(text, style: style)
        return CGRect(x: origin.x + b.minX, y: origin.y - b.maxY, width: b.width, height: b.height)
    }

    /// Línea base del texto original, deducida de su tinta y de la fuente detectada.
    public static func baseline(originalText: String, originalStyle: FontStyle, ink: CGRect) -> CGFloat {
        let b = TextRenderer.inkBounds(originalText, style: originalStyle)
        return ink.maxY + b.minY
    }

    /// Origen de dibujo para que el texto nuevo quede con la misma alineación que el original.
    public static func origin(for text: String, style: FontStyle, anchoredTo ink: CGRect, baselineY: CGFloat) -> CGPoint {
        let b = TextRenderer.inkBounds(text, style: style)
        let x: CGFloat
        switch style.alignment {
        case .left: x = ink.minX - b.minX
        case .right: x = ink.maxX - b.maxX
        case .center: x = ink.midX - b.midX
        }
        return CGPoint(x: x, y: baselineY)
    }

    /// Si el texto no cabe en `maxWidth`, reduce tamaño y espaciado en la misma proporción.
    public static func fitted(_ text: String, style: FontStyle, maxWidth: CGFloat, minScale: CGFloat = 0.5) -> FontStyle {
        let b = TextRenderer.inkBounds(text, style: style)
        guard maxWidth > 0, b.width > maxWidth else { return style }
        var s = style
        var k = max(minScale, maxWidth / b.width)
        // El ancho no escala de forma perfectamente lineal (métricas por tamaño): afinar unas veces.
        for _ in 0..<4 {
            s.size = style.size * k
            s.tracking = style.tracking * k
            let w = TextRenderer.inkBounds(text, style: s).width
            if w <= maxWidth || k <= minScale { break }
            k = max(minScale, k * maxWidth / w * 0.995)
        }
        return s
    }

    /// Espacio horizontal libre para el texto nuevo: hasta el siguiente texto de la misma línea o el borde.
    public static func availableWidth(ink: CGRect, alignment: TextAlign, neighbors: [CGRect], imageWidth: CGFloat) -> CGFloat {
        let gap = max(4, ink.height * 0.35)
        let margin = max(0, min(ink.minX, imageWidth - ink.maxX, imageWidth * 0.04))
        var leftLimit = margin
        var rightLimit = imageWidth - margin
        for n in neighbors {
            let overlap = min(n.maxY, ink.maxY) - max(n.minY, ink.minY)
            guard overlap > 0.4 * min(n.height, ink.height) else { continue }
            if n.maxX <= ink.minX + 1 { leftLimit = max(leftLimit, n.maxX + gap) }
            if n.minX >= ink.maxX - 1 { rightLimit = min(rightLimit, n.minX - gap) }
        }
        let w: CGFloat
        switch alignment {
        case .left: w = rightLimit - ink.minX
        case .right: w = ink.maxX - leftLimit
        case .center: w = 2 * min(ink.midX - leftLimit, rightLimit - ink.midX)
        }
        return max(ink.width, w)
    }

    /// Alineación probable según la posición del texto en la captura.
    public static func guessAlignment(ink: CGRect, imageWidth: CGFloat) -> TextAlign {
        let left = ink.minX, right = imageWidth - ink.maxX
        if abs(ink.midX - imageWidth / 2) < imageWidth * 0.03 && abs(left - right) < imageWidth * 0.06 {
            return .center
        }
        if ink.minX > imageWidth * 0.45 && right < left * 0.6 { return .right }
        return .left
    }
}
