namespace Retroglow;

/// <summary>
/// Whether Windows starts Retroglow's helper at sign-in. The helper paints the custom color
/// again when the mouse is plugged in, with no window open.
/// </summary>
public interface ILoginItem
{
    /// <summary>
    /// Registers or unregisters the helper, and then calls <paramref name="said"/> on the
    /// window's thread with what the user should be told, if anything.
    /// </summary>
    void SetEnabled(bool enabled, Action<string?> said);
}

/// <summary>
/// What the window shows and what using it asks of the engine. The window draws this; it
/// holds no knowledge of the mouse. All of it is used from the window's thread.
/// </summary>
public sealed class WindowModel
{
    public Settings Settings { get; private set; } = new();
    public Status Status { get; private set; } = new();

    /// <summary>Why the engine isn't running. Nothing while it is.</summary>
    public string? Failure { get; private set; }

    /// <summary>What the login item had to say the last time it was set.</summary>
    public string? LoginProblem { get; private set; }

    /// <summary>Set when the engine asked this window to close, for another that is opening.</summary>
    public bool ShouldClose { get; private set; }

    /// <summary>Raised when what the window should show has changed.</summary>
    public event Action? Changed;

    /// <summary>
    /// How long a DPI value has to stay unchanged before it is sent. Each one sent is a
    /// write to the mouse's own storage, which wears.
    /// </summary>
    public static readonly TimeSpan SettleTime = TimeSpan.FromMilliseconds(400);

    public const int DpiMin = 100;
    public const int DpiMax = 16_000;
    public const int BrightnessMin = 5;
    public const int BrightnessMax = 100;
    public const int Steps = 7;

    private readonly Engine engine;
    private readonly ILoginItem loginItem;
    private readonly Action<Action> post;
    /// <summary>Counts the changes to a DPI value, so that only the last one's wait sends it.</summary>
    private int settling;
    private int? pendingValue;

    /// <summary><paramref name="post"/> runs something on the window's thread.</summary>
    public WindowModel(Engine engine, ILoginItem loginItem, Action<Action> post)
    {
        this.engine = engine;
        this.loginItem = loginItem;
        this.post = post;
        engine.OnMessage = Take;
        engine.OnFailure = Fail;
    }

    public void Start() => engine.Start();

    /// <summary>
    /// Sends what is still settling, and lets the engine finish and save. Called as the
    /// window closes.
    /// </summary>
    public void Stop()
    {
        SendPendingValue();
        engine.Stop();
    }

    /// <summary>What stands in the way, to show under the first line.</summary>
    public string? Problem => Failure ?? Status.Problem ?? LoginProblem;

    /// <summary>Whether the controls that need a mouse can be used.</summary>
    public bool MouseReady => Failure is null && Status.Connected;

    /// <summary>Whether the DPI steps are known, so their controls can be shown filled in.</summary>
    public bool DpiKnown => MouseReady && Status.Dpi.Count == Steps && Status.Step is >= 1 and <= Steps;

    /// <summary>
    /// The mode shown as chosen: the painted color, one of the mouse's own, or nothing while
    /// no mouse has said.
    /// </summary>
    public Lighting? Lighting => Settings.Custom ? Retroglow.Lighting.Custom : Status.Mode is { } mode ? Retroglow.Lighting.Of(mode) : null;

    public void Choose(Lighting lighting)
    {
        if (lighting.Mode is { } mode)
        {
            // One of the mouse's own modes takes the place of a painted color.
            Settings = Settings with { Custom = false };
            Status = Status with { Mode = mode };
            engine.SetMode(mode);
        }
        else
        {
            Settings = Settings with { Custom = true };
            engine.Apply(Settings);
        }
        Changed?.Invoke();
    }

    public Rgb Color
    {
        get => Settings.Color;
        set => Change(Settings with { Color = value });
    }

    public int Brightness
    {
        get => Settings.Brightness;
        set => Change(Settings with { Brightness = Math.Clamp(value, BrightnessMin, BrightnessMax) });
    }

    public Indicator Indicator
    {
        get => Settings.Indicator;
        set => Change(Settings with { Indicator = value });
    }

    public bool Helper
    {
        get => Settings.Helper;
        set
        {
            if (value == Settings.Helper)
            {
                return;
            }
            Change(Settings with { Helper = value });
            SetLoginItem(value);
        }
    }

    private void Change(Settings changed)
    {
        if (changed == Settings)
        {
            return;
        }
        Settings = changed;
        engine.Apply(Settings);
        Changed?.Invoke();
    }

    private void SetLoginItem(bool enabled) =>
        loginItem.SetEnabled(enabled, said =>
        {
            LoginProblem = said;
            Changed?.Invoke();
        });

    /// <summary>The step in use, counted from 1.</summary>
    public int Step
    {
        get => Status.Step ?? 1;
        set
        {
            if (!DpiKnown || value == Status.Step || value is < 1 or > Steps)
            {
                return;
            }
            SendPendingValue();
            Status = Status with { Step = value };
            engine.SetStep(value);
            Changed?.Invoke();
        }
    }

    /// <summary>The DPI of the step in use. Sent to the mouse once it has stayed put for a moment.</summary>
    public int StepValue
    {
        get => pendingValue ?? (DpiKnown ? Status.Dpi[Step - 1] : DpiMin);
        set
        {
            if (!DpiKnown)
            {
                return;
            }
            // The mouse takes hundreds.
            var rounded = Math.Clamp((value + 50) / 100 * 100, DpiMin, DpiMax);
            if (rounded == StepValue)
            {
                return;
            }
            pendingValue = rounded;
            Status = Status with { Dpi = With(Status.Dpi, Step - 1, rounded) };
            var mine = ++settling;
            _ = Task.Delay(SettleTime).ContinueWith(
                _ => post(() =>
                {
                    if (mine == settling)
                    {
                        SendPendingValue();
                    }
                }),
                TaskScheduler.Default);
            Changed?.Invoke();
        }
    }

    private void SendPendingValue()
    {
        settling++;
        if (pendingValue is not { } value || Status.Step is not { } step)
        {
            return;
        }
        pendingValue = null;
        engine.SetStepValue(step, value);
    }

    private static int[] With(IReadOnlyList<int> values, int index, int value)
    {
        var changed = values.ToArray();
        changed[index] = value;
        return changed;
    }

    private void Take(Message message)
    {
        switch (message)
        {
            case Message.OfSettings(var saved):
                Settings = saved;
                if (saved.Helper)
                {
                    // Registered again if it was lost, as after the app was moved or reinstalled.
                    SetLoginItem(true);
                }
                break;
            case Message.OfStatus(var status):
                // A value still settling is the user's until it is sent.
                if (pendingValue is { } pending && status.Step is { } step && step == Status.Step && step >= 1 && step <= status.Dpi.Count)
                {
                    status = status with { Dpi = With(status.Dpi, step - 1, pending) };
                }
                Status = status;
                break;
            case Message.Close:
                ShouldClose = true;
                break;
        }
        Changed?.Invoke();
    }

    private void Fail(string problem)
    {
        Failure = problem;
        Status = new Status();
        Changed?.Invoke();
    }
}
