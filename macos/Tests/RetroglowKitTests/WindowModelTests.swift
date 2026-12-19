import Foundation
import RetroglowKit
import Testing

// The window's model with an engine behind it that is a stand-in program: it says what a
// test has it say, and keeps what the window says to it. So what is checked is what the real
// engine would be told when the controls are used, and what they show for what it says.

private let savedDefaults = "settings custom=off color=FF4200 brightness=100 indicator=dpi helper=off"
private let connected = "status connected=yes firmware=V1.00.07 mode=breathe step=2 dpi=400,800,1200,1600,2400,3200,5000"

/// Records what the login item was set to.
@MainActor
private final class FakeLoginItem: LoginItem {
    var calls: [Bool] = []
    var answer: String?

    func set(_ enabled: Bool) -> String? {
        calls.append(enabled)
        return answer
    }
}

@MainActor
private final class Fixture {
    let folder: URL
    let model: WindowModel
    let loginItem = FakeLoginItem()

    /// A model on a stand-in engine that says `lines` and then listens.
    init(_ lines: [String], then ending: String? = nil) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("retroglow-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appendingPathComponent("engine")
        let said = lines.map { "echo '\($0)'" }.joined(separator: "\n")
        let rest = ending ?? "exec cat > '\(folder.path)/heard'"
        try "#!/bin/sh\n\(said)\n\(rest)\n".write(to: program, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        model = WindowModel(engine: Engine(program: program), loginItem: loginItem)
        model.start()
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Waits until `condition` holds, as it will once the engine's lines have arrived.
    func until(_ what: Comment, _ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition(), what)
    }

    /// What the engine was told, once the window has closed and the engine with it.
    func heard() throws -> [String] {
        model.stop()
        let text = (try? String(contentsOf: folder.appendingPathComponent("heard"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }
}

@MainActor @Test func theMouseIsShownAsTheEngineDescribesIt() async throws {
    let fixture = try Fixture([savedDefaults, connected])
    try await fixture.until("the status arrives") { fixture.model.status.connected }

    #expect(fixture.model.lighting == .mode(.breathe))
    #expect(fixture.model.mouseReady)
    #expect(fixture.model.dpiKnown)
    #expect(fixture.model.step == 2)
    #expect(fixture.model.stepValue == 800)
    #expect(fixture.model.problem == nil)
    #expect(fixture.loginItem.calls.isEmpty, "nothing is registered at login that wasn't asked for")
}

@MainActor @Test func withNoMouseTheSavedColorIsStillShownAndTheProblemSaid() async throws {
    let fixture = try Fixture([
        "settings custom=on color=0000FF brightness=40 indicator=lit helper=on",
        "status connected=no problem=No permission to open the mouse.",
    ])
    try await fixture.until("the status arrives") { fixture.model.problem != nil }

    #expect(fixture.model.problem == "No permission to open the mouse.")
    #expect(!fixture.model.mouseReady)
    #expect(!fixture.model.dpiKnown)
    #expect(fixture.model.lighting == .custom)
    #expect(fixture.model.color == RGB(red: 0, green: 0, blue: 0xFF))
    #expect(fixture.model.brightness == 40)
    #expect(fixture.model.indicator == .lit)
    #expect(fixture.model.helper)
    #expect(fixture.loginItem.calls == [true], "a helper that was asked for is registered again, in case it was lost")
}

@MainActor @Test func choosingOneOfTheMouseModesTellsTheEngineThatMode() async throws {
    let fixture = try Fixture(["settings custom=on color=0000FF brightness=40 indicator=lit helper=off", connected])
    try await fixture.until("the status arrives") { fixture.model.status.connected }
    fixture.model.choose(.mode(.static))

    #expect(fixture.model.lighting == .mode(.static), "shown at once, without waiting for the mouse")
    #expect(try fixture.heard() == ["mode static"])
}

@MainActor @Test func theCustomColorControlsTellTheEngineTheWholeOfTheSettings() async throws {
    let fixture = try Fixture([savedDefaults, connected])
    try await fixture.until("the status arrives") { fixture.model.status.connected }

    fixture.model.choose(.custom)
    fixture.model.color = RGB(red: 0, green: 0xFF, blue: 0)
    fixture.model.brightness = 60
    fixture.model.indicator = .off
    fixture.model.helper = true
    // Set to what it already is, as a slider does while it is held still.
    fixture.model.brightness = 60

    #expect(
        try fixture.heard() == [
            "apply custom=on color=FF4200 brightness=100 indicator=dpi helper=off",
            "apply custom=on color=00FF00 brightness=100 indicator=dpi helper=off",
            "apply custom=on color=00FF00 brightness=60 indicator=dpi helper=off",
            "apply custom=on color=00FF00 brightness=60 indicator=off helper=off",
            "apply custom=on color=00FF00 brightness=60 indicator=off helper=on",
        ])
    #expect(fixture.loginItem.calls == [true])
}

@MainActor @Test func whatTheLoginItemSaysIsShown() async throws {
    let fixture = try Fixture([savedDefaults, connected])
    try await fixture.until("the status arrives") { fixture.model.status.connected }
    fixture.loginItem.answer = "Allow Retroglow under Login Items."
    fixture.model.helper = true
    #expect(fixture.model.problem == "Allow Retroglow under Login Items.")

    fixture.loginItem.answer = nil
    fixture.model.helper = false
    #expect(fixture.model.problem == nil)
    #expect(fixture.loginItem.calls == [true, false])
}

@MainActor @Test func choosingADpiStepTellsTheEngineTheStep() async throws {
    let fixture = try Fixture([connected])
    try await fixture.until("the status arrives") { fixture.model.dpiKnown }
    fixture.model.step = 5

    #expect(fixture.model.stepValue == 2400)
    #expect(try fixture.heard() == ["step 5"])
}

@MainActor @Test func aDpiSteppedThroughIsSentOnceWhenItSettles() async throws {
    let fixture = try Fixture([connected])
    try await fixture.until("the status arrives") { fixture.model.dpiKnown }
    // Up three times, as with the stepper.
    for value in [900, 1000, 1100] {
        fixture.model.stepValue = value
    }
    #expect(fixture.model.status.dpi[1] == 1100, "shown at once")
    try await Task.sleep(for: WindowModel.settleTime * 2)

    // Every write is a save to the mouse's own storage, which wears.
    #expect(try fixture.heard() == ["value 2 1100"])
}

@MainActor @Test func aDpiStillSettlingIsSentBeforeTheWindowCloses() async throws {
    let fixture = try Fixture([connected])
    try await fixture.until("the status arrives") { fixture.model.dpiKnown }
    fixture.model.stepValue = 1640

    #expect(try fixture.heard() == ["value 2 1600"], "rounded to the hundred the mouse takes")
}

@MainActor @Test func theEngineAskingToCloseIsPassedOn() async throws {
    let fixture = try Fixture([connected, "close"])
    try await fixture.until("the engine asks") { fixture.model.shouldClose }
}

@MainActor @Test func anEngineThatEndsIsSaidWithItsLastWords() async throws {
    let fixture = try Fixture([connected], then: "echo 'retroglow-engine: A Retroglow window is already open.' >&2; exit 1")
    try await fixture.until("the engine ends") { fixture.model.failure != nil }

    #expect(fixture.model.problem == "A Retroglow window is already open.")
    #expect(!fixture.model.mouseReady, "nothing asked now would happen")
}

@MainActor @Test func aMissingEngineIsSaid() {
    let model = WindowModel(engine: Engine(program: nil), loginItem: FakeLoginItem())
    model.start()
    #expect(model.problem?.contains("engine is missing") == true)
}
