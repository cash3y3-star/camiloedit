import CoreGraphics
import Foundation

/// Medidas de la tinta de un texto, tomadas sobre un mapa de cobertura (0...1 por píxel).
/// Se miden igual en el original y en el texto recreado, así las comparaciones no tienen sesgo.
public struct InkMetrics: Equatable {
    /// Caja de la tinta con precisión de fracción de píxel (coordenadas del mapa).
    public var bounds: CGRect
    /// Suma de la cobertura (cantidad de tinta).
    public var mass: Double
    /// Grosor típico del trazo en píxeles (mediana por letra).
    public var strokeWidth: Double
    /// Grosor de cada letra o pieza separada, de izquierda a derecha.
    public var glyphStrokeWidths: [Double]
    /// Centro horizontal de cada letra o pieza separada.
    public var glyphCenters: [Double]
}

public enum GlyphMetrics {
    static let presence: Float = 0.08
    static let solid: Float = 0.35

    public static func measure(_ cov: [Float], width w: Int, height h: Int) -> InkMetrics? {
        guard w > 1, h > 1, cov.count == w * h else { return nil }
        var rowMax = [Float](repeating: 0, count: h)
        var colMax = [Float](repeating: 0, count: w)
        var mass = 0.0
        for y in 0..<h {
            for x in 0..<w {
                let c = cov[y * w + x]
                if c > rowMax[y] { rowMax[y] = c }
                if c > colMax[x] { colMax[x] = c }
                mass += Double(c)
            }
        }
        guard let top = rowMax.firstIndex(where: { $0 >= presence }),
              let bottom = rowMax.lastIndex(where: { $0 >= presence }),
              let left = colMax.firstIndex(where: { $0 >= presence }),
              let right = colMax.lastIndex(where: { $0 >= presence }) else { return nil }

        // Bordes con fracción de píxel: un píxel de borde con cobertura c aporta c de tinta.
        let t = CGFloat(top) + CGFloat(1 - min(1, rowMax[top]))
        let b = CGFloat(bottom) + CGFloat(min(1, rowMax[bottom]))
        let l = CGFloat(left) + CGFloat(1 - min(1, colMax[left]))
        let r = CGFloat(right) + CGFloat(min(1, colMax[right]))
        let bounds = CGRect(x: l, y: t, width: max(0, r - l), height: max(0, b - t))

        // Piezas conectadas (letras, o partes de letras como el punto de la i).
        var label = [Int32](repeating: -1, count: w * h)
        var widths: [(Double, Double)] = []   // (centro, grosor)
        var next: Int32 = 0
        for start in 0..<(w * h) where cov[start] >= solid && label[start] < 0 {
            var queue = [start]
            label[start] = next
            var head = 0
            var minX = w, minY = h, maxX = 0, maxY = 0
            var sumX = 0.0, sumC = 0.0
            while head < queue.count {
                let i = queue[head]; head += 1
                let x = i % w, y = i / w
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                sumX += Double(x) * Double(cov[i]); sumC += Double(cov[i])
                for dy in -1...1 {
                    let ny = y + dy
                    if ny < 0 || ny >= h { continue }
                    for dx in -1...1 {
                        let nx = x + dx
                        if nx < 0 || nx >= w { continue }
                        let j = ny * w + nx
                        if label[j] < 0 && cov[j] >= solid { label[j] = next; queue.append(j) }
                    }
                }
            }
            next += 1
            guard queue.count >= 4 else { continue }
            let box = (max(0, minX - 1), max(0, minY - 1), min(w - 1, maxX + 1), min(h - 1, maxY + 1))
            let sw = strokeWidth(cov, w, h, x0: box.0, y0: box.1, x1: box.2, y1: box.3)
            if sw > 0 { widths.append((sumX / max(sumC, 1e-6) + 0.5, sw)) }
        }
        widths.sort { $0.0 < $1.0 }
        let global = strokeWidth(cov, w, h, x0: 0, y0: 0, x1: w - 1, y1: h - 1)
        let perGlyph = widths.map { $0.1 }
        let typical = perGlyph.count >= 2 ? median(perGlyph) : global
        return InkMetrics(bounds: bounds, mass: mass, strokeWidth: typical,
                          glyphStrokeWidths: perGlyph, glyphCenters: widths.map { $0.0 })
    }

    /// Grosor medio del trazo = 2 × área / perímetro (el perímetro como variación total de la cobertura).
    static func strokeWidth(_ cov: [Float], _ w: Int, _ h: Int, x0: Int, y0: Int, x1: Int, y1: Int) -> Double {
        var area = 0.0, perimeter = 0.0
        for y in y0...y1 {
            for x in x0...x1 {
                let c = Double(cov[y * w + x])
                area += c
                let cx = x + 1 <= x1 ? Double(cov[y * w + x + 1]) : 0
                let cy = y + 1 <= y1 ? Double(cov[(y + 1) * w + x]) : 0
                let gx = cx - c, gy = cy - c
                perimeter += (gx * gx + gy * gy).squareRoot()
                if x == x0 { perimeter += c }   // borde izquierdo del recuadro
                if y == y0 { perimeter += c }   // borde superior
            }
        }
        return perimeter > 0 ? 2 * area / perimeter : 0
    }

    static func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

/// Escala de la captura (píxeles por punto de iOS), para elegir el tamaño óptico correcto de SF Pro.
public enum ScreenScale {
    static let logicalWidths: [CGFloat] = [320, 375, 390, 393, 402, 414, 428, 430, 440]

    public static func estimate(imageWidth: Int) -> CGFloat {
        let W = CGFloat(imageWidth)
        for s in [3, 2] as [CGFloat] where logicalWidths.contains(where: { abs($0 * s - W) <= 2 }) {
            return s
        }
        // Captura reducida (por ejemplo, enviada por WhatsApp): suponer un iPhone de 393 pt de ancho.
        return max(1, W / 393)
    }
}
