import Foundation
import Observation

/// What the window shows and what using it asks of the engine. The views bind to this; it
/// holds no knowledge of the mouse.
@MainActor
@Observable
public final class WindowModel {
    public private(set) var settings = Settings()
    public private(set) var status = Status()
    /// Why the engine isn't running. `nil` while it is.
    public private(set) var failure: String?
    /// What the login item had to say the last time it was set.
    public private(set) var loginProblem: String?
    /// Set when the engine asked this window to close, for another that is opening.
    public private(set) var shouldClose = false

    /// How long a DPI value has to stay unchanged before it is sent. Each one sent is a
    /// write to the mouse's own storage, which wears.
    public static let settleTime = Duration.milliseconds(400)

    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private let loginItem: any LoginItem
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var pendingValue: Int?

    public static let dpiRange = 100...16_000
    public static let brightnessRange = 5...100

    public init(engine: Engine, loginItem: any LoginItem) {
        self.engine = engine
        self.loginItem = loginItem
        engine.onMessage = { [weak self] in self?.take($0) }
        engine.onFailure = { [weak self] in self?.fail($0) }
    }

    public func start() {
        engine.start()
    }

    /// Sends what is still settling, and lets the engine finish and save. Called as the
    /// window closes.
    public func stop() {
        sendPendingValue()
        engine.stop()
    }

    /// What stands in the way, to show under the first line.
    public var problem: String? {
        failure ?? status.problem ?? loginProblem
    }

    /// Whether the controls that need a mouse can be used.
    public var mouseReady: Bool {
        failure == nil && status.connected
    }

    /// Whether the DPI steps are known, so their controls can be shown filled in.
    public var dpiKnown: Bool {
        mouseReady && status.dpi.count == 7 && status.step.map { (1...7).contains($0) } == true
    }

    // MARK: Lighting

    /// The mode shown as chosen: the painted color, one of the mouse's own, or nothing while
    /// no mouse has said.
    public var lighting: Lighting? {
        if settings.custom { return .custom }
        return status.mode.map(Lighting.mode)
    }

    public func choose(_ lighting: Lighting) {
        switch lighting {
        case .custom:
            settings.custom = true
            engine.apply(settings)
        case let .mode(mode):
            // One of the mouse's own modes takes the place of a painted color.
            settings.custom = false
            status.mode = mode
            engine.setMode(mode)
        }
    }

    public var color: RGB {
        get { settings.color }
        set { change { $0.color = newValue } }
    }

    public var brightness: Int {
        get { settings.brightness }
        set { change { $0.brightness = min(max(newValue, Self.brightnessRange.lowerBound), Self.brightnessRange.upperBound) } }
    }

    public var indicator: Indicator {
        get { settings.indicator }
        set { change { $0.indicator = newValue } }
    }

    public var helper: Bool {
        get { settings.helper }
        set {
            guard newValue != settings.helper else { return }
            // The engine saves the setting first: the helper reads it as it starts, and
            // ends if the setting doesn't ask for it.
            change { $0.helper = newValue }
            loginProblem = loginItem.set(newValue)
        }
    }

    private func change(_ edit: (inout Settings) -> Void) {
        var changed = settings
        edit(&changed)
        guard changed != settings else { return }
        settings = changed
        engine.apply(settings)
    }

    // MARK: DPI

    /// The step in use, counted from 1.
    public var step: Int {
        get { status.step ?? 1 }
        set {
            guard dpiKnown, newValue != status.step else { return }
            sendPendingValue()
            status.step = newValue
            engine.setStep(newValue)
        }
    }

    /// The DPI of the step in use. Sent to the mouse once it has stayed put for a moment.
    public var stepValue: Int {
        get { pendingValue ?? (dpiKnown ? status.dpi[step - 1] : Self.dpiRange.lowerBound) }
        set {
            guard dpiKnown else { return }
            // The mouse takes hundreds.
            let rounded = min(max((newValue + 50) / 100 * 100, Self.dpiRange.lowerBound), Self.dpiRange.upperBound)
            guard rounded != stepValue else { return }
            pendingValue = rounded
            status.dpi[step - 1] = rounded
            settling?.cancel()
            settling = Task { [weak self] in
                try? await Task.sleep(for: Self.settleTime)
                guard !Task.isCancelled else { return }
                self?.sendPendingValue()
            }
        }
    }

    private func sendPendingValue() {
        settling?.cancel()
        settling = nil
        guard let value = pendingValue, let step = status.step else { return }
        pendingValue = nil
        engine.setStepValue(step: step, dpi: value)
    }

    // MARK: From the engine

    private func take(_ message: Message) {
        switch message {
        case let .settings(saved):
            settings = saved
            if saved.helper {
                // Registered again if it was lost, as after the app was moved or reinstalled.
                loginProblem = loginItem.set(true)
            }
        case var .status(new):
            // A value still settling is the user's until it is sent.
            if let pendingValue, let step = new.step, new.dpi.indices.contains(step - 1), step == status.step {
                new.dpi[step - 1] = pendingValue
            }
            status = new
        case .close:
            shouldClose = true
        }
    }

    private func fail(_ problem: String) {
        failure = problem
        status = Status()
    }
}

/// What lights the mouse: one of its own modes, or a color Retroglow paints.
public enum Lighting: Hashable, Identifiable, Sendable {
    case mode(Mode)
    case custom

    public static let all: [Lighting] = Mode.allCases.map(Lighting.mode) + [.custom]

    public var id: Self { self }

    public var name: String {
        switch self {
        case let .mode(mode): mode.name
        case .custom: "Custom color"
        }
    }

    public var hint: String {
        switch self {
        case let .mode(mode): mode.hint
        case .custom: "One color of your choosing, painted on by Retroglow"
        }
    }
}

/// A color offered by name. The names are part of what makes them usable without telling
/// hues apart.
public struct NamedColor: Identifiable, Hashable, Sendable {
    public let name: String
    public let color: RGB

    public var id: RGB { color }

    public static let all = [
        NamedColor(name: "Red", color: RGB(red: 0xFF, green: 0x00, blue: 0x00)),
        NamedColor(name: "Orange", color: RGB(red: 0xFF, green: 0x42, blue: 0x00)),
        NamedColor(name: "Yellow", color: RGB(red: 0xFF, green: 0xC8, blue: 0x00)),
        NamedColor(name: "Green", color: RGB(red: 0x00, green: 0xFF, blue: 0x00)),
        NamedColor(name: "Cyan", color: RGB(red: 0x00, green: 0xFF, blue: 0xFF)),
        NamedColor(name: "Blue", color: RGB(red: 0x00, green: 0x00, blue: 0xFF)),
        NamedColor(name: "Purple", color: RGB(red: 0x80, green: 0x00, blue: 0xFF)),
        NamedColor(name: "Pink", color: RGB(red: 0xFF, green: 0x00, blue: 0x80)),
        NamedColor(name: "White", color: RGB(red: 0xFF, green: 0xFF, blue: 0xFF)),
    ]

    /// The name of `color`, if it is one of these.
    public static func name(of color: RGB) -> String? {
        all.first { $0.color == color }?.name
    }
}
