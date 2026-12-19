using System.ComponentModel;
using System.Diagnostics;
using System.Text;

namespace Retroglow;

/// <summary>
/// Retroglow's engine, run for this window: the program that does everything with the mouse.
/// The window tells it what was asked, and shows what it says.
/// </summary>
public sealed class Engine
{
    /// <summary>Called for each thing the engine says.</summary>
    public Action<Message> OnMessage { get; set; } = _ => { };

    /// <summary>Called when the engine isn't running, with why. Nothing asked of it will happen.</summary>
    public Action<string> OnFailure { get; set; } = _ => { };

    private readonly string? program;
    private readonly IReadOnlyList<string> arguments;
    private readonly IReadOnlyDictionary<string, string> environment;
    private readonly Action<Action> post;
    private Process? process;
    private bool stopping;
    private bool hasEnded;
    private bool lastWordsRead;
    private bool reported;

    /// <summary>The last thing the engine said on its standard error: why it ended, when it ends.</summary>
    private string? complaint;

    /// <summary>The engine beside the app's own program.</summary>
    public static string? Bundled
    {
        get
        {
            var path = Path.Combine(AppContext.BaseDirectory, "retroglow-engine.exe");
            return File.Exists(path) ? path : null;
        }
    }

    /// <summary>
    /// <paramref name="program"/> is the engine's file. Nothing runs until <see cref="Start"/>.
    /// <paramref name="post"/> runs something on the window's thread, which is where
    /// everything here is called from and calls back on.
    /// </summary>
    public Engine(
        string? program,
        Action<Action> post,
        IReadOnlyList<string>? arguments = null,
        IReadOnlyDictionary<string, string>? environment = null)
    {
        this.program = program;
        this.post = post;
        this.arguments = arguments ?? ["--serve"];
        this.environment = environment ?? new Dictionary<string, string>();
    }

    public void Start()
    {
        if (program is null)
        {
            OnFailure("Retroglow's engine is missing from the app. Install Retroglow again.");
            return;
        }
        var start = new ProcessStartInfo(program)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardInputEncoding = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false),
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (var argument in arguments)
        {
            start.ArgumentList.Add(argument);
        }
        foreach (var (name, value) in environment)
        {
            start.Environment[name] = value;
        }
        var starting = new Process { StartInfo = start, EnableRaisingEvents = true };
        starting.OutputDataReceived += (_, said) =>
        {
            if (said.Data is { } line)
            {
                post(() => Heard(line));
            }
        };
        starting.ErrorDataReceived += (_, said) => post(() => HeardError(said.Data));
        starting.Exited += (_, _) => post(Ended);
        try
        {
            starting.Start();
        }
        catch (Exception error) when (error is Win32Exception or InvalidOperationException or IOException)
        {
            OnFailure($"Could not start Retroglow's engine: {error.Message}");
            return;
        }
        process = starting;
        starting.BeginOutputReadLine();
        starting.BeginErrorReadLine();
    }

    /// <summary>Lets the engine finish what it was asked and save, and waits for it to end.</summary>
    public void Stop()
    {
        if (stopping || process is null || process.HasExited)
        {
            return;
        }
        stopping = true;
        // The end of its input is how the engine knows the window has closed.
        process.StandardInput.Close();
        if (!process.WaitForExit(TimeSpan.FromSeconds(5)))
        {
            process.Kill();
        }
    }

    public void Apply(Settings settings) => Say(Lines.Apply(settings));

    public void SetMode(Mode mode) => Say(Lines.Mode(mode));

    /// <summary><paramref name="step"/> counted from 1.</summary>
    public void SetStep(int step) => Say(Lines.Step(step));

    public void SetStepValue(int step, int dpi) => Say(Lines.Value(step, dpi));

    private void Say(string line)
    {
        if (stopping || process is null || process.HasExited)
        {
            return;
        }
        try
        {
            // A line ends with a line feed alone, on Windows too.
            process.StandardInput.Write(line + "\n");
            process.StandardInput.Flush();
        }
        catch (IOException)
        {
            // The engine has ended, which is said when its ending is heard of.
        }
    }

    private void Heard(string line)
    {
        if (Lines.Read(line) is { } message)
        {
            OnMessage(message);
        }
    }

    private void HeardError(string? line)
    {
        if (line is null)
        {
            lastWordsRead = true;
            ReportEnd();
            return;
        }
        const string prefix = "retroglow-engine: ";
        var words = line.StartsWith(prefix, StringComparison.Ordinal) ? line[prefix.Length..] : line;
        if (words.Length > 0)
        {
            complaint = words;
        }
    }

    private void Ended()
    {
        hasEnded = true;
        ReportEnd();
        // Its last words are normally read by now. Something else holding its standard error
        // open must not keep the window from saying that the engine is gone.
        _ = Task.Delay(TimeSpan.FromSeconds(1)).ContinueWith(
            _ => post(() =>
            {
                lastWordsRead = true;
                ReportEnd();
            }),
            TaskScheduler.Default);
    }

    /// <summary>Says why the engine ended, once, when it has ended and its last words are in.</summary>
    private void ReportEnd()
    {
        if (!hasEnded || !lastWordsRead || stopping || reported)
        {
            return;
        }
        reported = true;
        OnFailure(complaint ?? "Retroglow's engine stopped. Close Retroglow and open it again.");
    }
}
