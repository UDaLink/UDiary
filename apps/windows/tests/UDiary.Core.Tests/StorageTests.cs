using UDiary.Core.Domain;
using UDiary.Core.Storage;

namespace UDiary.Core.Tests;

public sealed class StorageTests : IDisposable
{
    private readonly string _directory = Path.Combine(Path.GetTempPath(), "udiary-tests-" + Guid.NewGuid().ToString("N"));
    private readonly DiaryStore _store;

    public StorageTests()
    {
        Directory.CreateDirectory(_directory);
        _store = DiaryStore.Open(Path.Combine(_directory, "udiary.sqlite"));
    }

    [Fact]
    public void CreatesNotebookAndEntryAndFindsThem()
    {
        var notebooks = _store.Notebooks();
        Assert.Single(notebooks);
        Assert.Equal("我的日记", notebooks[0].Notebook.Name);

        var entry = _store.CreateEntry(notebooks[0].Notebook.Id, "今天开始用予记。\n\n第一行是标题。");
        Assert.NotEqual(default, entry.Id);

        var loaded = _store.Entry(entry.Id);
        Assert.NotNull(loaded);
        Assert.Equal(entry.Body, loaded!.Body);
        Assert.Single(_store.Entries(notebooks[0].Notebook.Id));
    }

    [Fact]
    public void SearchesChineseSubstringsAndTags()
    {
        var notebook = _store.Notebooks()[0].Notebook;
        var tag = _store.EnsureTag("旅行");
        Assert.NotNull(tag);
        var entry = _store.CreateEntry(notebook.Id, "重庆的雨下了一整天。", tagIds: new[] { tag!.Id });

        var byBody = _store.Search("重庆");
        Assert.Contains(byBody, item => item.Id == entry.Id);

        var byTag = _store.Search("旅行");
        Assert.Contains(byTag, item => item.Id == entry.Id);
    }

    [Fact]
    public void TrashRestoreAndConflict()
    {
        var notebook = _store.Notebooks()[0].Notebook;
        var entry = _store.CreateEntry(notebook.Id, "可恢复");
        _store.DeleteEntry(entry.Id);

        Assert.Empty(_store.Entries(notebook.Id));
        Assert.Single(_store.DeletedEntries());

        _store.RestoreEntry(entry.Id);
        Assert.Single(_store.Entries(notebook.Id));

        var local = EntryWire.From(_store.Entry(entry.Id)!);
        var remote = EntryWire.From(_store.Entry(entry.Id)!);
        remote.Body = "云端版本";
        remote.UpdatedAt = remote.UpdatedAt.AddMinutes(1);
        _store.RecordConflict(local, remote, ConflictSide.Remote);

        var conflict = Assert.Single(_store.OpenConflicts());
        _store.ResolveConflict(conflict.Id, ConflictSide.Remote);
        Assert.Empty(_store.OpenConflicts());
        Assert.Equal("云端版本", _store.Entry(entry.Id)!.Body);
    }

    public void Dispose()
    {
        _store.Dispose();
        try { Directory.Delete(_directory, recursive: true); } catch { }
    }
}
