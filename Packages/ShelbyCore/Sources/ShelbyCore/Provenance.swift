import CoreGraphics
import Foundation

/// Estilo de la identificación visible en capturas de comprobantes, apuestas, saldos y registros.
public enum MarkStyle: String, CaseIterable, Codable {
    /// Franja negra abajo, a todo lo ancho, como en la primera versión de la app ("EDITADA · CAMILOREY").
    case classicBanner
    /// Píldora pequeña en la esquina más despejada de la imagen.
    case cornerSeal
    /// Línea fina en el borde inferior.
    case thinStrip
    /// Solo la etiqueta pequeña del centro.
    case inlineTag

    public var label: String {
        switch self {
        case .classicBanner: return "Franja clásica"
        case .cornerSeal: return "Sello en esquina"
        case .thinStrip: return "Franja fina"
        case .inlineTag: return "Solo etiqueta"
        }
    }
}

/// Identifica las imágenes exportadas como EDITADAS.
///
/// - Siempre: aviso en los metadatos del archivo.
/// - Imágenes normales (chats, publicaciones, apps): sin marca visible.
/// - Comprobantes, apuestas, saldos y registros financieros: identificación visible y discreta.
///   Siempre lleva una etiqueta pequeña "editado" en el centro de la imagen, sin tocar lo editado
///   (no se puede recortar sin dañar la captura), y según el estilo elegido una franja o un sello.
///
/// Todo se dibuja encima: la imagen conserva su resolución y dimensiones.
public enum Provenance {
    public static let sealText = "Editada · CamiloEdit"
    public static let stripText = "EDITADA · CamiloEdit"
    public static let classicText = "EDITADA · CAMILOREY"
    public static let tagText = "editado"
    public static let metadataText = "Imagen EDITADA con CamiloEdit. No es un documento original."

    /// true si los textos parecen un comprobante, apuesta, saldo o registro financiero.
    /// Usa varias señales a la vez (ver `DocumentDetector`); una palabra suelta no basta.
    public static func looksLikeDocument(_ texts: [String]) -> Bool {
        DocumentDetector.analyze(texts: texts).isDocument
    }

    /// Igual, pero aprovechando las posiciones de los textos (estructura de comprobante).
    public static func looksLikeDocument(_ detections: [DetectedText], imageWidth: CGFloat) -> Bool {
        DocumentDetector.analyze(detections, imageWidth: imageWidth).isDocument
    }

    public static func stamp(_ image: CGImage, editedRects: [CGRect], documentLike: Bool,
                             style: MarkStyle = .classicBanner, avoid: [CGRect] = []) -> CGImage {
        guard documentLike else { return image }
        guard var buf = ImageBuffer(cgImage: image) else { return image }
        stamp(&buf, editedRects: editedRects, documentLike: documentLike, style: style, avoid: avoid)
        return buf.makeCGImage() ?? image
    }

    /// - Parameters:
    ///   - avoid: cajas de otros textos de la imagen; las marcas intentan no taparlas.
    public static func stamp(_ buf: inout ImageBuffer, editedRects: [CGRect], documentLike: Bool,
                             style: MarkStyle = .classicBanner, avoid: [CGRect] = []) {
        guard documentLike else { return }
        let edits = editedRects.filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
        var occupied = avoid + edits

        // Una sola etiqueta pequeña, lo más al centro posible, sin tocar lo editado ni otros textos.
        if !edits.isEmpty, let tag = drawCenterTag(&buf, avoid: occupied) { occupied.append(tag) }
        switch style {
        case .classicBanner: drawClassicBanner(&buf)
        case .cornerSeal: drawCornerSeal(&buf, avoid: occupied)
        case .thinStrip: drawThinStrip(&buf)
        case .inlineTag: break
        }
    }

    // MARK: - Piezas

    /// Etiqueta pequeña "editado" en el centro de la imagen. Si el centro está ocupado (zona editada
    /// u otro texto), se corre hacia arriba o hacia abajo hasta el espacio libre más cercano.
    @discardableResult
    static func drawCenterTag(_ buf: inout ImageBuffer, avoid: [CGRect]) -> CGRect? {
        let W = CGFloat(buf.width), H = CGFloat(buf.height)
        let size = max(8, min(W, H) * 0.0125)
        let font = FontStyle(family: .system, weight: .semibold, size: size, tracking: size * 0.02,
                             color: .black, opacity: 0.7, alignment: .left)
        let b = TextRenderer.inkBounds(tagText, style: font)
        let padX = size * 0.45, padY = size * 0.28
        let w = b.width + padX * 2, h = b.height + padY * 2
        guard w < W, h < H else { return nil }
        let gap = max(2, size * 0.3)

        func rect(_ cy: CGFloat) -> CGRect { CGRect(x: (W - w) / 2, y: cy - h / 2, width: w, height: h) }
        var tag = rect(H / 2)
        var step: CGFloat = 0
        while step <= H * 0.5 {
            let options = step == 0 ? [rect(H / 2)] : [rect(H / 2 - step), rect(H / 2 + step)]
            if let free = options.first(where: { c in
                c.minY >= 0 && c.maxY <= H && !avoid.contains { $0.insetBy(dx: -gap, dy: -gap).intersects(c) }
            }) { tag = free; break }
            step += h / 2
        }

        let line = max(1, (h * 0.06).rounded())
        buf.fill(tag, color: RGBA(150, 150, 155), alpha: 0.45, cornerRadius: h / 2)
        buf.fill(tag.insetBy(dx: line, dy: line), color: .white, alpha: 0.55, cornerRadius: h / 2 - line)
        let origin = CGPoint(x: tag.minX + padX - b.minX, y: tag.midY + b.midY)
        TextRenderer.draw(tagText, style: font, origin: origin, in: &buf)
        return tag
    }

    /// Etiqueta pequeña "editado" pegada a la zona cambiada. Devuelve su rectángulo.
    @discardableResult
    static func drawTag(_ buf: inout ImageBuffer, near r: CGRect, avoid: [CGRect]) -> CGRect? {
        let W = CGFloat(buf.width), H = CGFloat(buf.height)
        let size = min(max(9, r.height * 0.34), max(9, H * 0.011))
        let font = FontStyle(family: .system, weight: .semibold, size: size, tracking: size * 0.02,
                             color: .black, opacity: 0.7, alignment: .left)
        let b = TextRenderer.inkBounds(tagText, style: font)
        let padX = size * 0.45, padY = size * 0.28
        let w = b.width + padX * 2, h = b.height + padY * 2
        let gap = max(2, size * 0.2)

        // Posiciones candidatas, en orden de preferencia.
        let candidates = [
            CGRect(x: r.maxX - w, y: r.minY - h - gap, width: w, height: h),   // arriba a la derecha
            CGRect(x: r.maxX - w, y: r.maxY + gap, width: w, height: h),       // abajo a la derecha
            CGRect(x: r.maxX + gap, y: r.midY - h / 2, width: w, height: h),   // a la derecha
            CGRect(x: r.minX, y: r.minY - h - gap, width: w, height: h),       // arriba a la izquierda
            CGRect(x: r.minX - w - gap, y: r.midY - h / 2, width: w, height: h) // a la izquierda
        ]
        let bounds = CGRect(x: 0, y: 0, width: W, height: H)
        let inside = candidates.filter { bounds.contains($0) }
        let free = inside.first { c in !avoid.contains { $0.intersects(c) } }
        guard let tag = free ?? inside.first ?? clampedFirst(candidates[0], bounds) else { return nil }

        let line = max(1, (h * 0.06).rounded())
        buf.fill(tag, color: RGBA(150, 150, 155), alpha: 0.45, cornerRadius: h / 2)
        buf.fill(tag.insetBy(dx: line, dy: line), color: .white, alpha: 0.55, cornerRadius: h / 2 - line)
        let origin = CGPoint(x: tag.minX + padX - b.minX, y: tag.midY + b.midY)
        TextRenderer.draw(tagText, style: font, origin: origin, in: &buf)
        return tag
    }

    /// Sello pequeño en la esquina más despejada (la de menos variación de color y sin textos).
    @discardableResult
    static func drawCornerSeal(_ buf: inout ImageBuffer, avoid: [CGRect]) -> CGRect {
        let W = CGFloat(buf.width), H = CGFloat(buf.height)
        let size = max(10, min(W, H) * 0.021)
        let font = FontStyle(family: .system, weight: .medium, size: size, tracking: size * 0.01,
                             color: .white, alignment: .left)
        let b = TextRenderer.inkBounds(sealText, style: font)
        let padX = size * 0.6, padY = size * 0.38
        let w = b.width + padX * 2, h = b.height + padY * 2
        let m = max(6, min(W, H) * 0.025)

        let corners = [
            CGRect(x: W - m - w, y: H - m - h, width: w, height: h),  // abajo a la derecha
            CGRect(x: m, y: H - m - h, width: w, height: h),          // abajo a la izquierda
            CGRect(x: W - m - w, y: m, width: w, height: h),          // arriba a la derecha
            CGRect(x: m, y: m, width: w, height: h)                   // arriba a la izquierda
        ]
        var best = corners[0], bestScore = Double.infinity
        for (i, c) in corners.enumerated() {
            var score = busyness(buf, c) + Double(i) * 0.5
            if avoid.contains(where: { $0.intersects(c) }) { score += 1000 }
            if score < bestScore { bestScore = score; best = c }
        }
        buf.fill(best, color: RGBA(20, 20, 22), alpha: 0.55, cornerRadius: h / 2)
        let origin = CGPoint(x: best.minX + padX - b.minX, y: best.midY + b.midY)
        TextRenderer.draw(sealText, style: font, origin: origin, in: &buf)
        return best
    }

    /// Franja clásica de la primera versión: negra, 3 % de la altura, texto blanco en negrita.
    @discardableResult
    static func drawClassicBanner(_ buf: inout ImageBuffer) -> CGRect {
        let W = CGFloat(buf.width), H = CGFloat(buf.height)
        let bh = max(24, (H * 0.03).rounded())
        let banner = CGRect(x: 0, y: H - bh, width: W, height: bh)
        buf.fill(banner, color: .black, alpha: 0.72)
        var font = FontStyle(family: .system, weight: .bold, size: bh * 0.48, tracking: bh * 0.48 * 0.06,
                             color: .white, alignment: .center)
        var b = TextRenderer.inkBounds(classicText, style: font)
        if b.width > W * 0.92 {
            let k = (W * 0.92) / b.width
            font.size *= k; font.tracking *= k
            b = TextRenderer.inkBounds(classicText, style: font)
        }
        let origin = CGPoint(x: W / 2 - b.midX, y: H - bh / 2 + b.midY)
        TextRenderer.draw(classicText, style: font, origin: origin, in: &buf)
        return banner
    }

    /// Franja fina abajo (≈1,4 % de la altura).
    @discardableResult
    static func drawThinStrip(_ buf: inout ImageBuffer) -> CGRect {
        let W = CGFloat(buf.width), H = CGFloat(buf.height)
        let bh = max(14, (H * 0.014).rounded())
        let strip = CGRect(x: 0, y: H - bh, width: W, height: bh)
        buf.fill(strip, color: RGBA(20, 20, 22), alpha: 0.5)
        var font = FontStyle(family: .system, weight: .semibold, size: bh * 0.58, tracking: bh * 0.06,
                             color: .white, alignment: .center)
        var b = TextRenderer.inkBounds(stripText, style: font)
        if b.width > W * 0.9 {
            let k = (W * 0.9) / b.width
            font.size *= k; font.tracking *= k
            b = TextRenderer.inkBounds(stripText, style: font)
        }
        let origin = CGPoint(x: W / 2 - b.midX, y: H - bh / 2 + b.midY)
        TextRenderer.draw(stripText, style: font, origin: origin, in: &buf)
        return strip
    }

    /// Desviación estándar de la luminancia en un rectángulo (0 = color plano).
    static func busyness(_ buf: ImageBuffer, _ r: CGRect) -> Double {
        let p = PixelRect(r, clampedTo: buf.width, buf.height)
        guard !p.isEmpty else { return .infinity }
        var sum = 0.0, sq = 0.0, n = 0.0
        let step = max(1, min(p.width, p.height) / 24)
        for y in stride(from: p.y, to: p.y + p.height, by: step) {
            for x in stride(from: p.x, to: p.x + p.width, by: step) {
                let c = buf.pixel(x, y)
                let l = 0.299 * Double(c.r) + 0.587 * Double(c.g) + 0.114 * Double(c.b)
                sum += l; sq += l * l; n += 1
            }
        }
        let mean = sum / n
        return max(0, sq / n - mean * mean).squareRoot()
    }

    private static func clampedFirst(_ r: CGRect, _ bounds: CGRect) -> CGRect? {
        guard r.width <= bounds.width, r.height <= bounds.height else { return nil }
        let x = min(max(0, r.minX), bounds.width - r.width)
        let y = min(max(0, r.minY), bounds.height - r.height)
        return CGRect(x: x, y: y, width: r.width, height: r.height)
    }
}
