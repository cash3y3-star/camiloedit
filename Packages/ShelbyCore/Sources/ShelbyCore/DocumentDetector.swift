import CoreGraphics
import Foundation

/// Señales encontradas en una captura y la decisión final.
public struct DocumentSignals: Equatable {
    /// Palabras propias de comprobantes, apuestas, bancos o casas de apuestas.
    public var strongTerms: [String] = []
    /// Palabras comunes que solas no significan nada (total, valor, cuenta, pago…).
    public var weakTerms: [String] = []
    public var currencyAmounts = 0
    public var plainAmounts = 0
    public var references = 0
    public var dates = 0
    /// Filas "etiqueta … valor" (estructura típica de comprobante).
    public var keyValueRows = 0
    /// Señales de chat o red social (restan).
    public var chatCues: [String] = []
    public var socialCues: [String] = []
    public var score: Double = 0
    public var isDocument: Bool = false

    public var summary: String {
        "puntaje \(String(format: "%.1f", score)) → \(isDocument ? "COMPROBANTE" : "normal") | fuertes \(strongTerms) débiles \(weakTerms) " +
        "moneda \(currencyAmounts) cifras \(plainAmounts) ref \(references) fechas \(dates) filas \(keyValueRows) " +
        "chat \(chatCues) social \(socialCues)"
    }
}

/// Decide si una captura es un comprobante, apuesta, saldo o registro financiero.
///
/// Ninguna palabra sola basta: se suman señales con distinto peso y se restan las de chats
/// y redes sociales. Se considera comprobante desde `threshold` puntos.
public enum DocumentDetector {
    public static let threshold = 4.0

    /// Términos que por sí solos indican un documento financiero o de apuestas (sin tildes, minúsculas).
    static let strongTerms: [String] = [
        // Tipos de documento y operaciones
        "comprobante", "transferencia", "transferiste", "te transfirieron", "recibo de pago", "recibo",
        "factura", "consignacion", "transaccion", "deposito", "retiro", "envio de dinero", "enviaste",
        "recibiste", "pago exitoso", "pago aprobado", "saldo disponible", "saldo actual", "saldo total",
        "extracto", "movimientos", "numero de aprobacion", "codigo de autorizacion", "cuenta de ahorros",
        "cuenta corriente", "receipt", "invoice", "transaction", "transfer sent", "payment received",
        // Apuestas
        "apuesta", "apostado", "boleto", "ticket de apuesta", "reembolso potencial", "ganancia potencial",
        "posible ganancia", "pago potencial", "cuota total", "combinada", "parlay", "cash out", "cashout",
        // Bancos, billeteras y casas de apuestas
        "nequi", "daviplata", "bancolombia", "davivienda", "bbva", "banco de bogota", "scotiabank",
        "colpatria", "nubank", "rappipay", "movii", "paypal", "zelle", "western union",
        "rushbet", "wplay", "betplay", "codere", "betsson", "bet365", "1xbet", "betano", "yajuego",
        "luckia", "sportium", "stake.com"
    ]

    static let weakTerms: [String] = [
        "total", "valor", "cuenta", "pago", "pagar", "saldo", "monto", "fecha", "referencia", "estado",
        "aprobado", "aprobada", "exitoso", "exitosa", "costo", "cuota", "banco", "nit", "cedula", "balance",
        "amount", "paid", "payment"
    ]

    static let chatTerms: [String] = [
        "escribiendo", "en linea", "ult. vez", "ultima vez", "visto", "mensaje", "responder", "reenviado",
        "grabando audio", "toca para", "typing", "online", "last seen"
    ]

    static let socialTerms: [String] = [
        "me gusta", "comentar", "comentarios", "compartir", "seguidores", "siguiendo", "seguir",
        "publicacion", "ver traduccion", "respuestas", "reposts", "retweet", "reels", "historias",
        "likes", "followers"
    ]

    // MARK: - Entrada

    /// Solo con los textos (sin posiciones).
    public static func analyze(texts: [String]) -> DocumentSignals {
        evaluate(lines: texts, keyValueRows: 0)
    }

    /// Con las cajas detectadas: también mide la estructura de filas "etiqueta … valor".
    public static func analyze(_ detections: [DetectedText], imageWidth: CGFloat) -> DocumentSignals {
        // Reconstruir líneas (las palabras de una misma línea de Vision comparten lineIndex).
        let grouped = Dictionary(grouping: detections, by: { $0.lineIndex })
        let lines = grouped.keys.sorted().map { k in
            grouped[k]!.sorted { $0.rect.minX < $1.rect.minX }.map(\.text).joined(separator: " ")
        }
        let boxes = grouped.keys.sorted().map { k in
            (rect: grouped[k]!.map(\.rect).reduce(CGRect.null) { $0.union($1) },
             text: grouped[k]!.map(\.text).joined(separator: " "))
        }
        return evaluate(lines: lines, keyValueRows: keyValueRows(boxes, imageWidth: imageWidth))
    }

    // MARK: - Evaluación

    static func evaluate(lines: [String], keyValueRows: Int) -> DocumentSignals {
        let text = " " + lines.map(fold).joined(separator: " \n ") + " "
        var s = DocumentSignals()
        s.strongTerms = strongTerms.filter { contains(text, $0) }
        s.weakTerms = weakTerms.filter { contains(text, $0) }
        s.chatCues = chatTerms.filter { contains(text, $0) }
        s.socialCues = socialTerms.filter { contains(text, $0) }
        if count(text, #"(^|\s)@[a-z0-9_.]{3,}"#) > 0 { s.socialCues.append("@usuario") }
        if count(text, #"(^|\s)#[a-z][a-z0-9_]{2,}"#) > 0 { s.socialCues.append("#etiqueta") }
        // Las capturas de chat tienen la hora en muchos mensajes (la barra de estado aporta solo una).
        if count(text, #"\b\d{1,2}:\d{2}\b"#) >= 4 { s.chatCues.append("horas de mensajes") }

        let currency = #"(\$|col\$|us\$|€)\s?\d[\d.,\s]*\d|\b(cop|usd|eur|mxn|clp|pen|ars)\s?\d[\d.,\s]*\d|\d[\d.,\s]*\d\s?(col\$|cop|usd|eur|€|pesos)(?![a-z0-9])"#
        s.currencyAmounts = count(text, currency)
        s.plainAmounts = count(text, #"\b\d{1,3}([.,]\d{3})+(,\d{2})?\b|\b\d{1,3}( \d{3})+\b"#)
        s.references = count(text, #"\b\d{7,}\b"#)
            + count(text, #"(n[º°o]\.?|ref\.?|referencia|aprobacion|autorizacion)\s*:?\s*[a-z]*\d[a-z0-9-]{3,}"#)
            + count(text, #"\b(?=[a-z0-9]*\d)(?=[a-z0-9]*[a-z])[a-z0-9]{7,12}\b"#)
        s.dates = count(text, #"\b\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4}\b"#)
            + count(text, #"\b\d{1,2}\s+(de\s+)?(ene|feb|mar|abr|may|jun|jul|ago|sep|oct|nov|dic)[a-z]*\.?\s+(de\s+)?\d{4}\b"#)
        s.keyValueRows = keyValueRows

        var score = min(6, 3 * Double(s.strongTerms.count))
        if s.currencyAmounts >= 2 { score += 3 } else if s.currencyAmounts == 1 { score += 2 }
        else if s.plainAmounts > 0 { score += 1 }
        if s.references > 0 { score += 1.5 }
        if s.dates > 0 { score += 1 }
        score += min(1.5, 0.5 * Double(s.weakTerms.count))
        if keyValueRows >= 3 { score += 2 } else if keyValueRows == 2 { score += 1 }
        // Chats y redes restan, pero nunca anulan un comprobante claro (dos o más términos fuertes).
        if s.strongTerms.count < 2 {
            score -= min(3, Double(s.chatCues.count + s.socialCues.count))
        }
        s.score = score
        s.isDocument = score >= threshold
        return s
    }

    /// Filas con una etiqueta a la izquierda y un valor con cifras a la derecha, a la misma altura.
    static func keyValueRows(_ boxes: [(rect: CGRect, text: String)], imageWidth W: CGFloat) -> Int {
        guard W > 0 else { return 0 }
        let lefts = boxes.filter { $0.rect.minX < W * 0.35 && $0.rect.maxX < W * 0.6 }
        let rights = boxes.filter { $0.rect.maxX > W * 0.65 && $0.rect.minX > W * 0.35 &&
            $0.text.rangeOfCharacter(from: .decimalDigits) != nil }
        var rows = 0
        for l in lefts {
            let match = rights.contains { r in
                let overlap = min(l.rect.maxY, r.rect.maxY) - max(l.rect.minY, r.rect.minY)
                return overlap > 0.5 * min(l.rect.height, r.rect.height)
            }
            if match { rows += 1 }
        }
        return rows
    }

    // MARK: - Utilidades

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es"))
    }

    /// Palabra o frase completa (no dentro de otra palabra: "bet" no cuenta en "alfabeto").
    static func contains(_ text: String, _ term: String) -> Bool {
        let p = "(^|[^a-z0-9])" + NSRegularExpression.escapedPattern(for: term) + "($|[^a-z0-9])"
        return text.range(of: p, options: .regularExpression) != nil
    }

    static func count(_ text: String, _ pattern: String) -> Int {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return re.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }
}
