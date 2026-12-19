using System.Globalization;

namespace Retroglow;

/// <summary>A color as the mouse takes it.</summary>
public readonly record struct Rgb(byte Red, byte Green, byte Blue)
{
    /// <summary>Reads <c>RRGGBB</c>.</summary>
    public static Rgb? Parse(string hex)
    {
        if (hex.Length != 6 || !uint.TryParse(hex, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out var value))
        {
            return null;
        }
        return new Rgb((byte)(value >> 16), (byte)(value >> 8), (byte)value);
    }

    public string Hex => $"{Red:X2}{Green:X2}{Blue:X2}";
}

/// <summary>What the DPI light under the mouse shows while Retroglow paints the mouse.</summary>
public enum Indicator
{
    Dpi,
    Lit,
    Off,
}

/// <summary>A lighting mode the mouse runs by itself, in the order its button steps through them.</summary>
public enum Mode
{
    Cycle,
    Breathe,
    Interactive,
    Static,
    Off,
}

/// <summary>What Retroglow remembers between runs.</summary>
public sealed record Settings
{
    /// <summary>Whether Retroglow paints the mouse with <see cref="Color"/>, in place of the mode the mouse runs by itself.</summary>
    public bool Custom { get; init; }
    public Rgb Color { get; init; } = new(0xFF, 0x42, 0x00);
    /// <summary>Percent.</summary>
    public int Brightness { get; init; } = 100;
    public Indicator Indicator { get; init; } = Indicator.Dpi;
    /// <summary>Whether the engine starts at login to put the color back.</summary>
    public bool Helper { get; init; }
}

/// <summary>What the engine knows of the mouse.</summary>
public sealed record Status
{
    public bool Connected { get; init; }
    public string? Firmware { get; init; }
    public Mode? Mode { get; init; }
    /// <summary>The DPI step in use, counted from 1.</summary>
    public int? Step { get; init; }
    /// <summary>The DPI of each step. Empty when not known.</summary>
    public IReadOnlyList<int> Dpi { get; init; } = [];
    /// <summary>What stands in the way, in words for the user.</summary>
    public string? Problem { get; init; }

    public bool Equals(Status? other) =>
        other is not null && Connected == other.Connected && Firmware == other.Firmware && Mode == other.Mode && Step == other.Step
        && Dpi.SequenceEqual(other.Dpi) && Problem == other.Problem;

    public override int GetHashCode() => HashCode.Combine(Connected, Firmware, Mode, Step, Dpi.Count, Problem);
}

/// <summary>Something the engine says.</summary>
public abstract record Message
{
    public sealed record OfSettings(Settings Settings) : Message;

    public sealed record OfStatus(Status Status) : Message;

    /// <summary>Another Retroglow window is opening, and this one should close.</summary>
    public sealed record Close : Message;
}

/// <summary>
/// The lines of text the window and Retroglow's engine say to each other: one message a line,
/// a word for what it is and then <c>key=value</c> pairs. <c>docs/ENGINE.md</c> describes
/// them, and <c>docs/engine-lines.txt</c> holds the examples these tests and the engine's both read.
/// </summary>
public static class Lines
{
    /// <summary>
    /// Reads a line the engine said. Nothing for a line this window doesn't know, which a
    /// newer engine might say.
    /// </summary>
    public static Message? Read(string line)
    {
        var space = line.IndexOf(' ', StringComparison.Ordinal);
        var word = space < 0 ? line : line[..space];
        var values = Pairs(space < 0 ? "" : line[(space + 1)..]);
        string? Value(string key) => values.GetValueOrDefault(key);
        switch (word)
        {
            case "close":
                return new Message.Close();
            case "settings":
                var defaults = new Settings();
                return new Message.OfSettings(new Settings
                {
                    Custom = Value("custom") == "on",
                    Color = Value("color") is { } hex && Rgb.Parse(hex) is { } color ? color : defaults.Color,
                    Brightness = Number(Value("brightness")) ?? defaults.Brightness,
                    Indicator = Word<Indicator>(Value("indicator")) ?? defaults.Indicator,
                    Helper = Value("helper") == "on",
                });
            case "status":
                return new Message.OfStatus(new Status
                {
                    Connected = Value("connected") == "yes",
                    Firmware = Value("firmware"),
                    Mode = Word<Mode>(Value("mode")),
                    Step = Number(Value("step")),
                    Dpi = [.. (Value("dpi") ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries).Select(Number).OfType<int>()],
                    Problem = Value("problem"),
                });
            default:
                return null;
        }
    }

    public static string Apply(Settings settings) =>
        $"apply custom={OnOff(settings.Custom)} color={settings.Color.Hex} brightness={Text(settings.Brightness)}"
        + $" indicator={Word(settings.Indicator)} helper={OnOff(settings.Helper)}";

    public static string Mode(Mode mode) => $"mode {Word(mode)}";

    /// <summary><paramref name="step"/> counted from 1.</summary>
    public static string Step(int step) => $"step {Text(step)}";

    public static string Value(int step, int dpi) => $"value {Text(step)} {Text(dpi)}";

    private static string OnOff(bool on) => on ? "on" : "off";

    private static string Text(int number) => number.ToString(CultureInfo.InvariantCulture);

    private static int? Number(string? text) =>
        int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out var number) ? number : null;

    /// <summary>The word the lines use for a value: its name in lower case.</summary>
    private static string Word<T>(T value)
        where T : struct, Enum => Enum.GetName(value)!.ToLowerInvariant();

    private static T? Word<T>(string? word)
        where T : struct, Enum
    {
        foreach (var value in Enum.GetValues<T>())
        {
            if (Word(value) == word)
            {
                return value;
            }
        }
        return null;
    }

    /// <summary>
    /// The <c>key=value</c> pairs of a line, after its first word. A pair called
    /// <c>problem</c> is the last one: its value runs to the end of the line, spaces and all.
    /// </summary>
    private static Dictionary<string, string> Pairs(string rest)
    {
        var found = new Dictionary<string, string>(StringComparer.Ordinal);
        var remaining = rest.AsSpan();
        while (true)
        {
            remaining = remaining.TrimStart(' ');
            var equals = remaining.IndexOf('=');
            if (equals < 0)
            {
                break;
            }
            var key = remaining[..equals].ToString();
            var afterEquals = remaining[(equals + 1)..];
            if (key == "problem")
            {
                found[key] = afterEquals.ToString();
                break;
            }
            var end = afterEquals.IndexOf(' ');
            end = end < 0 ? afterEquals.Length : end;
            found[key] = afterEquals[..end].ToString();
            remaining = afterEquals[end..];
        }
        return found;
    }
}
