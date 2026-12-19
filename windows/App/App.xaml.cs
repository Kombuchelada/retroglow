using Microsoft.UI.Xaml;

namespace Retroglow.App;

public partial class App : Application
{
    private Window? window;

    public App()
    {
        InitializeComponent();
        UnhandledException += (_, failure) => Record(failure.Exception);
    }

    /// <summary>
    /// Where what ended the app is written, for a bug report: the app has no console, and
    /// Windows' own record of a crash names only the module it happened in.
    /// </summary>
    public static string CrashLog => Path.Combine(Path.GetTempPath(), "retroglow-crash.log");

    private static void Record(Exception failure)
    {
        try
        {
            File.WriteAllText(CrashLog, $"{DateTime.Now:O}\n{failure}\n");
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            // Nowhere to write it. The app ends either way.
        }
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        window = new MainWindow();
        window.Activate();
    }
}
