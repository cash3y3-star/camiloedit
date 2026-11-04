import CoreGraphics
import Foundation
import XCTest
@testable import ShelbyCore

/// Pantallas de prueba dibujadas con texto real y leídas con el OCR de Apple (Vision),
/// igual que en la app. Cada caso imprime sus señales para revisar el resultado.
private struct Screen {
    var buf: ImageBuffer
    init(_ w: Int = 900, _ h: Int = 1700, bg: RGBA = RGBA(242, 242, 247)) {
        buf = ImageBuffer(width: w, height: h, fill: bg)
    }
    mutating func box(_ r: CGRect, _ c: RGBA, radius: CGFloat = 24) { buf.fill(r, color: c, cornerRadius: radius) }
    mutating func text(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 40, weight: FontWeight = .regular,
                       color: RGBA = RGBA(28, 28, 30), right: Bool = false) {
        let st = FontStyle(weight: weight, size: size, color: color)
        let b = TextRenderer.inkBounds(s, style: st)
        TextRenderer.draw(s, style: st, origin: CGPoint(x: right ? x - b.maxX : x, y: y), in: &buf)
    }
    func detect(_ name: String) throws -> DocumentSignals {
        let img = try XCTUnwrap(buf.makeCGImage())
        let found = try TextRecognizer.recognize(img)
        let s = DocumentDetector.analyze(found, imageWidth: CGFloat(buf.width))
        print("DETECTOR [\(name)] \(s.summary)")
        return s
    }
}

private func fixture(_ name: String) throws -> CGImage {
    let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "jpg", subdirectory: "Fixtures"))
    return try ImageLoader.load(Data(contentsOf: url))
}

private func detectFixture(_ name: String) throws -> DocumentSignals {
    let img = try fixture(name)
    let found = try TextRecognizer.recognize(img)
    let s = DocumentDetector.analyze(found, imageWidth: CGFloat(img.width))
    print("DETECTOR [\(name)] \(s.summary)")
    return s
}

final class NormalImagesAreNotDocumentsTests: XCTestCase {
    func testChat() throws {
        var s = Screen(bg: RGBA(229, 221, 213))
        s.text("Camilo", 120, 90, size: 44, weight: .semibold)
        s.text("en línea", 120, 140, size: 32, color: RGBA(100, 100, 100))
        let msgs: [(String, String, Bool)] = [
            ("Hola, ¿cómo vas?", "9:41", false), ("Bien, ya te pago el total", "9:42", true),
            ("Son 50.000 de la cuenta", "9:42", true), ("Listo, mañana te envío", "9:43", false),
            ("Dale, quedo pendiente", "9:44", true)
        ]
        for (i, m) in msgs.enumerated() {
            let y = CGFloat(260 + i * 150)
            let x: CGFloat = m.2 ? 300 : 40
            s.box(CGRect(x: x, y: y, width: 560, height: 110), m.2 ? RGBA(217, 253, 211) : .white)
            s.text(m.0, x + 24, y + 58, size: 34)
            s.text(m.1, x + 536, y + 96, size: 24, color: RGBA(110, 110, 110), right: true)
        }
        XCTAssertFalse(try s.detect("chat").isDocument)
    }

    func testSocialPost() throws {
        var s = Screen(bg: .white)
        s.text("camilo.rey", 120, 110, size: 38, weight: .semibold)
        s.box(CGRect(x: 0, y: 160, width: 900, height: 820), RGBA(60, 90, 140), radius: 0)
        s.text("1.234 Me gusta", 40, 1060, size: 36, weight: .semibold)
        s.text("Promo hoy: valor $ 20.000", 40, 1120, size: 36)
        s.text("#futbol #domingo", 40, 1180, size: 34, color: RGBA(0, 55, 107))
        s.text("Ver los 45 comentarios", 40, 1240, size: 32, color: RGBA(140, 140, 140))
        s.text("Comentar", 40, 1320, size: 32); s.text("Compartir", 300, 1320, size: 32)
        XCTAssertFalse(try s.detect("publicacion").isDocument)
    }

    func testPhotograph() throws {
        var s = Screen(1000, 750)
        var seed: UInt32 = 3
        for y in 0..<750 {
            for x in 0..<1000 {
                seed = seed &* 1664525 &+ 1013904223
                let n = Int(seed >> 28)
                s.buf.setPixel(x, y, RGBA(UInt8(min(255, 90 + y / 6 + n)), UInt8(min(255, 130 + x / 12 + n)), UInt8(min(255, 200 - y / 8 + n))))
            }
        }
        s.box(CGRect(x: 300, y: 380, width: 400, height: 300), RGBA(40, 110, 50), radius: 160)
        XCTAssertFalse(try s.detect("fotografia").isDocument)
    }

    func testSettingsApp() throws {
        var s = Screen()
        s.text("Ajustes", 40, 160, size: 64, weight: .bold)
        let rows = [("Cuenta", ""), ("Privacidad", ""), ("Notificaciones", "Activadas"),
                    ("Almacenamiento", "12,5 GB"), ("Valor predeterminado", "10"), ("Versión", "2.4.1")]
        for (i, r) in rows.enumerated() {
            let y = CGFloat(300 + i * 120)
            s.box(CGRect(x: 30, y: y - 70, width: 840, height: 100), .white, radius: 0)
            s.text(r.0, 60, y, size: 38)
            if !r.1.isEmpty { s.text(r.1, 840, y, size: 38, color: RGBA(140, 140, 145), right: true) }
        }
        XCTAssertFalse(try s.detect("ajustes").isDocument)
    }

    func testRealTelegramScreenshot() throws {
        XCTAssertFalse(try detectFixture("telegram-real").isDocument)
    }

    func testCommonWordsNearNumbersAreNotEnough() {
        let cases: [[String]] = [
            ["Total", "3"], ["Valor 25"], ["Cuenta", "12 seguidores"], ["Pago", "mañana a las 5"],
            ["Saldo 40"], ["Te pago el total mañana", "son 50.000"], ["El alfabeto", "es largo"],
            ["Hola", "nos vemos mañana"], ["Total de goles: 3", "Valor del jugador alto"]
        ]
        for c in cases {
            let s = DocumentDetector.analyze(texts: c)
            XCTAssertFalse(s.isDocument, "\(c) → \(s.summary)")
        }
    }
}

final class FinancialDocumentsAreDetectedTests: XCTestCase {
    func testTransferReceipt() throws {
        var s = Screen()
        s.text("Comprobante", 300, 200, size: 56, weight: .bold)
        s.box(CGRect(x: 40, y: 260, width: 820, height: 1000), .white)
        s.text("Transferencia exitosa", 220, 360, size: 42, weight: .semibold, color: RGBA(30, 140, 60))
        s.text("$ 250.000", 250, 500, size: 96, weight: .bold)
        let rows = [("Para", "Camilo Rey"), ("Cuenta", "Ahorros 4821"), ("Referencia", "M8823104"),
                    ("Fecha", "04/11/2026"), ("Costo", "$ 0")]
        for (i, r) in rows.enumerated() {
            let y = CGFloat(680 + i * 110)
            s.text(r.0, 90, y, size: 36, color: RGBA(110, 110, 115))
            s.text(r.1, 810, y, size: 36, weight: .medium, right: true)
        }
        XCTAssertTrue(try s.detect("transferencia").isDocument)
    }

    func testBankBalance() throws {
        var s = Screen()
        s.text("Bancolombia", 40, 140, size: 52, weight: .bold)
        s.text("Cuenta de ahorros", 40, 300, size: 40)
        s.text("Saldo disponible", 40, 380, size: 36, color: RGBA(110, 110, 115))
        s.text("$ 1.250.340,50", 40, 500, size: 88, weight: .bold)
        s.text("Movimientos", 40, 680, size: 44, weight: .semibold)
        XCTAssertTrue(try s.detect("saldo").isDocument)
    }

    func testInvoice() throws {
        var s = Screen(bg: .white)
        s.text("Factura de venta", 40, 160, size: 56, weight: .bold)
        s.text("NIT 900.123.456-7", 40, 260, size: 36)
        s.text("Fecha", 40, 360, size: 36); s.text("04/11/2026", 860, 360, size: 36, right: true)
        s.text("Producto", 40, 460, size: 36); s.text("$ 79.900", 860, 460, size: 36, right: true)
        s.text("Envío", 40, 560, size: 36); s.text("$ 10.000", 860, 560, size: 36, right: true)
        s.text("Total a pagar", 40, 680, size: 40, weight: .bold); s.text("$ 89.900", 860, 680, size: 40, weight: .bold, right: true)
        XCTAssertTrue(try s.detect("factura").isDocument)
    }

    func testBetSlip() throws {
        var s = Screen()
        s.text("Rushbet", 40, 140, size: 56, weight: .heavy, color: RGBA(0, 120, 60))
        s.text("Apuesta simple", 40, 280, size: 44, weight: .semibold)
        let rows = [("Cuota", "1,85"), ("Monto", "$ 50.000"), ("Ganancia potencial", "$ 92.500"), ("Estado", "Abierta")]
        for (i, r) in rows.enumerated() {
            let y = CGFloat(420 + i * 110)
            s.text(r.0, 40, y, size: 38, color: RGBA(110, 110, 115))
            s.text(r.1, 860, y, size: 38, weight: .semibold, right: true)
        }
        XCTAssertTrue(try s.detect("apuesta").isDocument)
    }

    func testRealBetScreenshot() throws {
        XCTAssertTrue(try detectFixture("apuesta-real").isDocument)
    }

    func testTextOnlyFinancialCases() {
        let cases: [[String]] = [
            ["Comprobante de pago", "$ 50.000"], ["Transferencia exitosa", "Nequi"],
            ["Tu apuesta", "Cuota 1.85", "Ganancia $ 185.000"], ["Saldo disponible", "1.250.000"],
            ["Detalles de la apuesta", "Apuesta: 150 000 COL$", "Reembolso potencial: 289 500 COL$"],
            ["Daviplata", "Enviaste $ 30.000", "Aprobado"]
        ]
        for c in cases {
            let s = DocumentDetector.analyze(texts: c)
            XCTAssertTrue(s.isDocument, "\(c) → \(s.summary)")
        }
    }

    func testCurrencyAfterTheNumber() {
        XCTAssertEqual(DocumentDetector.analyze(texts: ["150 000 COL$"]).currencyAmounts, 1)
        XCTAssertEqual(DocumentDetector.analyze(texts: ["25,90 €"]).currencyAmounts, 1)
        XCTAssertEqual(DocumentDetector.analyze(texts: ["50.000 COP"]).currencyAmounts, 1)
    }

    func testChatCuesDoNotCancelAClearReceipt() {
        let s = DocumentDetector.analyze(texts: ["Comprobante", "Transferencia exitosa", "$ 80.000",
                                                 "en línea", "9:41", "9:42", "9:43", "9:44", "Me gusta"])
        XCTAssertTrue(s.isDocument, s.summary)
    }
}
