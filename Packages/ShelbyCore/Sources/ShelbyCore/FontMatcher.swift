import CoreGraphics
import Foundation

/// Busca la familia, el grosor, el tamaño y el espaciado que mejor reproducen las letras originales.
///
/// Para cada candidata: calcula el tamaño para igualar la altura de la tinta, el espaciado para igualar
/// el ancho, la dibuja encima del original y mide cuánto difieren las formas (IoU suave).
/// Así un texto fino nunca se reemplaza por uno grueso: el grosor sale de comparar trazos reales.
public enum FontMatcher {
    public struct Candidate {
        public let style: FontStyle
        public let score: Double
    }

    public static func rank(text: String, analysis: GlyphAnalysis, base: FontStyle,
                            families: [FontFamily] = FontFamily.allCases) -> [Candidate] {
        let ink = analysis.inkBounds
        let sample = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ink.height >= 2, !sample.isEmpty else { return [] }
        let count = sample.count
        let region = analysis.region
        var out: [Candidate] = []

        for fam in families {
            for wt in fam.weights {
                var s = base
                s.family = fam
                s.weight = wt
                s.size = 100
                s.tracking = 0
                let b100 = TextRenderer.inkBounds(sample, style: s)
                guard b100.height > 0.5 else { continue }
                s.size = 100 * ink.height / b100.height
                var b = TextRenderer.inkBounds(sample, style: s)
                if count > 1 {
                    let t = (ink.width - b.width) / CGFloat(count - 1)
                    s.tracking = max(-0.2 * s.size, min(0.3 * s.size, t))
                    b = TextRenderer.inkBounds(sample, style: s)
                }
                let origin = CGPoint(x: ink.minX - b.minX - CGFloat(region.x),
                                     y: ink.maxY + b.minY - CGFloat(region.y))
                let cov = TextRenderer.coverage(sample, style: s, width: region.width,
                                                height: region.height, origin: origin)
                guard cov.count == analysis.coverage.count else { continue }
                var diff = 0.0, union = 0.0
                for i in 0..<cov.count {
                    let a = Double(cov[i]), o = Double(analysis.coverage[i])
                    diff += abs(a - o)
                    union += max(a, o)
                }
                out.append(Candidate(style: s, score: diff / max(union, 1) + fam.prior))
            }
        }
        return out.sorted { $0.score < $1.score }
    }

    public static func match(text: String, analysis: GlyphAnalysis, base: FontStyle,
                             families: [FontFamily] = FontFamily.allCases) -> FontStyle {
        rank(text: text, analysis: analysis, base: base, families: families).first?.style ?? base
    }
}
