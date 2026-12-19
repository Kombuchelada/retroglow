import Foundation
import RetroglowKit
import Testing

/// The example called `name` in `docs/engine-lines.txt`, which the engine's own tests hold
/// to mean the same things.
private func example(_ name: String, file: String = #filePath) throws -> String {
    // macos/Tests/RetroglowKitTests/<this file>: the repository is four folders up.
    let root = URL(fileURLWithPath: file).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let examples = try String(contentsOf: root.appendingPathComponent("docs/engine-lines.txt"), encoding: .utf8)
    let prefix = name + ": "
    let line = examples.split(separator: "\n").first { $0.hasPrefix(prefix) }
    return String(try #require(line, "docs/engine-lines.txt has no example called \(name)").dropFirst(prefix.count))
}

private var custom: Settings {
    var settings = Settings()
    settings.custom = true
    settings.color = RGB(red: 0x00, green: 0xFF, blue: 0x80)
    settings.brightness = 35
    settings.indicator = .lit
    settings.helper = true
    return settings
}

@Test func theEngineSettingsAreRead() throws {
    #expect(Lines.read(try example("settings-default")) == .settings(Settings()))
    #expect(Lines.read(try example("settings-custom")) == .settings(custom))
}

@Test func whatTheEngineKnowsOfTheMouseIsRead() throws {
    var connected = Status()
    connected.connected = true
    connected.firmware = "V1.00.07"
    connected.mode = .breathe
    connected.step = 2
    connected.dpi = [400, 800, 1200, 1600, 2400, 3200, 5000]
    #expect(Lines.read(try example("status-connected")) == .status(connected))

    #expect(Lines.read(try example("status-absent")) == .status(Status()))

    var noPermission = Status()
    noPermission.problem = "No permission to open /dev/hidraw2. Replug the mouse."
    #expect(Lines.read(try example("status-no-permission")) == .status(noPermission))

    var refused = Status()
    refused.connected = true
    refused.firmware = "V1.00.07"
    refused.mode = .static
    refused.problem = "The mouse refused command 52 40."
    #expect(Lines.read(try example("status-refused")) == .status(refused))
}

@Test func aProblemKeepsItsSpacesAndEqualsSigns() {
    var expected = Status()
    expected.problem = "Set a=b, then  retry"
    #expect(Lines.read("status connected=no problem=Set a=b, then  retry") == .status(expected))
}

@Test func theEngineAskingToCloseIsRead() throws {
    #expect(Lines.read(try example("close")) == .close)
}

@Test func aLineFromANewerEngineIsPassedOver() {
    #expect(Lines.read("battery level=80") == nil)
    #expect(Lines.read("") == nil)
}

@Test func whatTheWindowSaysIsWhatTheEngineReads() throws {
    #expect(Lines.apply(custom) == (try example("apply")))
    var off = Settings()
    off.indicator = .off
    #expect(Lines.apply(off) == (try example("apply-off")))
    #expect(Lines.mode(.cycle) == (try example("mode-cycle")))
    #expect(Lines.mode(.breathe) == (try example("mode-breathe")))
    #expect(Lines.mode(.interactive) == (try example("mode-interactive")))
    #expect(Lines.mode(.static) == (try example("mode-static")))
    #expect(Lines.mode(.off) == (try example("mode-off")))
    #expect(Lines.step(3) == (try example("step")))
    #expect(Lines.value(step: 7, dpi: 16_000) == (try example("value")))
}
