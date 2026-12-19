import AppKit
import RetroglowKit
import SwiftUI

/// The system's color well, for any color. SwiftUI's `ColorPicker` is the same control, and
/// leaves the color panel where the system last had it: for a new app, the bottom-left
/// corner of the screen. This one opens it beside the window.
struct ColorWell: NSViewRepresentable {
    @Binding var color: RGB

    func makeCoordinator() -> Coordinator {
        Coordinator(color: $color)
    }

    func makeNSView(context: Context) -> NSColorWell {
        // Not `init(style:)`, which hands back a plain NSColorWell whatever it is called on.
        let well = BesideWindowColorWell(frame: .zero)
        well.colorWellStyle = .default
        well.supportsAlpha = false
        well.target = context.coordinator
        well.action = #selector(Coordinator.chosen(_:))
        well.setAccessibilityLabel("Any color")
        return well
    }

    func updateNSView(_ well: NSColorWell, context: Context) {
        context.coordinator.color = $color
        // Only a color from elsewhere: the well's own is finer than the mouse's 8 bits.
        if RGB(well.color) != color {
            well.color = NSColor(
                srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255, blue: CGFloat(color.blue) / 255, alpha: 1)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var color: Binding<RGB>

        init(color: Binding<RGB>) {
            self.color = color
        }

        @objc func chosen(_ well: NSColorWell) {
            guard let chosen = RGB(well.color) else { return }
            color.wrappedValue = chosen
        }
    }
}

private final class BesideWindowColorWell: NSColorWell {
    override func activate(_ exclusive: Bool) {
        let panel = NSColorPanel.shared
        // Left alone while it is up, where it may have been dragged to.
        if !panel.isVisible, let window, let screen = window.screen ?? NSScreen.main {
            panel.setFrameOrigin(Beside.origin(for: panel.frame.size, beside: window.frame, on: screen.visibleFrame))
        }
        super.activate(exclusive)
    }
}

extension RGB {
    /// The nearest color the mouse can show.
    fileprivate init?(_ color: NSColor) {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        let channel = { (value: CGFloat) in UInt8((min(max(value, 0), 1) * 255).rounded()) }
        self.init(red: channel(srgb.redComponent), green: channel(srgb.greenComponent), blue: channel(srgb.blueComponent))
    }
}
