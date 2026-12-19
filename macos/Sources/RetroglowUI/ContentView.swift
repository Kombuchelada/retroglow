import AppKit
import RetroglowKit
import SwiftUI

/// The window's contents: the controls, and nothing of what they do.
///
/// Nothing here is told apart by color alone: what is chosen is a filled radio button, the
/// colors carry their names, and the first line has a filled or a hollow dot.
public struct ContentView: View {
    @Bindable var model: WindowModel

    public init(model: WindowModel) {
        self.model = model
    }

    public var body: some View {
        Form {
            Section {
                StatusRow(model: model)
                if let problem = model.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("problem")
                }
            }
            Section {
                LightingGrid(model: model)
                Group {
                    ColorRow(color: $model.color)
                    LabeledContent("Brightness") {
                        Slider(value: brightness, in: 5...100)
                            .accessibilityLabel("Brightness")
                        Text("\(model.brightness)%")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                    Picker("DPI light", selection: $model.indicator) {
                        ForEach(Indicator.allCases) { Text($0.name).tag($0) }
                    }
                    .help("The four-segment light on the underside of the mouse")
                    Toggle("Keep this color after replugging or restarting", isOn: $model.helper)
                        .help(
                            "Starts a small Retroglow helper when you log in, which paints the color again whenever the mouse is "
                                + "plugged in and keeps the DPI light in step. Without it the color lasts until the mouse loses power.")
                }
                .disabled(!model.settings.custom || model.failure != nil)
            } header: {
                Text("Lighting")
            } footer: {
                Footnote("The mouse keeps its own lighting modes. A custom color is painted on by Retroglow.")
            }
            Section {
                Group {
                    LabeledContent("Step in use") {
                        HStack(spacing: 10) {
                            ForEach(1...7, id: \.self) { step in
                                RadioButton(
                                    title: model.dpiKnown ? String(model.status.dpi[step - 1]) : "–",
                                    isOn: model.dpiKnown && model.step == step, help: "Use step \(step) of 7"
                                ) { model.step = step }
                            }
                        }
                    }
                    LabeledContent(model.dpiKnown ? "DPI of step \(model.step)" : "DPI of the step") {
                        TextField("DPI", value: $model.stepValue, format: .number.grouping(.never))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 72)
                        Stepper("DPI", value: $model.stepValue, in: WindowModel.dpiRange, step: 100)
                            .labelsHidden()
                    }
                    .help("How far the pointer moves on the step in use. Saved in the mouse.")
                }
                .disabled(!model.dpiKnown)
            } header: {
                Text("DPI")
            } footer: {
                Footnote("The DPI button on the mouse steps through these. They are saved in the mouse.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize()
    }

    private var brightness: Binding<Double> {
        Binding {
            Double(model.brightness)
        } set: {
            model.brightness = Int($0.rounded())
        }
    }
}

private struct Footnote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The first line: a dot beside the words, filled when a mouse is connected and hollow when
/// not, and the mouse's firmware.
private struct StatusRow: View {
    let model: WindowModel

    var body: some View {
        HStack {
            Label {
                Text(model.status.connected ? "Mouse connected" : "No mouse connected")
                    .font(.headline)
            } icon: {
                Image(systemName: model.status.connected ? "circle.fill" : "circle")
                    .imageScale(.small)
            }
            .accessibilityIdentifier("connection")
            Spacer()
            if let firmware = model.status.firmware {
                Text("Firmware \(firmware)")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The mouse's own lighting modes and the custom color, as radio buttons three to a row.
private struct LightingGrid: View {
    let model: WindowModel

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
            ForEach(0..<2, id: \.self) { row in
                GridRow {
                    ForEach(Lighting.all[(row * 3)..<(row * 3 + 3)]) { lighting in
                        RadioButton(title: lighting.name, isOn: model.lighting == lighting, help: lighting.hint) {
                            model.choose(lighting)
                        }
                        // The mouse keeps its own modes, so there has to be one to tell.
                        .disabled(model.failure != nil || (lighting != .custom && !model.status.connected))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

/// The color by name, and the system's color well for any other.
private struct ColorRow: View {
    @Binding var color: RGB

    var body: some View {
        LabeledContent("Color") {
            Picker("Color", selection: $color) {
                ForEach(NamedColor.all) { named in
                    Text(named.name).tag(named.color)
                }
                if NamedColor.name(of: color) == nil {
                    Text("Other (#\(color.hex))").tag(color)
                }
            }
            .labelsHidden()
            .fixedSize()
            ColorPicker("Any color", selection: swatch, supportsOpacity: false)
                .labelsHidden()
                .help("Any color")
        }
    }

    private var swatch: Binding<Color> {
        Binding {
            Color(.sRGB, red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255)
        } set: { chosen in
            guard let srgb = NSColor(chosen).usingColorSpace(.sRGB) else { return }
            let channel = { (value: CGFloat) in UInt8((value * 255).rounded().clamped(to: 0...255)) }
            color = RGB(red: channel(srgb.redComponent), green: channel(srgb.greenComponent), blue: channel(srgb.blueComponent))
        }
    }
}

extension Comparable {
    fileprivate func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
