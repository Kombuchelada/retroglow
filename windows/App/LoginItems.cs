using System.Runtime.InteropServices;
using Windows.ApplicationModel;

namespace Retroglow.App;

internal static class Packaging
{
    private const int NoPackage = 15700;

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern int GetCurrentPackageFullName(ref uint length, nint name);

    /// <summary>Whether this is the app installed as a package, as from the Microsoft Store.</summary>
    public static bool IsPackaged
    {
        get
        {
            uint length = 0;
            return GetCurrentPackageFullName(ref length, 0) != NoPackage;
        }
    }
}

/// <summary>
/// Outside a package the engine sets Windows to start the helper itself, when it is told the
/// setting, and says so in its status if it can't. Nothing is left for the window to do.
/// </summary>
internal sealed class EngineLoginItem : ILoginItem
{
    public void SetEnabled(bool enabled, Action<string?> said) => said(null);
}

/// <summary>
/// In a package, the helper is a startup task the package declares (Package.appxmanifest),
/// which the app turns on and off. It shows under Settings > Apps > Startup, where the user
/// can turn it off, and then only the user can turn it on again.
/// </summary>
internal sealed class StartupTaskLoginItem(Action<Action> post) : ILoginItem
{
    public const string TaskId = "RetroglowHelper";

    public async void SetEnabled(bool enabled, Action<string?> said)
    {
        string? words;
        try
        {
            var task = await StartupTask.GetAsync(TaskId);
            if (enabled)
            {
                words = await task.RequestEnableAsync() switch
                {
                    StartupTaskState.DisabledByUser =>
                        "To keep the color after a restart, turn Retroglow on under Settings > Apps > Startup.",
                    StartupTaskState.DisabledByPolicy => "This PC's administrator doesn't let Retroglow start at sign-in.",
                    _ => null,
                };
            }
            else
            {
                task.Disable();
                words = null;
            }
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or ArgumentException)
        {
            var what = enabled ? "set Retroglow to start at sign-in" : "stop Retroglow from starting at sign-in";
            words = $"Could not {what}: {error.Message}";
        }
        post(() => said(words));
    }
}
