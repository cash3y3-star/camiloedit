import CoreGraphics
import Foundation

/// Identifica las imágenes exportadas como EDITADAS.
///
/// - Siempre: aviso en los metadatos del archivo.
/// - Si la captura parece un comprobante, recibo o registro: franja visible "EDITADA · SHELBY PHOTO EDIT"
///   y una etiqueta "EDITADO" junto a cada zona cambiada, para que no pase por auténtica.
/// - Imágenes normales (chats, publicaciones, apps): sin marca visible.
public enum Provenance {
    public static let bannerText = "EDITADA · SHELBY PHOTO EDIT"
    public static let tagText = "EDITADO"
    public static let metadataText = "Imagen EDITADA con SHELBY PHOTO EDIT. No es un documento original."

    static let keywords: [String] = [
        "comprobante", "transferencia", "transferiste", "recibo", "factura", "pago", "pagado", "pagaste",
        "saldo", "referencia", "banco", "cuenta", "nequi", "daviplata", "bancolombia", "davivienda",
        "transacción", "transaccion", "aprobado", "aprobada", "exitosa", "exitoso", "total", "monto",
        "valor", "depósito", "deposito", "retiro", "envío", "envio", "enviaste", "recibiste", "nit",
        "cédula", "cedula", "cuota", "consignación", "consignacion", "movimiento", "certificado",
        "receipt", "payment", "transfer", "invoice", "balance", "amount", "paid", "transaction"
    ]

    /// true si los textos detectados se parecen a un comprobante o documento.
    public static func looksLikeDocument(_ texts: [String]) -> Bool {
        let joined = texts.joined(separator: " ").lowercased()
        let hits = keywords.filter { joined.contains($0) }.count
        let money = joined.range(of: #"(\$|cop|usd|€)\s?\d|\d[\d.,]*\s?(cop|usd|€)|\d{1,3}([.,]\d{3})+"#,
                                 options: .regularExpression) != nil
        return hits >= 2 || (hits >= 1 && money)
    }

    public static func stamp(_ image: CGImage, editedRects: [CGRect], documentLike: Bool) -> CGImage {
        guard var buf = ImageBuffer(cgImage: image) else { return image }
        stamp(&buf, editedRects: editedRects, documentLike: documentLike)
        return buf.makeCGImage() ?? image
    }

    public static func stamp(_ buf: inout ImageBuffer, editedRects: [CGRect], documentLike: Bool) {
        // Imágenes normales: sin marca visible (solo queda el aviso en los metadatos).
        guard documentLike else { return }
        let W = CGFloat(buf.width), H = CGFloat(buf.height)

        do {
            for r in editedRects where !r.isNull && r.width > 0 {
                let size = max(11, min(r.height * 0.45, H * 0.03))
                let style = FontStyle(family: .system, weight: .heavy, size: size, tracking: size * 0.05,
                                      color: .white, alignment: .left)
                let b = TextRenderer.inkBounds(tagText, style: style)
                let padX = size * 0.4, padY = size * 0.3
                let tagW = b.width + padX * 2, tagH = b.height + padY * 2
                var x = min(max(0, r.maxX - tagW), W - tagW)
                var y = r.minY - tagH - 2
                if y < 0 { y = min(H - tagH, r.maxY + 2) }
                x = max(0, x)
                let tag = CGRect(x: x, y: y, width: tagW, height: tagH)
                buf.fill(tag, color: RGBA(214, 40, 40), alpha: 0.9, cornerRadius: tagH * 0.25)
                let origin = CGPoint(x: tag.minX + padX - b.minX, y: tag.midY + b.midY)
                TextRenderer.draw(tagText, style: style, origin: origin, in: &buf)
            }
        }

        let bh = max(24, (H * 0.03).rounded())
        buf.fill(CGRect(x: 0, y: H - bh, width: W, height: bh), color: .black, alpha: 0.72)
        var size = bh * 0.48
        var style = FontStyle(family: .system, weight: .bold, size: size, tracking: size * 0.06,
                              color: .white, alignment: .center)
        var b = TextRenderer.inkBounds(bannerText, style: style)
        if b.width > W * 0.92 {
            size *= (W * 0.92) / b.width
            style.size = size; style.tracking = size * 0.06
            b = TextRenderer.inkBounds(bannerText, style: style)
        }
        let origin = CGPoint(x: W / 2 - b.midX, y: H - bh / 2 + b.midY)
        TextRenderer.draw(bannerText, style: style, origin: origin, in: &buf)
    }
}
