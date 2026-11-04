import Foundation

/// Reconstruye el fondo debajo de las letras usando solo los píxeles vecinos.
///
/// 1. "Pelado de cebolla": rellena desde el borde hacia adentro con el promedio de los vecinos conocidos.
/// 2. Relajación armónica (ecuación de Laplace): suaviza el relleno para que continúe colores
///    planos y degradados sin manchas ni bordes. En fondos con textura se hacen pocas pasadas.
///
/// Solo se modifican los píxeles marcados en la máscara; el resto de la imagen queda intacto.
public enum Inpainter {
    public static func fill(_ buf: inout ImageBuffer, region: PixelRect, mask: [Bool], preserveTexture: Bool = false) {
        let w = region.width, h = region.height, n = w * h
        guard n > 0, mask.count == n else { return }
        var known = mask.map { !$0 }
        guard known.contains(true), mask.contains(true) else { return }

        var r = [Float](repeating: 0, count: n)
        var g = [Float](repeating: 0, count: n)
        var b = [Float](repeating: 0, count: n)
        for y in 0..<h {
            for x in 0..<w {
                let p = buf.pixel(region.x + x, region.y + y)
                let i = y * w + x
                r[i] = Float(p.r); g[i] = Float(p.g); b[i] = Float(p.b)
            }
        }

        // 1. Pelado de cebolla.
        var queued = [Bool](repeating: false, count: n)
        var frontier: [Int] = []
        for i in 0..<n where !known[i] && hasKnownNeighbor(i, known, w, h) {
            frontier.append(i); queued[i] = true
        }
        while !frontier.isEmpty {
            var values: [(Int, Float, Float, Float)] = []
            values.reserveCapacity(frontier.count)
            for i in frontier {
                let x = i % w, y = i / w
                var sr: Float = 0, sg: Float = 0, sb: Float = 0, sw: Float = 0
                for dy in -1...1 {
                    let ny = y + dy
                    if ny < 0 || ny >= h { continue }
                    for dx in -1...1 {
                        let nx = x + dx
                        if nx < 0 || nx >= w || (dx == 0 && dy == 0) { continue }
                        let j = ny * w + nx
                        guard known[j] else { continue }
                        let wt: Float = (dx == 0 || dy == 0) ? 1 : 0.7
                        sr += r[j] * wt; sg += g[j] * wt; sb += b[j] * wt; sw += wt
                    }
                }
                if sw > 0 { values.append((i, sr / sw, sg / sw, sb / sw)) }
            }
            for v in values { r[v.0] = v.1; g[v.0] = v.2; b[v.0] = v.3 }
            for i in frontier { known[i] = true }
            var next: [Int] = []
            for i in frontier {
                let x = i % w, y = i / w
                for dy in -1...1 {
                    let ny = y + dy
                    if ny < 0 || ny >= h { continue }
                    for dx in -1...1 {
                        let nx = x + dx
                        if nx < 0 || nx >= w { continue }
                        let j = ny * w + nx
                        if !known[j] && !queued[j] { queued[j] = true; next.append(j) }
                    }
                }
            }
            frontier = next
        }

        // 2. Relajación armónica (Gauss-Seidel) solo sobre los píxeles borrados.
        let masked = (0..<n).filter { mask[$0] }
        let iterations = preserveTexture ? 6 : 600
        for _ in 0..<iterations {
            var maxDelta: Float = 0
            for i in masked {
                let x = i % w, y = i / w
                var sr: Float = 0, sg: Float = 0, sb: Float = 0, c: Float = 0
                if x > 0 { sr += r[i - 1]; sg += g[i - 1]; sb += b[i - 1]; c += 1 }
                if x < w - 1 { sr += r[i + 1]; sg += g[i + 1]; sb += b[i + 1]; c += 1 }
                if y > 0 { sr += r[i - w]; sg += g[i - w]; sb += b[i - w]; c += 1 }
                if y < h - 1 { sr += r[i + w]; sg += g[i + w]; sb += b[i + w]; c += 1 }
                guard c > 0 else { continue }
                let nr = sr / c, ng = sg / c, nb = sb / c
                maxDelta = max(maxDelta, abs(nr - r[i]), abs(ng - g[i]), abs(nb - b[i]))
                r[i] = nr; g[i] = ng; b[i] = nb
            }
            if maxDelta < 0.02 { break }
        }

        // 3. Escribir de vuelta solo los píxeles borrados.
        for i in masked {
            let x = region.x + i % w, y = region.y + i / w
            let a = buf.pixel(x, y).a
            buf.setPixel(x, y, RGBA(clamp(r[i]), clamp(g[i]), clamp(b[i]), a == 0 ? 255 : a))
        }
    }

    private static func hasKnownNeighbor(_ i: Int, _ known: [Bool], _ w: Int, _ h: Int) -> Bool {
        let x = i % w, y = i / w
        for dy in -1...1 {
            let ny = y + dy
            if ny < 0 || ny >= h { continue }
            for dx in -1...1 {
                let nx = x + dx
                if nx < 0 || nx >= w || (dx == 0 && dy == 0) { continue }
                if known[ny * w + nx] { return true }
            }
        }
        return false
    }

    @inline(__always)
    private static func clamp(_ v: Float) -> UInt8 { UInt8(max(0, min(255, v.rounded()))) }
}
