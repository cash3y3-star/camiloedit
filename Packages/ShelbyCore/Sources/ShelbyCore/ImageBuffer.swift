import CoreGraphics
import Foundation

/// Color de 8 bits por canal en el espacio de color de la imagen.
public struct RGBA: Equatable, Hashable, Codable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8
    public var a: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    /// Distancia euclidiana RGB (0...441).
    public func distance(to o: RGBA) -> Double {
        let dr = Double(r) - Double(o.r)
        let dg = Double(g) - Double(o.g)
        let db = Double(b) - Double(o.b)
        return (dr * dr + dg * dg + db * db).squareRoot()
    }

    public static let white = RGBA(255, 255, 255)
    public static let black = RGBA(0, 0, 0)
}

/// Rectángulo en píxeles enteros, origen arriba a la izquierda.
public struct PixelRect: Equatable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    /// Convierte un CGRect (origen arriba a la izquierda) y lo recorta a la imagen.
    public init(_ r: CGRect, clampedTo w: Int, _ h: Int) {
        guard !r.isNull, !r.isInfinite, r.minX.isFinite, r.minY.isFinite else {
            self.init(x: 0, y: 0, width: 0, height: 0); return
        }
        let x0 = max(0, Int(floor(r.minX)))
        let y0 = max(0, Int(floor(r.minY)))
        let x1 = min(w, Int(ceil(r.maxX)))
        let y1 = min(h, Int(ceil(r.maxY)))
        self.init(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }

    public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    public var isEmpty: Bool { width <= 0 || height <= 0 }

    @inline(__always)
    public func contains(_ px: Int, _ py: Int) -> Bool {
        px >= x && py >= y && px < x + width && py < y + height
    }
}

/// Imagen RGBA de 8 bits en memoria. La fila 0 es la de arriba.
/// Se conserva el espacio de color original (por ejemplo Display P3 de las capturas de iPhone)
/// para que los píxeles que no se editan salgan idénticos.
public struct ImageBuffer {
    public let width: Int
    public let height: Int
    public let colorSpace: CGColorSpace
    public var data: [UInt8]

    static let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

    public init(width: Int, height: Int,
                colorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!,
                fill: RGBA = .white) {
        self.width = width
        self.height = height
        self.colorSpace = colorSpace
        var d = [UInt8](repeating: 0, count: width * height * 4)
        var i = 0
        while i < d.count {
            d[i] = fill.r; d[i + 1] = fill.g; d[i + 2] = fill.b; d[i + 3] = fill.a
            i += 4
        }
        self.data = d
    }

    public init?(cgImage: CGImage) {
        let w = cgImage.width, h = cgImage.height
        guard w > 0, h > 0 else { return nil }
        var spaces: [CGColorSpace] = []
        if let cs = cgImage.colorSpace, cs.model == .rgb { spaces.append(cs) }
        spaces.append(CGColorSpace(name: CGColorSpace.sRGB)!)
        for cs in spaces {
            var d = [UInt8](repeating: 0, count: w * h * 4)
            let ok: Bool = d.withUnsafeMutableBytes { ptr in
                guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: cs, bitmapInfo: ImageBuffer.bitmapInfo) else { return false }
                ctx.interpolationQuality = .none
                ctx.setBlendMode(.copy)
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            if ok {
                self.width = w
                self.height = h
                self.colorSpace = cs
                self.data = d
                return
            }
        }
        return nil
    }

    public func makeCGImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: colorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: ImageBuffer.bitmapInfo),
                       provider: provider, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)
    }

    @inline(__always)
    public func index(_ x: Int, _ y: Int) -> Int { (y * width + x) * 4 }

    @inline(__always)
    public func pixel(_ x: Int, _ y: Int) -> RGBA {
        let i = index(x, y)
        return RGBA(data[i], data[i + 1], data[i + 2], data[i + 3])
    }

    @inline(__always)
    public mutating func setPixel(_ x: Int, _ y: Int, _ c: RGBA) {
        let i = index(x, y)
        data[i] = c.r; data[i + 1] = c.g; data[i + 2] = c.b; data[i + 3] = c.a
    }

    /// Dibuja con Core Graphics directamente sobre los píxeles.
    /// El contexto usa el sistema de Core Graphics (origen abajo a la izquierda).
    public mutating func draw(_ body: (CGContext) -> Void) {
        let w = width, h = height, cs = colorSpace
        data.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: cs, bitmapInfo: ImageBuffer.bitmapInfo) else { return }
            body(ctx)
        }
    }

    /// Rellena un rectángulo (coordenadas con origen arriba a la izquierda).
    public mutating func fill(_ rect: CGRect, color: RGBA, alpha: CGFloat = 1, cornerRadius: CGFloat = 0) {
        let h = CGFloat(height)
        let cs = colorSpace
        draw { ctx in
            let comps: [CGFloat] = [CGFloat(color.r) / 255, CGFloat(color.g) / 255, CGFloat(color.b) / 255, alpha]
            guard let c = CGColor(colorSpace: cs, components: comps) else { return }
            ctx.setFillColor(c)
            let r = CGRect(x: rect.minX, y: h - rect.maxY, width: rect.width, height: rect.height)
            if cornerRadius > 0 {
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
                ctx.fillPath()
            } else {
                ctx.fill(r)
            }
        }
    }
}
