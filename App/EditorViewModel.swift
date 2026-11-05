import Photos
import ShelbyCore
import SwiftUI

struct AlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

@MainActor
final class EditorViewModel: ObservableObject {
    @Published private(set) var image: CGImage?
    @Published private(set) var preview: CGImage?
    @Published private(set) var detections: [DetectedText] = []
    @Published private(set) var selected: DetectedText?
    @Published private(set) var detectedStyle: FontStyle?
    @Published private(set) var busy: String?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var hasEdits = false
    @Published var alert: AlertItem?

    @Published var newText = "" { didSet { schedulePreview() } }
    @Published var style: FontStyle? { didSet { schedulePreview() } }
    @Published var autoFit = true { didSet { schedulePreview() } }
    @Published var lineMode = false {
        didSet { guard oldValue != lineMode else { return }; deselect(); Task { await runOCR() } }
    }

    private var history = EditHistory(limit: 20)
    private var analysis: TextAnalysis?
    private var previewTask: Task<Void, Never>?

    var colorSpace: CGColorSpace { image?.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)! }

    // MARK: - Importar

    func load(data: Data) {
        busy = "Abriendo imagen…"
        Task {
            do {
                let img = try await Task.detached(priority: .userInitiated) { try ImageLoader.load(data) }.value
                history.reset(EditState(image: img, editedRects: []))
                deselect()
                syncFromHistory()
                await runOCR()
            } catch {
                alert = AlertItem(title: "No se pudo abrir", message: error.localizedDescription)
            }
            busy = nil
        }
    }

    func runOCR() async {
        guard let img = image else { return }
        busy = "Detectando textos…"
        let words = !lineMode
        do {
            detections = try await Task.detached(priority: .userInitiated) {
                try TextRecognizer.recognize(img, splitWords: words)
            }.value
            if detections.isEmpty {
                alert = AlertItem(title: "Sin textos", message: "No se detectó texto en esta imagen.")
            }
        } catch {
            detections = []
            alert = AlertItem(title: "Error de reconocimiento", message: error.localizedDescription)
        }
        busy = nil
    }

    // MARK: - Selección

    func tap(at p: CGPoint) {
        if selected != nil { return }   // con un texto abierto, se usa Cancelar o Aplicar
        let tol: CGFloat = max(6, CGFloat(image?.width ?? 1000) * 0.006)
        let hits = detections.filter { $0.rect.insetBy(dx: -tol, dy: -tol).contains(p) }
        guard let hit = hits.min(by: { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }) else { return }
        select(hit)
    }

    func select(_ d: DetectedText) {
        guard let img = image else { return }
        selected = d
        busy = "Analizando estilo…"
        Task {
            let res = await Task.detached(priority: .userInitiated) { EditorEngine.analyze(image: img, target: d) }.value
            busy = nil
            guard selected?.id == d.id else { return }
            guard let res else {
                selected = nil
                alert = AlertItem(title: "No se pudo analizar",
                                  message: "No se distinguen las letras del fondo en esa zona.")
                return
            }
            analysis = res
            detectedStyle = res.style
            newText = d.text
            style = res.style
        }
    }

    func deselect() {
        previewTask?.cancel()
        selected = nil
        analysis = nil
        detectedStyle = nil
        preview = nil
        style = nil
    }

    func resetStyle() { style = detectedStyle }

    // MARK: - Vista previa en vivo

    private func schedulePreview() {
        previewTask?.cancel()
        guard let img = image, let d = selected, let a = analysis, let s = style, let orig = detectedStyle else {
            preview = nil; return
        }
        let req = EditRequest(target: d, newText: newText, style: s, originalStyle: orig, autoFit: autoFit)
        let neighbors = detections.filter { $0.id != d.id }.map(\.rect)
        previewTask = Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            if Task.isCancelled { return }
            let out = await Task.detached(priority: .userInitiated) {
                EditorEngine.apply(req, analysis: a.glyphs, to: img, neighbors: neighbors)?.image
            }.value
            if !Task.isCancelled { preview = out }
        }
    }

    // MARK: - Aplicar, deshacer, rehacer

    func applyEdit() {
        guard let img = image, let d = selected, let a = analysis, let s = style, let orig = detectedStyle else { return }
        let req = EditRequest(target: d, newText: newText, style: s, originalStyle: orig, autoFit: autoFit)
        let neighbors = detections.filter { $0.id != d.id }.map(\.rect)
        busy = "Aplicando…"
        Task {
            let res = await Task.detached(priority: .userInitiated) {
                EditorEngine.apply(req, analysis: a.glyphs, to: img, neighbors: neighbors)
            }.value
            if let res {
                let rects = (history.current?.editedRects ?? []) + [res.editedRect]
                history.push(EditState(image: res.image, editedRects: rects))
                deselect()
                syncFromHistory()
                await runOCR()
            } else {
                alert = AlertItem(title: "Error", message: "No se pudo aplicar el cambio.")
            }
            busy = nil
        }
    }

    func undo() {
        guard history.undo() != nil else { return }
        deselect(); syncFromHistory()
        Task { await runOCR() }
    }

    func redo() {
        guard history.redo() != nil else { return }
        deselect(); syncFromHistory()
        Task { await runOCR() }
    }

    private func syncFromHistory() {
        image = history.current?.image
        canUndo = history.canUndo
        canRedo = history.canRedo
        hasEdits = !(history.current?.editedRects.isEmpty ?? true)
    }

    // MARK: - Exportar

    func export(_ format: ExportFormat, markStyle: MarkStyle) {
        guard let state = history.current, !state.editedRects.isEmpty else { return }
        let found = detections
        let avoid = detections.map(\.rect)
        busy = "Exportando…"
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) { () throws -> (Data, Bool) in
                    let doc = Provenance.looksLikeDocument(found, imageWidth: CGFloat(state.image.width))
                    let stamped = Provenance.stamp(state.image, editedRects: state.editedRects, documentLike: doc,
                                                   style: markStyle, avoid: avoid)
                    return (try ImageExporter.encode(stamped, as: format), doc)
                }.value
                try await PhotoSaver.save(result.0)
                var msg = "Se guardó en \(format == .png ? "PNG" : "JPEG") con las mismas dimensiones (\(state.image.width)×\(state.image.height))."
                if result.1 {
                    msg += " Parece un comprobante, apuesta o saldo: lleva una etiqueta pequeña \"editado\" junto a cada cambio"
                    switch markStyle {
                    case .classicBanner: msg += " y la franja EDITADA abajo."
                    case .cornerSeal: msg += " y un sello discreto en la esquina más despejada."
                    case .thinStrip: msg += " y una franja fina abajo."
                    case .inlineTag: msg += "."
                    }
                }
                alert = AlertItem(title: "Guardada en Fotos", message: msg)
            } catch {
                alert = AlertItem(title: "No se pudo guardar", message: error.localizedDescription)
            }
            busy = nil
        }
    }
}

enum PhotoSaver {
    struct Denied: LocalizedError {
        var errorDescription: String? {
            "No hay permiso para guardar en Fotos. Actívalo en Ajustes > CamiloEdit > Fotos."
        }
    }

    static func save(_ data: Data) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw Denied() }
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCreationRequest.forAsset()
            req.addResource(with: .photo, data: data, options: nil)
        }
    }
}
