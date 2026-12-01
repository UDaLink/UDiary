using System.ComponentModel;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Windows.Graphics;
using WinRT.Interop;

namespace UDiary.Windows;

public sealed partial class MainWindow : Window
{
    private readonly AppModel _model;

    public MainWindow()
    {
        InitializeComponent();
        App.MainWindowInstance = this;
        Title = "予记";
        _model = new AppModel();
        _model.PropertyChanged += ModelOnPropertyChanged;

        var handle = WindowNative.GetWindowHandle(this);
        var windowId = Microsoft.UI.Win32Interop.GetWindowIdFromWindow(handle);
        var appWindow = AppWindow.GetFromWindowId(windowId);
        appWindow.Title = "予记";
        appWindow.Resize(new SizeInt32(1280, 820));

        ShowLaunchState();
        Closed += (_, _) => _model.Dispose();
    }

    private void ModelOnPropertyChanged(object? sender, PropertyChangedEventArgs args)
    {
        if (args.PropertyName is nameof(AppModel.LaunchState)) ShowLaunchState();
    }

    private void ShowLaunchState()
    {
        RootContent.Content = _model.LaunchState switch
        {
            LaunchPhase.Setup => new OnboardingView(_model),
            LaunchPhase.Locked => new UnlockView(_model),
            _ => new ShellView(_model),
        };
    }
}
