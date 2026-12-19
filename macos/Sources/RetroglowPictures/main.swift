// Draws the window's contents into pictures, with no screen and no mouse:
//
//   swift run RetroglowPictures <out-dir>
//
// The engine behind each picture is a stand-in script that says what a real one would, so
// the controls are filled in the way they are in use.
import AppKit
import RetroglowKit
import RetroglowUI
import SwiftUI

@MainActor
func picture(of lines: [String], appearance: NSAppearance.Name, to file: URL) async throws {
    let script = FileManager.default.temporaryDirectory.appendingPathComponent("retroglow-pictures-engine-\(UUID().uuidString)")
    let said = lines.map { "echo '\($0)'" }.joined(separator: "\n")
    try "#!/bin/sh\n\(said)\nexec cat > /dev/null\n".write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    defer { try? FileManager.default.removeItem(at: script) }

    let model = WindowModel(engine: Engine(program: script), loginItem: NoLoginItem())
    model.start()
    // Until the stand-in has said its lines.
    for _ in 0..<200 where model.status == Status() {
        try await Task.sleep(for: .milliseconds(10))
    }

    let view = NSHostingView(rootView: ContentView(model: model))
    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: appearance)
    window.contentView = view
    window.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(200))

    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        throw CocoaError(.fileWriteUnknown)
    }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])?.write(to: file)
    model.stop()
    print("Wrote \(file.path)")
}

struct NoLoginItem: LoginItem {
    func set(_ enabled: Bool) -> String? { nil }
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: RetroglowPictures <out-dir>\n".utf8))
    exit(2)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let connected = "status connected=yes firmware=V1.00.07 mode=breathe step=2 dpi=400,800,1200,1600,2400,3200,5000"
let custom = ["settings custom=on color=00FFFF brightness=80 indicator=dpi helper=on", connected]
let absent = [
    "settings custom=off color=FF4200 brightness=100 indicator=dpi helper=off",
    "status connected=no problem=Retroglow's engine could not open the mouse. Unplug it and plug it in again.",
]

_ = NSApplication.shared
try await picture(of: custom, appearance: .aqua, to: folder.appendingPathComponent("macos-window-light.png"))
try await picture(of: custom, appearance: .darkAqua, to: folder.appendingPathComponent("macos-window-dark.png"))
try await picture(of: absent, appearance: .aqua, to: folder.appendingPathComponent("macos-window-no-mouse.png"))
