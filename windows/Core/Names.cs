namespace Retroglow;

/// <summary>What lights the mouse: one of its own modes, or a color Retroglow paints.</summary>
public readonly record struct Lighting
{
    /// <summary>The mouse's own mode, or nothing for the painted color.</summary>
    public Mode? Mode { get; }

    private Lighting(Mode? mode) => Mode = mode;

    public static Lighting Of(Mode mode) => new(mode);

    public static Lighting Custom { get; } = new(null);

    public bool IsCustom => Mode is null;

    /// <summary>In the order the window shows them.</summary>
    public static IReadOnlyList<Lighting> All { get; } = [.. Enum.GetValues<Mode>().Select(Of), Custom];

    public string Name => Mode switch
    {
        Retroglow.Mode.Cycle => "Color cycle",
        Retroglow.Mode.Breathe => "Breathe",
        Retroglow.Mode.Interactive => "On click",
        Retroglow.Mode.Static => "Steady",
        Retroglow.Mode.Off => "Off",
        _ => "Custom color",
    };

    public string Hint => Mode switch
    {
        Retroglow.Mode.Cycle => "Fades through the colors",
        Retroglow.Mode.Breathe => "Pulses, changing color with each pulse",
        Retroglow.Mode.Interactive => "Lights up when you click",
        Retroglow.Mode.Static => "The mouse's own steady color",
        Retroglow.Mode.Off => "Lights off; the DPI light stays on",
        _ => "One color of your choosing, painted on by Retroglow",
    };
}

/// <summary>
/// A color offered by name. The names are part of what makes them usable without telling
/// hues apart.
/// </summary>
public sealed record NamedColor(string Name, Rgb Color)
{
    public static IReadOnlyList<NamedColor> All { get; } =
    [
        new("Red", new(0xFF, 0x00, 0x00)),
        new("Orange", new(0xFF, 0x42, 0x00)),
        new("Yellow", new(0xFF, 0xC8, 0x00)),
        new("Green", new(0x00, 0xFF, 0x00)),
        new("Cyan", new(0x00, 0xFF, 0xFF)),
        new("Blue", new(0x00, 0x00, 0xFF)),
        new("Purple", new(0x80, 0x00, 0xFF)),
        new("Pink", new(0xFF, 0x00, 0x80)),
        new("White", new(0xFF, 0xFF, 0xFF)),
    ];

    /// <summary>The name of <paramref name="color"/>, if it is one of these.</summary>
    public static string? NameOf(Rgb color) => All.FirstOrDefault(named => named.Color == color)?.Name;
}

public static class IndicatorNames
{
    public static string Name(this Indicator indicator) => indicator switch
    {
        Indicator.Dpi => "Shows the DPI step",
        Indicator.Lit => "Fully lit",
        _ => "Off",
    };
}
