import CoreGraphics
import Foundation

public struct TextAnalysis {
    public let glyphs: GlyphAnalysis
    /// Estilo detectado automáticamente (punto de partida de los ajustes manuales).
    public let style: FontStyle
}

public struct EditRequest {
    public var target: DetectedText
    public var newText: String
    public var style: FontStyle
    /// Estilo detectado del texto original (para ubicar la línea base).
    public var originalStyle: FontStyle
    public var autoFit: Bool

    public init(target: DetectedText, newText: String, style: FontStyle, originalStyle: FontStyle, autoFit: Bool = true) {
        self.target = target; self.newText = newText; self.style = style
        self.originalStyle = originalStyle; self.autoFit = autoFit
    }
}

public struct EditResult {
    public let image: CGImage
    /// Zona de la imagen que cambió (para marcarla al exportar).
    public let editedRect: CGRect
}

/// Une las piezas: analizar un texto, borrarlo, reconstruir el fondo y pintar el nuevo.
/// Trabaja solo sobre la zona del texto elegido; el resto de la imagen no se toca.
public enum EditorEngine {
    public static func analyze(image: CGImage, target: DetectedText) -> TextAnalysis? {
        guard let buf = ImageBuffer(cgImage: image) else { return nil }
        return analyze(buffer: buf, target: target)
    }

    public static func analyze(buffer buf: ImageBuffer, target: DetectedText) -> TextAnalysis? {
        guard let g = GlyphSegmenter.analyze(buf, textRect: target.rect) else { return nil }
        let base = FontStyle(color: g.textColor,
                             alignment: TextLayout.guessAlignment(ink: g.inkBounds, imageWidth: CGFloat(buf.width)))
        let style = FontMatcher.match(text: target.text, analysis: g, base: base)
        return TextAnalysis(glyphs: g, style: style)
    }

    public static func apply(_ req: EditRequest, analysis: GlyphAnalysis, to image: CGImage,
                             neighbors: [CGRect]) -> EditResult? {
        guard var buf = ImageBuffer(cgImage: image) else { return nil }
        let rect = apply(req, analysis: analysis, buffer: &buf, neighbors: neighbors)
        guard let out = buf.makeCGImage() else { return nil }
        return EditResult(image: out, editedRect: rect)
    }

    /// Versión sobre un buffer; devuelve la zona modificada.
    @discardableResult
    public static func apply(_ req: EditRequest, analysis: GlyphAnalysis, buffer buf: inout ImageBuffer,
                             neighbors: [CGRect]) -> CGRect {
        Inpainter.fill(&buf, region: analysis.region, mask: analysis.removalMask,
                       preserveTexture: !analysis.backgroundIsFlat)
        var edited = analysis.region.cgRect
        let text = req.newText
        if !text.trimmingCharacters(in: .whitespaces).isEmpty {
            var style = req.style
            if req.autoFit {
                let maxW = TextLayout.availableWidth(ink: analysis.inkBounds, alignment: style.alignment,
                                                     neighbors: neighbors, imageWidth: CGFloat(buf.width))
                style = TextLayout.fitted(text, style: style, maxWidth: maxW)
            }
            let baseline = TextLayout.baseline(originalText: req.target.text, originalStyle: req.originalStyle,
                                               ink: analysis.inkBounds)
            let origin = TextLayout.origin(for: text, style: style, anchoredTo: analysis.inkBounds, baselineY: baseline)
            TextRenderer.draw(text, style: style, origin: origin, in: &buf)
            edited = edited.union(TextLayout.inkRect(text, style: style, origin: origin).insetBy(dx: -2, dy: -2))
        }
        return edited.intersection(CGRect(x: 0, y: 0, width: buf.width, height: buf.height))
    }
}
