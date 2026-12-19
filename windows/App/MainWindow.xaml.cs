using System.Globalization;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;

namespace Retroglow.App;

/// <summary>
/// Retroglow's one window. It draws <see cref="WindowModel"/> and passes on what is done to
/// its controls; what any of that means for the mouse is the model's and the engine's.
/// </summary>
public sealed partial class MainWindow : Window
{
    private readonly WindowModel model;

    /// <summary>
    /// Set while the controls are being filled in, so that isn't taken for the user's doing.
    /// It starts set: a slider reports the value its range gives it while the window is still
    /// being put together, before there is a model to tell.
    /// </summary>
    private bool showing = true;

    public MainWindow()
    {
        InitializeComponent();

        void Post(Action action) => DispatcherQueue.TryEnqueue(() => action());
        var packaged = Packaging.IsPackaged;
        // In a package from the Store, Windows starts the helper at sign-in and the app asks it to.
        var environment = packaged ? new Dictionary<string, string> { ["RETROGLOW_LOGIN"] = "window" } : null;
        var engine = new Engine(Engine.Bundled, Post, environment: environment);
        model = new WindowModel(engine, packaged ? new StartupTaskLoginItem(Post) : new EngineLoginItem(), Post);

        foreach (var lighting in Lighting.All)
        {
            var button = new RadioButton { Content = lighting.Name, Tag = lighting };
            ToolTipService.SetToolTip(button, lighting.Hint);
            LightingButtons.Items.Add(button);
        }
        foreach (var named in NamedColor.All)
        {
            ColorBox.Items.Add(ColorItem(named.Name, named.Color));
        }
        foreach (var indicator in Enum.GetValues<Indicator>())
        {
            IndicatorBox.Items.Add(new ComboBoxItem { Content = indicator.Name(), Tag = indicator });
        }
        for (var step = 1; step <= WindowModel.Steps; step++)
        {
            StepButtons.Items.Add(new RadioButton { Content = "–", Tag = step, MinWidth = 0 });
        }

        if (AppWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.IsResizable = false;
            presenter.IsMaximizable = false;
        }
        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "Retroglow.ico"));
        Root.Loaded += (_, _) => Fit();
        Root.SizeChanged += (_, _) => Fit();
        Closed += (_, _) => model.Stop();

        model.Changed += Show;
        Show();
        model.Start();
    }

    /// <summary>Makes the window the size of what is in it.</summary>
    private void Fit()
    {
        var scale = Root.XamlRoot?.RasterizationScale ?? 1;
        var size = new SizeInt32((int)Math.Ceiling(Root.ActualWidth * scale), (int)Math.Ceiling(Root.ActualHeight * scale));
        if (size.Width > 0 && size.Height > 0 && size != AppWindow.ClientSize)
        {
            AppWindow.ResizeClient(size);
        }
    }

    /// <summary>A color with its name beside it: the name is what tells it from the others.</summary>
    private static ComboBoxItem ColorItem(string name, Rgb color)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        row.Children.Add(new Border
        {
            Width = 16,
            Height = 16,
            CornerRadius = new CornerRadius(3),
            BorderThickness = new Thickness(1),
            // A mid gray edge, so a swatch shows against a light or a dark list alike.
            BorderBrush = new SolidColorBrush(Colors.Gray),
            Background = new SolidColorBrush(ColorHelper.FromArgb(0xFF, color.Red, color.Green, color.Blue)),
            VerticalAlignment = VerticalAlignment.Center,
        });
        row.Children.Add(new TextBlock { Text = name, VerticalAlignment = VerticalAlignment.Center });
        return new ComboBoxItem { Content = row, Tag = color };
    }

    /// <summary>Fills in every control from the model.</summary>
    private void Show()
    {
        if (model.ShouldClose)
        {
            Close();
            return;
        }
        showing = true;
        try
        {
            var status = model.Status;
            ConnectionDot.Text = model.MouseReady ? "●" : "○";
            ConnectionText.Text = model.MouseReady ? "Mouse connected" : "No mouse connected";
            FirmwareText.Text = model.MouseReady && status.Firmware is { } firmware ? $"Firmware {firmware}" : "";
            ProblemBar.Message = model.Problem ?? "";
            ProblemBar.IsOpen = model.Problem is not null;

            var chosen = model.Lighting;
            foreach (var button in LightingButtons.Items.OfType<RadioButton>())
            {
                var lighting = (Lighting)button.Tag;
                // A painted color can be chosen with no mouse there: it is put on when one is.
                button.IsEnabled = lighting.IsCustom ? model.Failure is null : model.MouseReady;
            }
            LightingButtons.SelectedIndex = chosen is { } one ? IndexOf(Lighting.All, one) : -1;

            var custom = model.Settings.Custom && model.Failure is null;
            foreach (var control in new Control[] { ColorBox, OtherColorButton, BrightnessSlider, IndicatorBox, HelperBox })
            {
                control.IsEnabled = custom;
            }
            foreach (var label in new[] { ColorLabel, BrightnessLabel, BrightnessText, IndicatorLabel })
            {
                label.Opacity = custom ? 1 : 0.5;
            }
            ShowColor(model.Color);
            BrightnessSlider.Value = model.Brightness;
            BrightnessText.Text = $"{model.Brightness}%";
            IndicatorBox.SelectedIndex = (int)model.Indicator;
            HelperBox.IsChecked = model.Helper;

            var known = model.DpiKnown;
            StepButtons.IsEnabled = known;
            for (var index = 0; index < StepButtons.Items.Count; index++)
            {
                ((RadioButton)StepButtons.Items[index]).Content = known ? status.Dpi[index].ToString(CultureInfo.InvariantCulture) : "–";
            }
            StepButtons.SelectedIndex = known ? model.Step - 1 : -1;
            StepValueLabel.Text = known ? $"DPI of step {model.Step}" : "DPI of the step";
            StepValueLabel.Opacity = known ? 1 : 0.5;
            StepValueBox.IsEnabled = known;
            StepValueBox.Value = model.StepValue;
        }
        finally
        {
            showing = false;
        }
    }

    /// <summary>
    /// Selects the color in the list by its name. One that has no name gets an entry of its
    /// own at the end, called by its number.
    /// </summary>
    private void ShowColor(Rgb color)
    {
        var named = NamedColor.All.Count;
        while (ColorBox.Items.Count > named)
        {
            ColorBox.Items.RemoveAt(named);
        }
        for (var index = 0; index < named; index++)
        {
            if (NamedColor.All[index].Color == color)
            {
                ColorBox.SelectedIndex = index;
                return;
            }
        }
        ColorBox.Items.Add(ColorItem($"#{color.Hex}", color));
        ColorBox.SelectedIndex = named;
    }

    private static int IndexOf(IReadOnlyList<Lighting> all, Lighting one)
    {
        for (var index = 0; index < all.Count; index++)
        {
            if (all[index] == one)
            {
                return index;
            }
        }
        return -1;
    }

    private void LightingChosen(object sender, SelectionChangedEventArgs e)
    {
        if (!showing && LightingButtons.SelectedItem is RadioButton { Tag: Lighting lighting })
        {
            model.Choose(lighting);
        }
    }

    private void ColorChosen(object sender, SelectionChangedEventArgs e)
    {
        if (!showing && ColorBox.SelectedItem is ComboBoxItem { Tag: Rgb color })
        {
            model.Color = color;
        }
    }

    private void PickerOpening(object? sender, object e)
    {
        showing = true;
        Picker.Color = ColorHelper.FromArgb(0xFF, model.Color.Red, model.Color.Green, model.Color.Blue);
        showing = false;
    }

    private void ColorPicked(ColorPicker sender, ColorChangedEventArgs e)
    {
        if (!showing)
        {
            model.Color = new Rgb(e.NewColor.R, e.NewColor.G, e.NewColor.B);
        }
    }

    private void BrightnessChanged(object sender, RangeBaseValueChangedEventArgs e)
    {
        if (!showing)
        {
            model.Brightness = (int)Math.Round(e.NewValue);
        }
    }

    private void IndicatorChosen(object sender, SelectionChangedEventArgs e)
    {
        if (!showing && IndicatorBox.SelectedItem is ComboBoxItem { Tag: Indicator indicator })
        {
            model.Indicator = indicator;
        }
    }

    private void HelperClicked(object sender, RoutedEventArgs e)
    {
        if (!showing)
        {
            model.Helper = HelperBox.IsChecked == true;
        }
    }

    private void StepChosen(object sender, SelectionChangedEventArgs e)
    {
        if (!showing && StepButtons.SelectedItem is RadioButton { Tag: int step })
        {
            model.Step = step;
        }
    }

    private void StepValueChanged(NumberBox sender, NumberBoxValueChangedEventArgs e)
    {
        if (showing)
        {
            return;
        }
        if (double.IsNaN(e.NewValue))
        {
            // Emptied: put back what the step has.
            Show();
            return;
        }
        model.StepValue = (int)Math.Round(e.NewValue);
        // The model rounds to the hundred the mouse takes; show what it made of it.
        Show();
    }
}
