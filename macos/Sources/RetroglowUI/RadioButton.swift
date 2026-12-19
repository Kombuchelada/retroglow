import AppKit
import SwiftUI

/// One of AppKit's own radio buttons. SwiftUI's radio-group picker can't turn single choices
/// off or lay them out in a grid, and what is chosen has to be a filled circle here: nothing
/// in this window is told apart by color alone.
struct RadioButton: NSViewRepresentable {
    let title: String
    let isOn: Bool
    var help: String = ""
    let choose: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(choose: choose)
    }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(radioButtonWithTitle: title, target: context.coordinator, action: #selector(Coordinator.clicked))
        button.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.choose = choose
        button.title = title
        button.state = isOn ? .on : .off
        button.isEnabled = context.environment.isEnabled
        button.toolTip = help.isEmpty ? nil : help
    }

    @MainActor
    final class Coordinator: NSObject {
        var choose: () -> Void

        init(choose: @escaping () -> Void) {
            self.choose = choose
        }

        @objc func clicked(_ sender: NSButton) {
            choose()
        }
    }
}
