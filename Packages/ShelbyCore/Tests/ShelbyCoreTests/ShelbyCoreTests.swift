import CoreGraphics
import ImageIO
import XCTest
@testable import ShelbyCore

/// Crea una imagen sintética con un texto en una posición conocida.
private struct Scene {
    var buf: ImageBuffer
    let text: String
    let style: FontStyle
    let origin: CGPoint
    var ink: CGRect { TextLayout.inkRect(text, style: style, origin: origin) }
    /// Caja parecida a la que daría Vision: la tinta con un pequeño margen.
    var visionRect: CGRect { ink.insetBy(dx: -3, dy: -4) }
    var target: DetectedText { DetectedText(text: text, rect: visionRect, confidence: 1, lineIndex: 0) }

    init(text: String, style: FontStyle, width: Int = 700, height: Int = 160,
         background: RGBA = .white, origin: CGPoint = CGPoint(x: 40, y: 100)) {
        var b = ImageBuffer(width: width, height: height, fill: background)
        TextRenderer.draw(text, style: style, origin: origin, in: &b)
        self.buf = b; self.text = text; self.style = style; self.origin = origin
    }
}

private func maxDiffOutside(_ a: ImageBuffer, _ b: ImageBuffer, rect: CGRect) -> Int {
    var worst = 0
    for y in 0..<a.height {
        for x in 0..<a.width where !rect.contains(CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)) {
            let i = a.index(x, y)
            for c in 0..<4 { worst = max(worst, abs(Int(a.data[i + c]) - Int(b.data[i + c]))) }
        }
    }
    return worst
}

final class ImageBufferTests: XCTestCase {
    func testRoundTripIsLossless() throws {
        var buf = ImageBuffer(width: 64, height: 48)
        var seed: UInt32 = 7
        for y in 0..<48 {
            for x in 0..<64 {
                seed = seed &* 1664525 &+ 1013904223
                buf.setPixel(x, y, RGBA(UInt8(seed >> 24), UInt8((seed >> 16) & 255), UInt8((seed >> 8) & 255)))
            }
        }
        let img = try XCTUnwrap(buf.makeCGImage())
        let back = try XCTUnwrap(ImageBuffer(cgImage: img))
        XCTAssertEqual(back.width, 64)
        XCTAssertEqual(back.height, 48)
        XCTAssertEqual(back.data, buf.data)
    }

    func testDisplayP3IsPreserved() throws {
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        var buf = ImageBuffer(width: 10, height: 10, colorSpace: p3, fill: RGBA(200, 30, 90))
        buf.setPixel(3, 3, RGBA(1, 2, 3))
        let img = try XCTUnwrap(buf.makeCGImage())
        let back = try XCTUnwrap(ImageBuffer(cgImage: img))
        XCTAssertEqual(back.colorSpace.name, CGColorSpace.displayP3)
        XCTAssertEqual(back.data, buf.data)
    }
}

final class SegmentationTests: XCTestCase {
    func testDetectsColorsAndInkOnWhite() throws {
        let s = Scene(text: "Saldo 1.234", style: FontStyle(weight: .regular, size: 48, color: RGBA(20, 20, 20)))
        let a = try XCTUnwrap(GlyphSegmenter.analyze(s.buf, textRect: s.visionRect))
        XCTAssertLessThan(a.textColor.distance(to: RGBA(20, 20, 20)), 30)
        XCTAssertLessThan(a.backgroundColor.distance(to: .white), 3)
        XCTAssertTrue(a.backgroundIsFlat)
        XCTAssertEqual(a.inkBounds.minX, s.ink.minX, accuracy: 2.5)
        XCTAssertEqual(a.inkBounds.maxX, s.ink.maxX, accuracy: 2.5)
        XCTAssertEqual(a.inkBounds.minY, s.ink.minY, accuracy: 2.5)
        XCTAssertEqual(a.inkBounds.maxY, s.ink.maxY, accuracy: 2.5)
    }

    func testDetectsColoredTextOnDarkBackground() throws {
        let s = Scene(text: "Total $ 50.000",
                      style: FontStyle(weight: .semibold, size: 40, color: RGBA(52, 199, 89)),
                      background: RGBA(28, 28, 30))
        let a = try XCTUnwrap(GlyphSegmenter.analyze(s.buf, textRect: s.visionRect))
        XCTAssertLessThan(a.textColor.distance(to: RGBA(52, 199, 89)), 30)
        XCTAssertLessThan(a.backgroundColor.distance(to: RGBA(28, 28, 30)), 3)
    }

    func testDoesNotGrabNearbyIcon() throws {
        var s = Scene(text: "Hola", style: FontStyle(size: 44, color: .black))
        // "Icono" a la derecha, fuera de la caja del texto pero dentro del margen analizado.
        let ink = s.ink
        let icon = CGRect(x: s.visionRect.maxX + 6, y: ink.minY, width: 20, height: ink.height)
        s.buf.fill(icon, color: RGBA(0, 122, 255))
        let a = try XCTUnwrap(GlyphSegmenter.analyze(s.buf, textRect: s.visionRect))
        XCTAssertLessThan(a.inkBounds.maxX, icon.minX)
        // Ningún píxel del icono queda marcado para borrar.
        for y in Int(icon.minY)..<Int(icon.maxY) {
            for x in Int(icon.minX)..<Int(icon.maxX) where a.region.contains(x, y) {
                let i = (y - a.region.y) * a.region.width + (x - a.region.x)
                XCTAssertFalse(a.removalMask[i], "icono marcado en \(x),\(y)")
            }
        }
    }
}

final class InpaintingTests: XCTestCase {
    func testRemovesTextOnFlatBackgroundAndKeepsTheRest() throws {
        let bg = RGBA(242, 242, 247)
        let s = Scene(text: "Comprobante 98765", style: FontStyle(weight: .bold, size: 42, color: .black), background: bg)
        let a = try XCTUnwrap(GlyphSegmenter.analyze(s.buf, textRect: s.visionRect))
        var out = s.buf
        Inpainter.fill(&out, region: a.region, mask: a.removalMask)
        for y in a.region.y..<(a.region.y + a.region.height) {
            for x in a.region.x..<(a.region.x + a.region.width) {
                XCTAssertLessThan(out.pixel(x, y).distance(to: bg), 4, "resto de texto en \(x),\(y)")
            }
        }
        XCTAssertEqual(maxDiffOutside(s.buf, out, rect: a.region.cgRect), 0)
    }

    func testReconstructsGradient() throws {
        let W = 600, H = 140
        var buf = ImageBuffer(width: W, height: H)
        func grad(_ x: Int) -> UInt8 { UInt8(110 + 50 * x / (W - 1)) }
        for y in 0..<H { for x in 0..<W { let v = grad(x); buf.setPixel(x, y, RGBA(v, v, 255)) } }
        let style = FontStyle(weight: .medium, size: 40, color: .black)
        let origin = CGPoint(x: 60, y: 90)
        TextRenderer.draw("Gradiente 2026", style: style, origin: origin, in: &buf)
        let ink = TextLayout.inkRect("Gradiente 2026", style: style, origin: origin)
        let a = try XCTUnwrap(GlyphSegmenter.analyze(buf, textRect: ink.insetBy(dx: -3, dy: -4)))
        Inpainter.fill(&buf, region: a.region, mask: a.removalMask)
        var total = 0.0, count = 0.0
        for y in a.region.y..<(a.region.y + a.region.height) {
            for x in a.region.x..<(a.region.x + a.region.width) {
                let v = grad(x)
                total += buf.pixel(x, y).distance(to: RGBA(v, v, 255)); count += 1
            }
        }
        XCTAssertLessThan(total / count, 3)
    }
}

final class FontMatchingTests: XCTestCase {
    private func detect(_ style: FontStyle, text: String = "Saldo disponible") throws -> FontStyle {
        let s = Scene(text: text, style: style)
        let a = try XCTUnwrap(GlyphSegmenter.analyze(s.buf, textRect: s.visionRect))
        return FontMatcher.match(text: text, analysis: a, base: FontStyle(color: a.textColor))
    }

    func testBoldIsDetectedAsHeavy() throws {
        let m = try detect(FontStyle(weight: .bold, size: 44, color: .black))
        XCTAssertGreaterThanOrEqual(m.weight, .semibold)
        XCTAssertEqual(m.size, 44, accuracy: 44 * 0.12)
    }

    func testThinTextIsNotMadeHeavy() throws {
        let m = try detect(FontStyle(weight: .light, size: 44, color: .black))
        XCTAssertLessThanOrEqual(m.weight, .regular)
    }

    func testSystemRegularRoundTrip() throws {
        let m = try detect(FontStyle(family: .system, weight: .regular, size: 36, color: .black))
        XCTAssertTrue([.light, .regular, .medium].contains(m.weight), "\(m.weight)")
        XCTAssertEqual(m.size, 36, accuracy: 36 * 0.12)
    }
}

final class LayoutTests: XCTestCase {
    func testRightAlignmentKeepsRightEdge() {
        let style = FontStyle(size: 40, alignment: .right)
        let ink = CGRect(x: 300, y: 50, width: 120, height: 30)
        let o = TextLayout.origin(for: "1.500.000", style: style, anchoredTo: ink, baselineY: 80)
        let r = TextLayout.inkRect("1.500.000", style: style, origin: o)
        XCTAssertEqual(r.maxX, ink.maxX, accuracy: 0.5)
    }

    func testFitShrinksLongText() {
        let style = FontStyle(size: 40)
        let text = "Un texto bastante más largo"
        let full = TextRenderer.inkBounds(text, style: style).width
        let target = full * 0.7
        let fitted = TextLayout.fitted(text, style: style, maxWidth: target)
        XCTAssertLessThan(fitted.size, 40)
        XCTAssertLessThanOrEqual(TextRenderer.inkBounds(text, style: fitted).width, target + 0.5)
    }

    func testFitNeverGoesBelowHalfSize() {
        let style = FontStyle(size: 40)
        let fitted = TextLayout.fitted("Un texto bastante más largo", style: style, maxWidth: 50)
        XCTAssertEqual(fitted.size, 20, accuracy: 0.01)
    }

    func testAvailableWidthStopsAtNeighbor() {
        let ink = CGRect(x: 40, y: 50, width: 100, height: 30)
        let neighbor = CGRect(x: 200, y: 48, width: 80, height: 34)
        let w = TextLayout.availableWidth(ink: ink, alignment: .left, neighbors: [neighbor], imageWidth: 1000)
        XCTAssertLessThan(w, 160)
        XCTAssertGreaterThanOrEqual(w, 100)
    }
}

final class EngineTests: XCTestCase {
    func testReplaceTextOnlyTouchesEditedRegion() throws {
        let s = Scene(text: "500", style: FontStyle(weight: .semibold, size: 48, color: RGBA(30, 30, 30)),
                      background: RGBA(250, 250, 250))
        let original = try XCTUnwrap(s.buf.makeCGImage())
        let analysis = try XCTUnwrap(EditorEngine.analyze(image: original, target: s.target))
        let req = EditRequest(target: s.target, newText: "800", style: analysis.style,
                              originalStyle: analysis.style, autoFit: true)
        let result = try XCTUnwrap(EditorEngine.apply(req, analysis: analysis.glyphs, to: original, neighbors: []))
        let after = try XCTUnwrap(ImageBuffer(cgImage: result.image))
        XCTAssertEqual(after.width, s.buf.width)
        XCTAssertEqual(after.height, s.buf.height)
        XCTAssertEqual(maxDiffOutside(s.buf, after, rect: result.editedRect), 0)
        XCTAssertNotEqual(after.data, s.buf.data)

        // El texto nuevo queda en la misma línea base y con el mismo borde izquierdo.
        let a2 = try XCTUnwrap(GlyphSegmenter.analyze(after, textRect: s.visionRect))
        XCTAssertEqual(a2.inkBounds.minX, s.ink.minX, accuracy: 3)
        XCTAssertEqual(a2.inkBounds.maxY, s.ink.maxY, accuracy: 3)
        XCTAssertEqual(a2.inkBounds.height, s.ink.height, accuracy: 3)
    }

    func testEmptyTextJustErases() throws {
        let s = Scene(text: "Borrar", style: FontStyle(size: 40, color: .black))
        let img = try XCTUnwrap(s.buf.makeCGImage())
        let analysis = try XCTUnwrap(EditorEngine.analyze(image: img, target: s.target))
        let req = EditRequest(target: s.target, newText: "", style: analysis.style, originalStyle: analysis.style)
        let result = try XCTUnwrap(EditorEngine.apply(req, analysis: analysis.glyphs, to: img, neighbors: []))
        let after = try XCTUnwrap(ImageBuffer(cgImage: result.image))
        for y in 0..<after.height { for x in 0..<after.width {
            XCTAssertLessThan(after.pixel(x, y).distance(to: .white), 4)
        } }
    }
}

final class RecognitionTests: XCTestCase {
    func testRecognizesWordsAndNumbers() throws {
        let s = Scene(text: "Hola Mundo 2026", style: FontStyle(weight: .regular, size: 64, color: .black),
                      width: 900, height: 200, origin: CGPoint(x: 40, y: 120))
        let img = try XCTUnwrap(s.buf.makeCGImage())
        let found = try TextRecognizer.recognize(img, splitWords: true)
        let words = found.map { $0.text }
        XCTAssertTrue(words.contains("2026"), "\(words)")
        XCTAssertTrue(words.contains { $0.lowercased() == "hola" }, "\(words)")
        let number = try XCTUnwrap(found.first { $0.text == "2026" })
        // La caja del número cae sobre la última parte del texto dibujado.
        XCTAssertGreaterThan(number.rect.midX, s.ink.midX)
        XCTAssertTrue(number.rect.intersects(s.ink))
    }

    func testTokenizerKeepsAmountsTogether() {
        let s = "Saldo $1.234,56  COP"
        XCTAssertEqual(TextRecognizer.tokenRanges(s).map { String(s[$0]) }, ["Saldo", "$1.234,56", "COP"])
    }
}

final class ProvenanceTests: XCTestCase {
    func testDocumentDetection() {
        XCTAssertTrue(Provenance.looksLikeDocument(["Comprobante de pago", "$ 50.000"]))
        XCTAssertTrue(Provenance.looksLikeDocument(["Transferencia exitosa", "Nequi"]))
        XCTAssertFalse(Provenance.looksLikeDocument(["Hola", "nos vemos mañana"]))
    }

    func testStampKeepsSizeAndMarksBottom() throws {
        let buf = ImageBuffer(width: 400, height: 800, fill: .white)
        let img = try XCTUnwrap(buf.makeCGImage())
        let stamped = Provenance.stamp(img, editedRects: [CGRect(x: 100, y: 300, width: 120, height: 40)], documentLike: true)
        let out = try XCTUnwrap(ImageBuffer(cgImage: stamped))
        XCTAssertEqual(out.width, 400)
        XCTAssertEqual(out.height, 800)
        XCTAssertEqual(out.pixel(5, 5), .white)
        XCTAssertNotEqual(out.pixel(2, 798), .white)
        // Etiqueta "EDITADO" junto a la zona editada.
        var tagged = false
        for y in 260..<300 { for x in 100..<220 where out.pixel(x, y) != .white { tagged = true } }
        XCTAssertTrue(tagged)
    }

    func testNormalImageHasNoVisibleMark() throws {
        var buf = ImageBuffer(width: 300, height: 600, fill: RGBA(30, 60, 90))
        buf.setPixel(10, 590, RGBA(1, 2, 3))
        let img = try XCTUnwrap(buf.makeCGImage())
        let stamped = Provenance.stamp(img, editedRects: [CGRect(x: 50, y: 50, width: 100, height: 30)], documentLike: false)
        let out = try XCTUnwrap(ImageBuffer(cgImage: stamped))
        XCTAssertEqual(out.data, buf.data)
    }
}

final class ExportTests: XCTestCase {
    func testPNGKeepsDimensionsAndMetadata() throws {
        let buf = ImageBuffer(width: 321, height: 123, fill: RGBA(10, 20, 30))
        let img = try XCTUnwrap(buf.makeCGImage())
        let data = try ImageExporter.encode(img, as: .png)
        let src = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let back = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
        XCTAssertEqual(back.width, 321)
        XCTAssertEqual(back.height, 123)
        let decoded = try XCTUnwrap(ImageBuffer(cgImage: back))
        XCTAssertEqual(decoded.data, buf.data)
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let text = "\(png) \(tiff)"
        XCTAssertTrue(text.contains("EDITADA") || data.range(of: Data("EDITADA".utf8)) != nil)
    }

    func testJPEGKeepsDimensions() throws {
        let buf = ImageBuffer(width: 200, height: 100, fill: RGBA(200, 100, 50))
        let img = try XCTUnwrap(buf.makeCGImage())
        let data = try ImageExporter.encode(img, as: .jpeg(quality: 0.95))
        let back = try ImageLoader.load(data)
        XCTAssertEqual(back.width, 200)
        XCTAssertEqual(back.height, 100)
    }
}

final class HistoryTests: XCTestCase {
    func testUndoRedo() throws {
        let a = try XCTUnwrap(ImageBuffer(width: 2, height: 2).makeCGImage())
        let b = try XCTUnwrap(ImageBuffer(width: 2, height: 2, fill: .black).makeCGImage())
        let c = try XCTUnwrap(ImageBuffer(width: 2, height: 2, fill: RGBA(1, 2, 3)).makeCGImage())
        var h = EditHistory(limit: 10)
        h.reset(EditState(image: a, editedRects: []))
        XCTAssertFalse(h.canUndo)
        h.push(EditState(image: b, editedRects: [.zero]))
        XCTAssertTrue(h.canUndo)
        XCTAssertTrue(h.undo()?.image === a)
        XCTAssertTrue(h.canRedo)
        XCTAssertTrue(h.redo()?.image === b)
        h.undo()
        h.push(EditState(image: c, editedRects: []))
        XCTAssertFalse(h.canRedo)
        XCTAssertTrue(h.current?.image === c)
    }

    func testLimit() throws {
        let img = try XCTUnwrap(ImageBuffer(width: 1, height: 1).makeCGImage())
        var h = EditHistory(limit: 3)
        h.reset(EditState(image: img, editedRects: []))
        for _ in 0..<5 { h.push(EditState(image: img, editedRects: [])) }
        XCTAssertEqual(h.states.count, 3)
        XCTAssertEqual(h.index, 2)
    }
}
