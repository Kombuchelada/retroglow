using Xunit;

namespace Retroglow.Tests;

public class LinesTests
{
    private static readonly Settings Custom = new()
    {
        Custom = true,
        Color = new Rgb(0x00, 0xFF, 0x80),
        Brightness = 35,
        Indicator = Indicator.Lit,
        Helper = true,
    };

    [Fact]
    public void TheEngineSettingsAreRead()
    {
        Assert.Equal(new Message.OfSettings(new Settings()), Lines.Read(Examples.Line("settings-default")));
        Assert.Equal(new Message.OfSettings(Custom), Lines.Read(Examples.Line("settings-custom")));
    }

    [Fact]
    public void WhatTheEngineKnowsOfTheMouseIsRead()
    {
        var connected = new Status
        {
            Connected = true,
            Firmware = "V1.00.07",
            Mode = Mode.Breathe,
            Step = 2,
            Dpi = [400, 800, 1200, 1600, 2400, 3200, 5000],
        };
        Assert.Equal(new Message.OfStatus(connected), Lines.Read(Examples.Line("status-connected")));

        Assert.Equal(new Message.OfStatus(new Status()), Lines.Read(Examples.Line("status-absent")));

        var noPermission = new Status { Problem = "No permission to open /dev/hidraw2. Replug the mouse." };
        Assert.Equal(new Message.OfStatus(noPermission), Lines.Read(Examples.Line("status-no-permission")));

        var refused = new Status
        {
            Connected = true,
            Firmware = "V1.00.07",
            Mode = Mode.Static,
            Problem = "The mouse refused command 52 40.",
        };
        Assert.Equal(new Message.OfStatus(refused), Lines.Read(Examples.Line("status-refused")));
    }

    [Fact]
    public void AProblemKeepsItsSpacesAndEqualsSigns()
    {
        var expected = new Status { Problem = "Set a=b, then  retry" };
        Assert.Equal(new Message.OfStatus(expected), Lines.Read("status connected=no problem=Set a=b, then  retry"));
    }

    [Fact]
    public void TheEngineAskingToCloseIsRead() => Assert.Equal(new Message.Close(), Lines.Read(Examples.Line("close")));

    [Fact]
    public void ALineFromANewerEngineIsPassedOver()
    {
        Assert.Null(Lines.Read("battery level=80"));
        Assert.Null(Lines.Read(""));
    }

    [Fact]
    public void WhatTheWindowSaysIsWhatTheEngineReads()
    {
        Assert.Equal(Examples.Line("apply"), Lines.Apply(Custom));
        Assert.Equal(Examples.Line("apply-off"), Lines.Apply(new Settings { Indicator = Indicator.Off }));
        Assert.Equal(Examples.Line("mode-cycle"), Lines.Mode(Mode.Cycle));
        Assert.Equal(Examples.Line("mode-breathe"), Lines.Mode(Mode.Breathe));
        Assert.Equal(Examples.Line("mode-interactive"), Lines.Mode(Mode.Interactive));
        Assert.Equal(Examples.Line("mode-static"), Lines.Mode(Mode.Static));
        Assert.Equal(Examples.Line("mode-off"), Lines.Mode(Mode.Off));
        Assert.Equal(Examples.Line("step"), Lines.Step(3));
        Assert.Equal(Examples.Line("value"), Lines.Value(7, 16_000));
    }
}

/// <summary>
/// The examples in <c>docs/engine-lines.txt</c>, which the engine's own tests hold to mean
/// the same things.
/// </summary>
internal static class Examples
{
    private static readonly string[] All = File.ReadAllLines(Path.Combine(Root(), "docs", "engine-lines.txt"));

    public static string Line(string name)
    {
        var prefix = name + ": ";
        var line = All.FirstOrDefault(line => line.StartsWith(prefix, StringComparison.Ordinal));
        Assert.True(line is not null, $"docs/engine-lines.txt has no example called {name}");
        return line![prefix.Length..];
    }

    /// <summary>The repository, found from where the tests were built.</summary>
    private static string Root()
    {
        for (var folder = new DirectoryInfo(AppContext.BaseDirectory); folder is not null; folder = folder.Parent)
        {
            if (File.Exists(Path.Combine(folder.FullName, "docs", "engine-lines.txt")))
            {
                return folder.FullName;
            }
        }
        throw new DirectoryNotFoundException("docs/engine-lines.txt is not above " + AppContext.BaseDirectory);
    }
}
