using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using UDiary.Core.Domain;
using UDiary.Core.Storage;
using Windows.System;

namespace UDiary.Windows;

public sealed partial class EditorView : UserControl
{
    private readonly AppModel _model;
    private readonly DispatcherTimer _saveTimer;
    private readonly HashSet<TagId> _tagIds = new();
    private DiaryEntry? _entry;
    private NotebookId? _notebookId;
    private DateTimeOffset _datedAt = DateTimeOffset.Now;
    private bool _loading;
    private bool _saving;

    public EditorView(AppModel model)
    {
        InitializeComponent();
        _model = model;
        NotebookBox.ItemsSource = _model.Notebooks;
        _saveTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(550) };
        _saveTimer.Tick += (_, _) => SaveNow();
        LoadEntry(null);
    }

    public void LoadEntry(DiaryEntry? entry)
    {
        if (entry is null)
        {
            _saveTimer.Stop();
            _entry = null;
            EditorRoot.Visibility = Visibility.Collapsed;
            EmptyState.Visibility = Visibility.Visible;
            return;
        }

        if (_entry?.Id == entry.Id) return;

        _saveTimer.Stop();
        _entry = entry;
        _loading = true;
        try
        {
            _tagIds.Clear();
            foreach (var id in entry.TagIds) _tagIds.Add(id);
            _notebookId = entry.NotebookId;
            _datedAt = entry.DatedAt.ToLocalTime();
            BodyBox.Text = _model.Draft(entry.Id) ?? entry.Body;
            NotebookBox.SelectedItem = _model.Notebooks.FirstOrDefault(
                item => item.Notebook.Id == entry.NotebookId);
            DatePicker.Date = new DateTimeOffset(_datedAt.Date, _datedAt.Offset);
            TimePicker.Time = _datedAt.TimeOfDay;
            RefreshTagChips();
            UpdateDateText();
            UpdateWordCount();
            UpdatePlaceholder();
            SetSaved(true);
        }
        finally
        {
            _loading = false;
        }

        EmptyState.Visibility = Visibility.Collapsed;
        EditorRoot.Visibility = Visibility.Visible;
        BodyBox.Focus(FocusState.Programmatic);
        BodyBox.SelectionStart = BodyBox.Text.Length;
    }

    public void FlushPendingSave()
    {
        _saveTimer.Stop();
        if (_entry is null || _loading) return;
        SaveNow();
    }

    private void BodyBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (_loading || _entry is null) return;
        UpdateWordCount();
        UpdatePlaceholder();
        _model.SaveDraft(_entry.Id, BodyBox.Text);
        SetSaved(false);
        _saveTimer.Stop();
        _saveTimer.Start();
    }

    private void SaveNow()
    {
        _saveTimer.Stop();
        if (_saving || _loading || _entry is null || _notebookId is null) return;
        var current = _model.Store.Entry(_entry.Id);
        if (current is null) return;

        _saving = true;
        try
        {
            var updated = _model.SaveEntry(
                _entry.Id,
                BodyBox.Text,
                _notebookId.Value,
                _datedAt,
                _tagIds.ToArray());
            _model.ClearDraft(_entry.Id);
            if (updated is not null) _entry = updated;
            SetSaved(true);
        }
        finally
        {
            _saving = false;
        }
    }

    private void NotebookBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_loading || _entry is null) return;
        if (NotebookBox.SelectedItem is not NotebookSummary summary) return;
        _notebookId = summary.Notebook.Id;
        SaveNow();
    }

    private void DatePicker_DateChanged(CalendarDatePicker sender, CalendarDatePickerDateChangedEventArgs args)
    {
        if (_loading || _entry is null || args.NewDate is not { } date) return;
        _datedAt = new DateTimeOffset(date.Date + _datedAt.TimeOfDay, _datedAt.Offset);
        UpdateDateText();
        SaveNow();
    }

    private void TimePicker_TimeChanged(object sender, TimePickerValueChangedEventArgs e)
    {
        if (_loading || _entry is null) return;
        _datedAt = new DateTimeOffset(_datedAt.Date + TimePicker.Time, _datedAt.Offset);
        UpdateDateText();
        SaveNow();
    }

    private void CloseDateFlyout_Click(object sender, RoutedEventArgs e) => DateButton.Flyout?.Hide();

    private void UpdateDateText()
    {
        DateText.Text = _datedAt.ToString("yyyy年M月d日 HH:mm");
    }

    private void UpdateWordCount()
    {
        WordCountText.Text = $"{WordCount.Count(BodyBox.Text)} 字";
    }

    private void UpdatePlaceholder()
    {
        BodyPlaceholder.Visibility = string.IsNullOrEmpty(BodyBox.Text)
            ? Visibility.Visible
            : Visibility.Collapsed;
    }

    private void SetSaved(bool saved)
    {
        SaveDot.Fill = saved
            ? (Brush)Application.Current.Resources["AccentBrush"]
            : (Brush)Application.Current.Resources["FaintInkBrush"];
        SaveStateText.Text = saved ? "已保存" : "保存中…";
    }

    private void RefreshTagChips()
    {
        TagChips.Children.Clear();
        foreach (var id in _tagIds)
        {
            var tag = _model.Tags.FirstOrDefault(item => item.Id == id);
            if (tag is null) continue;
            var button = new Button
            {
                Content = $"#{tag.Name}",
                Tag = id,
                FontSize = 11,
                Padding = new Thickness(8, 3, 8, 3),
                Background = (Brush)Application.Current.Resources["AccentSoftBrush"],
                Foreground = (Brush)Application.Current.Resources["AccentBrush"],
                BorderThickness = new Thickness(0),
                CornerRadius = new CornerRadius(10),
            };
            button.Click += (_, _) =>
            {
                if (_tagIds.Remove(id))
                {
                    RefreshTagChips();
                    SaveNow();
                }
            };
            TagChips.Children.Add(button);
        }
        TagChipsScroller.Visibility = TagChips.Children.Count > 0
            ? Visibility.Visible
            : Visibility.Collapsed;
    }

    private void TagFlyout_Opened(object? sender, object e)
    {
        RefreshTagPicker();
    }

    private void RefreshTagPicker()
    {
        TagPickerPanel.Children.Clear();
        foreach (var tag in _model.Tags)
        {
            var toggle = new ToggleButton
            {
                Content = "#" + tag.Name,
                Tag = tag.Id,
                IsChecked = _tagIds.Contains(tag.Id),
                HorizontalAlignment = HorizontalAlignment.Stretch,
                HorizontalContentAlignment = HorizontalAlignment.Left,
                Padding = new Thickness(8, 5, 8, 5),
                BorderThickness = new Thickness(0),
                FontSize = 12,
            };
            toggle.Click += (_, _) =>
            {
                if (toggle.IsChecked == true) _tagIds.Add(tag.Id);
                else _tagIds.Remove(tag.Id);
                RefreshTagChips();
                SaveNow();
            };
            TagPickerPanel.Children.Add(toggle);
        }
        if (_model.Tags.Count == 0)
        {
            TagPickerPanel.Children.Add(new TextBlock
            {
                Text = "还没有标签。",
                FontSize = 12,
                Foreground = (Brush)Application.Current.Resources["FaintInkBrush"],
                Margin = new Thickness(2, 6, 2, 6),
            });
        }
    }

    private void AddTag_Click(object sender, RoutedEventArgs e) => AddTag();

    private void NewTagBox_KeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key == VirtualKey.Enter) AddTag();
    }

    private void AddTag()
    {
        var tag = _model.EnsureTag(NewTagBox.Text);
        if (tag is null) return;
        _tagIds.Add(tag.Id);
        NewTagBox.Text = "";
        RefreshTagPicker();
        RefreshTagChips();
        SaveNow();
    }

    private void CloseTagFlyout_Click(object sender, RoutedEventArgs e) => TagFlyout.Hide();

    private async void DeleteEntry_Click(object sender, RoutedEventArgs e)
    {
        if (_entry is null) return;
        var dialog = new ContentDialog
        {
            Title = "删除这篇日记？",
            Content = "日记会移到「最近删除」，30 天内可以恢复。",
            PrimaryButtonText = "移到回收站",
            CloseButtonText = "取消",
            DefaultButton = ContentDialogButton.Close,
            XamlRoot = XamlRoot,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        var id = _entry.Id;
        _entry = null;
        _model.DeleteEntry(id);
    }
}
