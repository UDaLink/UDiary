using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace UDiary.Windows;

public partial class App : Application
{
    private Window? _window;

    public static DispatcherQueue Dispatcher { get; private set; } = null!;
    public static MainWindow? MainWindowInstance { get; set; }

    public App()
    {
        InitializeComponent();
        Dispatcher = DispatcherQueue.GetForCurrentThread();
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        _window = new MainWindow();
        _window.Activate();
    }
}
