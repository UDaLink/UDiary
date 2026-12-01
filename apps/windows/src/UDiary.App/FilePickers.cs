using Windows.Storage;
using Windows.Storage.Pickers;
using WinRT.Interop;

namespace UDiary.Windows;

public static class FilePickers
{
    public static async Task<StorageFile?> PickBackupAsync()
    {
        var picker = new FileOpenPicker
        {
            SuggestedStartLocation = PickerLocationId.DocumentsLibrary,
        };
        picker.FileTypeFilter.Add(".udiary");
        Initialize(picker);
        return await picker.PickSingleFileAsync();
    }

    public static async Task<StorageFile?> PickBackupDestinationAsync(string suggestedName)
    {
        var picker = new FileSavePicker
        {
            SuggestedStartLocation = PickerLocationId.DocumentsLibrary,
            SuggestedFileName = suggestedName,
        };
        picker.FileTypeChoices.Add("予记加密备份", new List<string> { ".udiary" });
        Initialize(picker);
        return await picker.PickSaveFileAsync();
    }

    private static void Initialize(object picker)
    {
        var window = App.MainWindowInstance
                     ?? throw new InvalidOperationException("The main window is not ready.");
        InitializeWithWindow.Initialize(picker, WindowNative.GetWindowHandle(window));
    }
}
