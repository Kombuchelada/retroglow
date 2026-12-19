import Foundation

/// Retroglow's engine, run for this window: the program that does everything with the mouse.
/// The window tells it what was asked, and shows what it says.
@MainActor
public final class Engine {
    /// Called for each thing the engine says.
    public var onMessage: (Message) -> Void = { _ in }
    /// Called when the engine isn't running, with why. Nothing asked of it will happen.
    public var onFailure: (String) -> Void = { _ in }

    private let program: URL?
    private let process = Process()
    private let input = Pipe()
    private var stopping = false
    /// The last thing the engine said on its standard error: why it ended, when it ends.
    private var complaint: String?

    /// The engine inside the app, beside the app's own program.
    public static var bundled: URL? {
        Bundle.main.url(forAuxiliaryExecutable: "retroglow-engine")
    }

    /// `program` is the engine's file. Nothing runs until `start()`.
    public init(program: URL?) {
        self.program = program
    }

    public func start() {
        guard let program else {
            onFailure("Retroglow's engine is missing from the app. Install Retroglow again.")
            return
        }
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = program
        process.arguments = ["--serve"]
        // The app registers the login helper with macOS itself, as a sandboxed app must.
        process.environment = ProcessInfo.processInfo.environment.merging(["RETROGLOW_LOGIN": "window"]) { _, new in new }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.ended() }
        }
        do {
            try process.run()
        } catch {
            onFailure("Could not start Retroglow's engine: \(error.localizedDescription)")
            return
        }
        Task { [weak self] in
            for try await line in output.fileHandleForReading.bytes.lines {
                guard let message = Lines.read(line) else { continue }
                self?.onMessage(message)
            }
        }
        Task { [weak self] in
            for try await line in errors.fileHandleForReading.bytes.lines {
                // Passed on to whoever is reading this app's own standard error.
                FileHandle.standardError.write(Data((line + "\n").utf8))
                let words = line.trimmingPrefix("retroglow-engine: ")
                if !words.isEmpty {
                    self?.complaint = String(words)
                }
            }
        }
    }

    /// Lets the engine finish what it was asked and save, and waits for it to end.
    public func stop() {
        guard !stopping, process.isRunning else { return }
        stopping = true
        // The end of its input is how the engine knows the window has closed.
        try? input.fileHandleForWriting.close()
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        if process.isRunning {
            process.terminate()
        }
    }

    public func apply(_ settings: Settings) {
        say(Lines.apply(settings))
    }

    public func setMode(_ mode: Mode) {
        say(Lines.mode(mode))
    }

    /// `step` counted from 1.
    public func setStep(_ step: Int) {
        say(Lines.step(step))
    }

    public func setStepValue(step: Int, dpi: Int) {
        say(Lines.value(step: step, dpi: dpi))
    }

    private func say(_ line: String) {
        guard process.isRunning, !stopping else { return }
        try? input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
    }

    private func ended() {
        guard !stopping else { return }
        // Its last words may still be on their way through the pipe.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            self.onFailure(self.complaint ?? "Retroglow's engine stopped. Quit Retroglow and open it again.")
        }
    }
}
