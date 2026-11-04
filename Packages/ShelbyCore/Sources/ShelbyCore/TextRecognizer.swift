import CoreGraphics
import Foundation
import Vision

public struct DetectedText: Identifiable, Equatable {
    public let id: UUID
    public var text: String
    /// Caja en píxeles de la imagen, origen arriba a la izquierda.
    public var rect: CGRect
    public var confidence: Float
    /// Índice de la línea de Vision a la que pertenece.
    public var lineIndex: Int

    public init(id: UUID = UUID(), text: String, rect: CGRect, confidence: Float, lineIndex: Int) {
        self.id = id; self.text = text; self.rect = rect
        self.confidence = confidence; self.lineIndex = lineIndex
    }
}

/// Reconocimiento de texto local con Apple Vision (VNRecognizeTextRequest). No usa internet.
public enum TextRecognizer {
    public static func recognize(_ image: CGImage, splitWords: Bool = true,
                                 languages: [String] = ["es-ES", "en-US"]) throws -> [DetectedText] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false   // no "corregir" números ni montos
        request.minimumTextHeight = 0.004        // capturas altas con letra pequeña
        if let supported = try? request.supportedRecognitionLanguages() {
            let langs = languages.filter { supported.contains($0) }
            if !langs.isEmpty { request.recognitionLanguages = langs }
        }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        let W = CGFloat(image.width), H = CGFloat(image.height)
        var out: [DetectedText] = []
        for (lineIndex, obs) in (request.results ?? []).enumerated() {
            guard let cand = obs.topCandidates(1).first else { continue }
            let s = cand.string
            let lineRect = toPixels(obs.boundingBox, W, H)
            let tokens = tokenRanges(s)
            if !splitWords || tokens.count <= 1 {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { continue }
                out.append(DetectedText(text: t, rect: lineRect, confidence: cand.confidence, lineIndex: lineIndex))
                continue
            }
            for range in tokens {
                guard let box = try? cand.boundingBox(for: range) else { continue }
                let rect = toPixels(box.boundingBox, W, H).intersection(lineRect.insetBy(dx: -2, dy: -2))
                guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { continue }
                out.append(DetectedText(text: String(s[range]), rect: rect,
                                        confidence: cand.confidence, lineIndex: lineIndex))
            }
        }
        return out
    }

    static func toPixels(_ bb: CGRect, _ W: CGFloat, _ H: CGFloat) -> CGRect {
        CGRect(x: bb.minX * W, y: (1 - bb.maxY) * H, width: bb.width * W, height: bb.height * H)
    }

    /// Separa por espacios conservando signos pegados ("$50.000", "1.234,56").
    static func tokenRanges(_ s: String) -> [Range<String.Index>] {
        var res: [Range<String.Index>] = []
        var start: String.Index? = nil
        var i = s.startIndex
        while i < s.endIndex {
            if s[i].isWhitespace {
                if let st = start { res.append(st..<i); start = nil }
            } else if start == nil {
                start = i
            }
            i = s.index(after: i)
        }
        if let st = start { res.append(st..<s.endIndex) }
        return res
    }
}
