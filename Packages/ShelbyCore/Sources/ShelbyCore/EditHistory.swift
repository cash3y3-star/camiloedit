import CoreGraphics
import Foundation

public struct EditState {
    public let image: CGImage
    /// Zonas cambiadas desde la imagen original (se marcan al exportar).
    public let editedRects: [CGRect]

    public init(image: CGImage, editedRects: [CGRect]) {
        self.image = image
        self.editedRects = editedRects
    }
}

/// Historial para DESHACER y REHACER.
public struct EditHistory {
    public private(set) var states: [EditState] = []
    public private(set) var index: Int = -1
    public let limit: Int

    public init(limit: Int = 25) { self.limit = max(2, limit) }

    public var current: EditState? { states.indices.contains(index) ? states[index] : nil }
    public var canUndo: Bool { index > 0 }
    public var canRedo: Bool { index >= 0 && index < states.count - 1 }

    public mutating func reset(_ s: EditState) {
        states = [s]; index = 0
    }

    public mutating func push(_ s: EditState) {
        if index < states.count - 1 { states.removeSubrange((index + 1)...) }
        states.append(s)
        if states.count > limit { states.removeFirst(states.count - limit) }
        index = states.count - 1
    }

    @discardableResult
    public mutating func undo() -> EditState? {
        guard canUndo else { return nil }
        index -= 1
        return current
    }

    @discardableResult
    public mutating func redo() -> EditState? {
        guard canRedo else { return nil }
        index += 1
        return current
    }
}
