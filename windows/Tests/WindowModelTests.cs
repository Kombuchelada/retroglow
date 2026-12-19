using System.Collections.Concurrent;
using Xunit;

namespace Retroglow.Tests;

// The window's model with an engine behind it that is a stand-in program: it says what a
// test has it say, and keeps what the window says to it. So what is checked is what the real
// engine would be told when the controls are used, and what they show for what it says.
public sealed class WindowModelTests : IDisposable
{
    private const string SavedDefaults = "settings custom=off color=FF4200 brightness=100 indicator=dpi helper=off";
    private const string Connected = "status connected=yes firmware=V1.00.07 mode=breathe step=2 dpi=400,800,1200,1600,2400,3200,5000";

    /// <summary>Records what the login item was set to.</summary>
    private sealed class FakeLoginItem : ILoginItem
    {
        public List<bool> Calls { get; } = [];
        public string? Answer { get; set; }

        public void SetEnabled(bool enabled, Action<string?> said)
        {
            Calls.Add(enabled);
            said(Answer);
        }
    }

    private readonly string folder = Directory.CreateTempSubdirectory("retroglow-test-").FullName;
    private readonly ConcurrentQueue<Action> posted = new();
    private readonly FakeLoginItem loginItem = new();

    private readonly List<WindowModel> models = [];

    public void Dispose()
    {
        // Each stand-in ends when its window closes, as the engine does, and lets go of its files.
        foreach (var model in models)
        {
            model.Stop();
        }
        Directory.Delete(folder, recursive: true);
    }

    /// <summary>A model on a stand-in engine that says <paramref name="lines"/> and then listens, or ends with last words.</summary>
    private WindowModel Model(string[] lines, string? lastWords = null)
    {
        var said = Path.Combine(folder, "said");
        File.WriteAllText(said, string.Concat(lines.Select(line => line + "\n")));
        var standIn = Path.Combine(AppContext.BaseDirectory, OperatingSystem.IsWindows() ? "Retroglow.StandIn.exe" : "Retroglow.StandIn");
        string[] arguments = lastWords is null ? [said, Path.Combine(folder, "heard")] : [said, Path.Combine(folder, "heard"), lastWords];
        var model = new WindowModel(new Engine(standIn, posted.Enqueue, arguments), loginItem, posted.Enqueue);
        models.Add(model);
        model.Start();
        return model;
    }

    /// <summary>Does what was posted to the window's thread, as the window's thread would.</summary>
    private void Pump()
    {
        while (posted.TryDequeue(out var action))
        {
            action();
        }
    }

    /// <summary>Waits until <paramref name="condition"/> holds, as it will once the engine's lines have arrived.</summary>
    private void Until(string what, Func<bool> condition)
    {
        for (var tries = 0; tries < 1000; tries++)
        {
            Pump();
            if (condition())
            {
                return;
            }
            Thread.Sleep(10);
        }
        Assert.Fail($"Waited ten seconds for this, which never came: {what}");
    }

    /// <summary>What the engine was told, once the window has closed and the engine with it.</summary>
    private string[] Heard(WindowModel model)
    {
        model.Stop();
        var heard = Path.Combine(folder, "heard");
        return File.Exists(heard) ? File.ReadAllText(heard).Split('\n', StringSplitOptions.RemoveEmptyEntries) : [];
    }

    [Fact]
    public void TheMouseIsShownAsTheEngineDescribesIt()
    {
        var model = Model([SavedDefaults, Connected]);
        Until("the status arrives", () => model.Status.Connected);

        Assert.Equal(Lighting.Of(Mode.Breathe), model.Lighting);
        Assert.True(model.MouseReady);
        Assert.True(model.DpiKnown);
        Assert.Equal(2, model.Step);
        Assert.Equal(800, model.StepValue);
        Assert.Null(model.Problem);
        // Nothing is registered at sign-in that wasn't asked for.
        Assert.Empty(loginItem.Calls);
    }

    [Fact]
    public void WithNoMouseTheSavedColorIsStillShownAndTheProblemSaid()
    {
        var model = Model(
        [
            "settings custom=on color=0000FF brightness=40 indicator=lit helper=on",
            "status connected=no problem=No permission to open the mouse.",
        ]);
        Until("the status arrives", () => model.Problem is not null);

        Assert.Equal("No permission to open the mouse.", model.Problem);
        Assert.False(model.MouseReady);
        Assert.False(model.DpiKnown);
        Assert.Equal(Lighting.Custom, model.Lighting);
        Assert.Equal(new Rgb(0, 0, 0xFF), model.Color);
        Assert.Equal(40, model.Brightness);
        Assert.Equal(Indicator.Lit, model.Indicator);
        Assert.True(model.Helper);
        // A helper that was asked for is registered again, in case it was lost.
        Assert.Equal([true], loginItem.Calls);
    }

    [Fact]
    public void ChoosingOneOfTheMouseModesTellsTheEngineThatMode()
    {
        var model = Model(["settings custom=on color=0000FF brightness=40 indicator=lit helper=off", Connected]);
        Until("the status arrives", () => model.Status.Connected);
        model.Choose(Lighting.Of(Mode.Static));

        // Shown at once, without waiting for the mouse.
        Assert.Equal(Lighting.Of(Mode.Static), model.Lighting);
        Assert.Equal(["mode static"], Heard(model));
    }

    [Fact]
    public void TheCustomColorControlsTellTheEngineTheWholeOfTheSettings()
    {
        var model = Model([SavedDefaults, Connected]);
        Until("the status arrives", () => model.Status.Connected);

        model.Choose(Lighting.Custom);
        model.Color = new Rgb(0, 0xFF, 0);
        model.Brightness = 60;
        model.Indicator = Indicator.Off;
        model.Helper = true;
        // Set to what it already is, as a slider does while it is held still.
        model.Brightness = 60;

        Assert.Equal(
            [
                "apply custom=on color=FF4200 brightness=100 indicator=dpi helper=off",
                "apply custom=on color=00FF00 brightness=100 indicator=dpi helper=off",
                "apply custom=on color=00FF00 brightness=60 indicator=dpi helper=off",
                "apply custom=on color=00FF00 brightness=60 indicator=off helper=off",
                "apply custom=on color=00FF00 brightness=60 indicator=off helper=on",
            ],
            Heard(model));
        Assert.Equal([true], loginItem.Calls);
    }

    [Fact]
    public void WhatTheLoginItemSaysIsShown()
    {
        var model = Model([SavedDefaults, Connected]);
        Until("the status arrives", () => model.Status.Connected);
        loginItem.Answer = "Turn Retroglow on under Startup apps.";
        model.Helper = true;
        Assert.Equal("Turn Retroglow on under Startup apps.", model.Problem);

        loginItem.Answer = null;
        model.Helper = false;
        Assert.Null(model.Problem);
        Assert.Equal([true, false], loginItem.Calls);
    }

    [Fact]
    public void ChoosingADpiStepTellsTheEngineTheStep()
    {
        var model = Model([Connected]);
        Until("the status arrives", () => model.DpiKnown);
        model.Step = 5;

        Assert.Equal(2400, model.StepValue);
        Assert.Equal(["step 5"], Heard(model));
    }

    [Fact]
    public void ADpiSteppedThroughIsSentOnceWhenItSettles()
    {
        var model = Model([Connected]);
        Until("the status arrives", () => model.DpiKnown);
        // Up three times, as with the box's arrows.
        foreach (var value in new[] { 900, 1000, 1100 })
        {
            model.StepValue = value;
        }
        // Shown at once.
        Assert.Equal(1100, model.Status.Dpi[1]);
        Thread.Sleep(WindowModel.SettleTime * 2);
        Pump();

        // Every write is a save to the mouse's own storage, which wears.
        Assert.Equal(["value 2 1100"], Heard(model));
    }

    [Fact]
    public void ADpiStillSettlingIsSentBeforeTheWindowCloses()
    {
        var model = Model([Connected]);
        Until("the status arrives", () => model.DpiKnown);
        model.StepValue = 1640;

        // Rounded to the hundred the mouse takes.
        Assert.Equal(["value 2 1600"], Heard(model));
    }

    [Fact]
    public void TheEngineAskingToCloseIsPassedOn()
    {
        var model = Model([Connected, "close"]);
        Until("the engine asks", () => model.ShouldClose);
    }

    [Fact]
    public void AnEngineThatEndsIsSaidWithItsLastWords()
    {
        var model = Model([Connected], lastWords: "retroglow-engine: A Retroglow window is already open.");
        Until("the engine ends", () => model.Failure is not null);

        Assert.Equal("A Retroglow window is already open.", model.Problem);
        // Nothing asked now would happen.
        Assert.False(model.MouseReady);
    }

    [Fact]
    public void AMissingEngineIsSaid()
    {
        var model = new WindowModel(new Engine(null, posted.Enqueue), loginItem, posted.Enqueue);
        model.Start();
        Assert.Contains("engine is missing", model.Problem, StringComparison.Ordinal);
    }
}
