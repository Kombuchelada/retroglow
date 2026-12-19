import Foundation

/// A color as the mouse takes it.
public struct RGB: Equatable, Hashable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Reads `RRGGBB`.
    public init?(hex: String) {
        guard hex.utf8.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(red: UInt8(value >> 16 & 0xFF), green: UInt8(value >> 8 & 0xFF), blue: UInt8(value & 0xFF))
    }

    public var hex: String {
        String(format: "%02X%02X%02X", red, green, blue)
    }
}

/// What the DPI light under the mouse shows while Retroglow paints the mouse.
public enum Indicator: String, CaseIterable, Identifiable, Sendable {
    case dpi
    case lit
    case off

    public var id: Self { self }

    public var name: String {
        switch self {
        case .dpi: "Shows the DPI step"
        case .lit: "Fully lit"
        case .off: "Off"
        }
    }
}

/// A lighting mode the mouse runs by itself, in the order its button steps through them.
public enum Mode: String, CaseIterable, Identifiable, Sendable {
    case cycle
    case breathe
    case interactive
    case `static`
    case off

    public var id: Self { self }

    public var name: String {
        switch self {
        case .cycle: "Color cycle"
        case .breathe: "Breathe"
        case .interactive: "On click"
        case .static: "Steady"
        case .off: "Off"
        }
    }

    public var hint: String {
        switch self {
        case .cycle: "Fades through the colors"
        case .breathe: "Pulses, changing color with each pulse"
        case .interactive: "Lights up when you click"
        case .static: "The mouse's own steady color"
        case .off: "Lights off; the DPI light stays on"
        }
    }
}

/// What Retroglow remembers between runs.
public struct Settings: Equatable, Sendable {
    /// Whether Retroglow paints the mouse with `color`, in place of the mode the mouse runs
    /// by itself.
    public var custom = false
    public var color = RGB(red: 0xFF, green: 0x42, blue: 0x00)
    /// Percent.
    public var brightness = 100
    public var indicator = Indicator.dpi
    /// Whether the engine starts at login to put the color back.
    public var helper = false

    public init() {}
}

/// What the engine knows of the mouse.
public struct Status: Equatable, Sendable {
    public var connected = false
    public var firmware: String?
    public var mode: Mode?
    /// The DPI step in use, counted from 1.
    public var step: Int?
    /// The DPI of each step. Empty when not known.
    public var dpi: [Int] = []
    /// What stands in the way, in words for the user.
    public var problem: String?

    public init() {}
}

/// Something the engine says.
public enum Message: Equatable, Sendable {
    case settings(Settings)
    case status(Status)
    /// Another Retroglow window is opening, and this one should close.
    case close
}

/// The lines of text the window and Retroglow's engine say to each other: one message a
/// line, a word for what it is and then `key=value` pairs. `docs/ENGINE.md` describes them,
/// and `docs/engine-lines.txt` holds the examples these tests and the engine's both read.
public enum Lines {
    /// Reads a line the engine said. Nothing for a line this window doesn't know, which a
    /// newer engine might say.
    public static func read(_ line: String) -> Message? {
        let (word, rest) = split(line, at: " ")
        let values = pairs(rest)
        switch word {
        case "close":
            return .close
        case "settings":
            var settings = Settings()
            settings.custom = values["custom"] == "on"
            settings.color = values["color"].flatMap(RGB.init(hex:)) ?? settings.color
            settings.brightness = values["brightness"].flatMap { Int($0) } ?? settings.brightness
            settings.indicator = values["indicator"].flatMap(Indicator.init(rawValue:)) ?? settings.indicator
            settings.helper = values["helper"] == "on"
            return .settings(settings)
        case "status":
            var status = Status()
            status.connected = values["connected"] == "yes"
            status.firmware = values["firmware"]
            status.mode = values["mode"].flatMap(Mode.init(rawValue:))
            status.step = values["step"].flatMap { Int($0) }
            status.dpi = values["dpi"]?.split(separator: ",").compactMap { Int($0) } ?? []
            status.problem = values["problem"]
            return .status(status)
        default:
            return nil
        }
    }

    public static func apply(_ settings: Settings) -> String {
        let custom = settings.custom ? "on" : "off"
        let helper = settings.helper ? "on" : "off"
        return "apply custom=\(custom) color=\(settings.color.hex) brightness=\(settings.brightness)"
            + " indicator=\(settings.indicator.rawValue) helper=\(helper)"
    }

    public static func mode(_ mode: Mode) -> String {
        "mode \(mode.rawValue)"
    }

    /// `step` counted from 1.
    public static func step(_ step: Int) -> String {
        "step \(step)"
    }

    public static func value(step: Int, dpi: Int) -> String {
        "value \(step) \(dpi)"
    }

    private static func split(_ text: some StringProtocol, at separator: Character) -> (String, String) {
        guard let index = text.firstIndex(of: separator) else { return (String(text), "") }
        return (String(text[..<index]), String(text[text.index(after: index)...]))
    }

    /// The `key=value` pairs of a line, after its first word. A pair called `problem` is the
    /// last one: its value runs to the end of the line, spaces and all.
    private static func pairs(_ rest: String) -> [String: String] {
        var found: [String: String] = [:]
        var remaining = Substring(rest)
        while !remaining.isEmpty {
            remaining = remaining.drop { $0 == " " }
            guard let equals = remaining.firstIndex(of: "=") else { break }
            let key = String(remaining[..<equals])
            let afterEquals = remaining[remaining.index(after: equals)...]
            if key == "problem" {
                found[key] = String(afterEquals)
                break
            }
            let end = afterEquals.firstIndex(of: " ") ?? afterEquals.endIndex
            found[key] = String(afterEquals[..<end])
            remaining = afterEquals[end...]
        }
        return found
    }
}
