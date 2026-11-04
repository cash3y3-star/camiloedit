import ShelbyCore
import SwiftUI
import UIKit

/// Panel inferior: texto nuevo y ajustes de estilo (tamaño, grosor, familia, color, espaciado…).
struct EditPanel: View {
    @ObservedObject var vm: EditorViewModel
    @FocusState private var focused: Bool

    private var detected: FontStyle { vm.detectedStyle ?? FontStyle() }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Original:").foregroundStyle(.secondary)
                Text(vm.selected?.text ?? "").fontWeight(.semibold).lineLimit(1)
                Spacer()
            }
            .font(.footnote)

            TextField("Nuevo texto (vacío = borrar)", text: $vm.newText)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($focused)
                .submitLabel(.done)

            Text("Detectado: \(detected.family.label) · \(detected.weight.label) · \(Int(detected.size.rounded())) px")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            ScrollView {
                VStack(spacing: 12) {
                    sliderRow("Tamaño", value: binding(\.size, detected.size),
                              range: max(4, detected.size * 0.4)...max(8, detected.size * 2.5),
                              text: "\(Int(vm.style?.size.rounded() ?? 0)) px")

                    HStack {
                        Text("Grosor").frame(width: 82, alignment: .leading)
                        Picker("Grosor", selection: binding(\.weight, detected.weight)) {
                            ForEach(availableWeights, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.menu)
                        Spacer()
                    }

                    HStack {
                        Text("Fuente").frame(width: 82, alignment: .leading)
                        Picker("Fuente", selection: familyBinding) {
                            ForEach(FontFamily.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.menu)
                        Spacer()
                    }

                    sliderRow("Espaciado", value: binding(\.tracking, detected.tracking),
                              range: (-0.15 * detected.size)...(0.4 * detected.size),
                              text: String(format: "%.1f px", Double(vm.style?.tracking ?? 0)))

                    HStack {
                        Text("Color").frame(width: 82, alignment: .leading)
                        ColorPicker("", selection: colorBinding, supportsOpacity: false).labelsHidden()
                        Spacer()
                    }

                    sliderRow("Opacidad", value: binding(\.opacity, 1), range: 0.1...1,
                              text: "\(Int(((vm.style?.opacity ?? 1) * 100).rounded())) %")

                    Picker("Alineación", selection: binding(\.alignment, detected.alignment)) {
                        ForEach(TextAlign.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Toggle("Ajustar al espacio original", isOn: $vm.autoFit)
                }
                .font(.subheadline)
                .padding(.vertical, 4)
            }
            .frame(maxHeight: focused ? 0 : 230)

            HStack(spacing: 10) {
                Button("Restablecer") { vm.resetStyle() }
                    .buttonStyle(.bordered)
                Button("Cancelar", role: .cancel) { focused = false; vm.deselect() }
                    .buttonStyle(.bordered)
                Spacer()
                Button {
                    focused = false
                    vm.applyEdit()
                } label: {
                    Text("Aplicar").fontWeight(.bold).padding(.horizontal, 10)
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.busy != nil)
            }
        }
        .padding(14)
        .background(Color(red: 0.11, green: 0.11, blue: 0.13))
    }

    private var availableWeights: [FontWeight] {
        (vm.style?.family ?? .system).weights
    }

    private var familyBinding: Binding<FontFamily> {
        Binding(get: { vm.style?.family ?? detected.family },
                set: { fam in
                    guard var s = vm.style else { return }
                    s.family = fam
                    s.weight = fam.nearestWeight(s.weight)
                    vm.style = s
                })
    }

    private func binding<T>(_ kp: WritableKeyPath<FontStyle, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { vm.style?[keyPath: kp] ?? fallback },
                set: { v in
                    guard var s = vm.style else { return }
                    s[keyPath: kp] = v
                    vm.style = s
                })
    }

    /// El color se guarda en el espacio de color de la imagen (normalmente Display P3).
    private var colorBinding: Binding<Color> {
        Binding(get: {
            let c = vm.style?.color ?? .black
            let comps: [CGFloat] = [CGFloat(c.r) / 255, CGFloat(c.g) / 255, CGFloat(c.b) / 255, 1]
            if let cg = CGColor(colorSpace: vm.colorSpace, components: comps) { return Color(cgColor: cg) }
            return .black
        }, set: { color in
            guard var s = vm.style,
                  let cg = UIColor(color).cgColor.converted(to: vm.colorSpace, intent: .defaultIntent, options: nil),
                  let comps = cg.components, comps.count >= 3 else { return }
            func b(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
            s.color = RGBA(b(comps[0]), b(comps[1]), b(comps[2]))
            vm.style = s
        })
    }

    private func sliderRow(_ title: String, value: Binding<CGFloat>, range: ClosedRange<CGFloat>, text: String) -> some View {
        HStack {
            Text(title).frame(width: 82, alignment: .leading)
            Slider(value: value, in: range)
            Text(text).font(.caption.monospacedDigit()).frame(width: 64, alignment: .trailing)
        }
    }
}
