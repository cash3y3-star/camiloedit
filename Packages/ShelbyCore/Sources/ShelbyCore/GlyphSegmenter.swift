import CoreGraphics
import Foundation

/// Resultado de separar las letras del fondo dentro de la caja de un texto.
public struct GlyphAnalysis {
    /// Zona analizada (incluye un margen alrededor del texto).
    public let region: PixelRect
    /// Píxeles a borrar (letras + borde suavizado), tamaño region.width × region.height.
    public let removalMask: [Bool]
    /// Cobertura de tinta estimada 0...1 por píxel de la zona (para comparar fuentes).
    public let coverage: [Float]
    /// Caja de la tinta del texto en coordenadas de imagen (origen arriba a la izquierda).
    public let inkBounds: CGRect
    public let textColor: RGBA
    public let backgroundColor: RGBA
    /// true si el fondo alrededor es de un solo color o degradado suave.
    public let backgroundIsFlat: Bool

    public var maskedPixelCount: Int { removalMask.reduce(0) { $0 + ($1 ? 1 : 0) } }
}

public enum GlyphSegmenter {
    public static func analyze(_ buf: ImageBuffer, textRect: CGRect) -> GlyphAnalysis? {
        guard !textRect.isNull, textRect.width >= 1, textRect.height >= 1 else { return nil }
        let th = max(2, textRect.height)
        let pad = max(3, (th * 0.35).rounded())
        let region = PixelRect(textRect.insetBy(dx: -pad, dy: -pad), clampedTo: buf.width, buf.height)
        guard region.width > 2, region.height > 2 else { return nil }
        let sp = max(1, (th * 0.18).rounded())
        let search = PixelRect(textRect.insetBy(dx: -sp, dy: -sp), clampedTo: buf.width, buf.height)
        let core = PixelRect(textRect, clampedTo: buf.width, buf.height)

        let w = region.width, rh = region.height, n = w * rh
        var px = [RGBA]()
        px.reserveCapacity(n)
        for y in 0..<rh { for x in 0..<w { px.append(buf.pixel(region.x + x, region.y + y)) } }

        func inSearch(_ i: Int) -> Bool {
            search.contains(region.x + i % w, region.y + i / w)
        }

        // 1. Color de fondo: mediana del anillo que rodea al texto.
        var ring: [RGBA] = []
        for i in 0..<n where !inSearch(i) { ring.append(px[i]) }
        let bg: RGBA
        if ring.count >= 12 {
            bg = medianColor(ring)
        } else {
            bg = modeColor(px)
            ring = px.filter { $0.distance(to: bg) < 24 }
            if ring.isEmpty { ring = [bg] }
        }
        let ringDist = ring.map { $0.distance(to: bg) }
        let meanRing = ringDist.reduce(0, +) / Double(ringDist.count)
        let noise = percentile(ringDist, 0.9)

        // 2. Distancia de cada píxel al fondo y umbral automático (Otsu).
        var dist = [Double](repeating: 0, count: n)
        var hist = [Int](repeating: 0, count: 256)
        for i in 0..<n {
            let d = px[i].distance(to: bg)
            dist[i] = d
            if inSearch(i) { hist[min(255, Int(d))] += 1 }
        }
        let tHigh = max(Double(otsu(hist)), 18, noise * 1.5 + 6)
        let tLow = min(tHigh * 0.8, max(tHigh * 0.35, noise + 4, 8))

        // 3. Núcleo de las letras: píxeles fuertes conectados a la caja detectada.
        var isCore = [Bool](repeating: false, count: n)
        for i in 0..<n where dist[i] > tHigh && inSearch(i) { isCore[i] = true }
        var keep = [Bool](repeating: false, count: n)
        var queue: [Int] = []
        for i in 0..<n where isCore[i] && core.contains(region.x + i % w, region.y + i / w) {
            keep[i] = true; queue.append(i)
        }
        guard !queue.isEmpty else { return nil }
        flood(&keep, queue: queue, w: w, h: rh) { isCore[$0] }

        // 4. Máscara para borrar: crecer hacia el borde suavizado y dilatar.
        var grown = keep
        flood(&grown, queue: (0..<n).filter { keep[$0] }, w: w, h: rh) { dist[$0] > tLow && inSearch($0) }
        var mask = grown
        let r = max(1, Int((th * 0.05).rounded()))
        for _ in 0..<r { mask = dilate(mask, w: w, h: rh) }

        // 5. Color del texto: mediana de los píxeles más intensos del núcleo.
        var strong: [(Double, RGBA)] = []
        var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
        for i in 0..<n where keep[i] {
            strong.append((dist[i], px[i]))
            let x = i % w, y = i / w
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        }
        strong.sort { $0.0 < $1.0 }
        let top = Array(strong[(strong.count * 7 / 10)...]).map { $0.1 }
        let textColor = medianColor(top.isEmpty ? strong.map { $0.1 } : top)

        let td = max(1, textColor.distance(to: bg))
        var cov = [Float](repeating: 0, count: n)
        for i in 0..<n where grown[i] { cov[i] = Float(min(1, dist[i] / td)) }

        let ink = CGRect(x: region.x + minX, y: region.y + minY,
                         width: maxX - minX + 1, height: maxY - minY + 1)
        return GlyphAnalysis(region: region, removalMask: mask, coverage: cov, inkBounds: ink,
                             textColor: textColor, backgroundColor: bg,
                             backgroundIsFlat: meanRing < 6)
    }

    // MARK: - Utilidades

    static func flood(_ marked: inout [Bool], queue start: [Int], w: Int, h: Int, accept: (Int) -> Bool) {
        var queue = start
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            let x = i % w, y = i / w
            for dy in -1...1 {
                let ny = y + dy
                if ny < 0 || ny >= h { continue }
                for dx in -1...1 {
                    let nx = x + dx
                    if nx < 0 || nx >= w || (dx == 0 && dy == 0) { continue }
                    let j = ny * w + nx
                    if !marked[j] && accept(j) { marked[j] = true; queue.append(j) }
                }
            }
        }
    }

    static func dilate(_ m: [Bool], w: Int, h: Int) -> [Bool] {
        var out = m
        for y in 0..<h {
            for x in 0..<w where m[y * w + x] {
                for dy in -1...1 {
                    let ny = y + dy
                    if ny < 0 || ny >= h { continue }
                    for dx in -1...1 {
                        let nx = x + dx
                        if nx >= 0 && nx < w { out[ny * w + nx] = true }
                    }
                }
            }
        }
        return out
    }

    static func otsu(_ hist: [Int]) -> Int {
        let total = hist.reduce(0, +)
        guard total > 0 else { return 0 }
        var sum = 0.0
        for i in 0..<hist.count { sum += Double(i * hist[i]) }
        var sumB = 0.0, wB = 0.0, best = 0.0, t = 0
        for i in 0..<hist.count {
            wB += Double(hist[i])
            if wB == 0 { continue }
            let wF = Double(total) - wB
            if wF == 0 { break }
            sumB += Double(i * hist[i])
            let mB = sumB / wB, mF = (sum - sumB) / wF
            let between = wB * wF * (mB - mF) * (mB - mF)
            if between > best { best = between; t = i }
        }
        return t
    }

    static func percentile(_ v: [Double], _ p: Double) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s[min(s.count - 1, Int(Double(s.count - 1) * p))]
    }

    static func medianColor(_ c: [RGBA]) -> RGBA {
        guard !c.isEmpty else { return .white }
        func med(_ k: KeyPath<RGBA, UInt8>) -> UInt8 {
            let s = c.map { $0[keyPath: k] }.sorted()
            return s[s.count / 2]
        }
        return RGBA(med(\.r), med(\.g), med(\.b), 255)
    }

    static func modeColor(_ c: [RGBA]) -> RGBA {
        var counts: [Int: (Int, RGBA)] = [:]
        for p in c {
            let key = Int(p.r >> 3) << 10 | Int(p.g >> 3) << 5 | Int(p.b >> 3)
            let e = counts[key]
            counts[key] = ((e?.0 ?? 0) + 1, e?.1 ?? p)
        }
        return counts.values.max(by: { $0.0 < $1.0 })?.1 ?? .white
    }
}
