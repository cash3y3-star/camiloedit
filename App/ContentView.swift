import PhotosUI
import ShelbyCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var vm = EditorViewModel()
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photoItem: PhotosPickerItem?
    @AppStorage("markStyle2") private var markStyle: MarkStyle = .classicBanner

    private let background = Color(red: 0.06, green: 0.06, blue: 0.08)

    var body: some View {
        ZStack {
            background.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                ZStack {
                    if let img = vm.preview ?? vm.image {
                        ZoomableCanvas(image: img, boxes: vm.detections, selectedID: vm.selected?.id) { p in
                            vm.tap(at: p)
                        }
                    } else {
                        emptyState
                    }
                    if let busy = vm.busy {
                        HStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text(busy).font(.footnote.weight(.medium))
                        }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 12)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

                if vm.selected != nil, vm.style != nil {
                    EditPanel(vm: vm)
                        .transition(.move(edge: .bottom))
                } else if vm.image != nil {
                    hint
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: vm.selected?.id)
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images,
                      preferredItemEncoding: .current)
        .onChange(of: photoItem) { item in
            guard let item else { return }
            Task {
                do {
                    if let data = try await item.loadTransferable(type: Data.self) {
                        vm.load(data: data)
                    }
                } catch {
                    vm.alert = AlertItem(title: "No se pudo abrir", message: error.localizedDescription)
                }
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    vm.load(data: try Data(contentsOf: url))
                } catch {
                    vm.alert = AlertItem(title: "No se pudo abrir", message: error.localizedDescription)
                }
            case .failure(let error):
                vm.alert = AlertItem(title: "No se pudo abrir", message: error.localizedDescription)
            }
        }
        .alert(item: $vm.alert) { a in
            Alert(title: Text(a.title), message: Text(a.message), dismissButton: .default(Text("OK")))
        }
    }

    private var importMenu: some View {
        Menu {
            Button { showPhotos = true } label: { Label("Desde Fotos", systemImage: "photo.on.rectangle") }
            Button { showFiles = true } label: { Label("Desde Archivos", systemImage: "folder") }
        } label: {
            Label("IMPORTAR IMAGEN", systemImage: "square.and.arrow.down")
                .font(.subheadline.weight(.semibold))
        }
    }

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 18) {
                importMenu
                Spacer()
                Button(action: vm.undo) { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!vm.canUndo || vm.busy != nil)
                    .accessibilityLabel("DESHACER")
                Button(action: vm.redo) { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!vm.canRedo || vm.busy != nil)
                    .accessibilityLabel("REHACER")
                Menu {
                    Section("Guardar en Fotos") {
                        Button("PNG (sin pérdida)") { vm.export(.png, markStyle: markStyle) }
                        Button("JPEG (calidad alta)") { vm.export(.jpeg(quality: 0.95), markStyle: markStyle) }
                    }
                    Section("Marca en comprobantes, apuestas y saldos") {
                        Picker("Estilo de marca", selection: $markStyle) {
                            ForEach(MarkStyle.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                    }
                } label: {
                    Text("EXPORTAR").font(.subheadline.weight(.bold))
                }
                .disabled(!vm.hasEdits || vm.busy != nil)
            }
            .font(.title3)
            if vm.image != nil {
                Picker("Detección", selection: $vm.lineMode) {
                    Text("Palabras").tag(false)
                    Text("Líneas").tag(true)
                }
                .pickerStyle(.segmented)
                .disabled(vm.selected != nil || vm.busy != nil)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.35))
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Text("CamiloEdit")
                .font(.system(size: 26, weight: .heavy))
                .tracking(2)
            Text("Importa una captura, toca un texto detectado y cámbialo conservando su estilo.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button { showPhotos = true } label: {
                Label("IMPORTAR IMAGEN", systemImage: "photo.on.rectangle")
                    .font(.headline)
                    .padding(.horizontal, 22).padding(.vertical, 14)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.white)
            }
            Button("Desde Archivos") { showFiles = true }
                .font(.subheadline)
        }
    }

    private var hint: some View {
        Text(vm.detections.isEmpty ? "Sin textos detectados" :
                "Toca un recuadro para editarlo · Pellizca o toca dos veces para hacer zoom")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color.black.opacity(0.35))
    }
}
