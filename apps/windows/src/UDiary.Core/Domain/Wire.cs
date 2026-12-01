using System.Text.Json.Serialization;

namespace UDiary.Core.Domain;

public sealed class EntryWire
{
    [JsonPropertyName("schema")] public int Schema { get; set; } = 1;
    [JsonPropertyName("id")] public EntryId Id { get; set; }
    [JsonPropertyName("notebook_id")] public NotebookId NotebookId { get; set; }
    [JsonPropertyName("body")] public string Body { get; set; } = "";
    [JsonPropertyName("dated_at")] public DateTimeOffset DatedAt { get; set; }
    [JsonPropertyName("created_at")] public DateTimeOffset CreatedAt { get; set; }
    [JsonPropertyName("updated_at")] public DateTimeOffset UpdatedAt { get; set; }
    [JsonPropertyName("deleted_at")] public DateTimeOffset? DeletedAt { get; set; }
    [JsonPropertyName("tag_ids")] public List<TagId> TagIds { get; set; } = new();
    [JsonPropertyName("rev")] public int Rev { get; set; }
    [JsonPropertyName("device_id")] public string DeviceId { get; set; } = "";
    [JsonPropertyName("attachments")] public List<Attachment> Attachments { get; set; } = new();

    public static EntryWire From(DiaryEntry entry) => new()
    {
        Id = entry.Id,
        NotebookId = entry.NotebookId,
        Body = entry.Body,
        DatedAt = entry.DatedAt,
        CreatedAt = entry.CreatedAt,
        UpdatedAt = entry.UpdatedAt,
        DeletedAt = entry.DeletedAt,
        TagIds = new List<TagId>(entry.TagIds),
        Rev = entry.Rev,
        DeviceId = entry.DeviceId ?? "",
        Attachments = new List<Attachment>(entry.Attachments),
    };

    public DiaryEntry ToEntry() => new()
    {
        Id = Id,
        NotebookId = NotebookId,
        Body = Body,
        DatedAt = DatedAt,
        CreatedAt = CreatedAt,
        UpdatedAt = UpdatedAt,
        DeletedAt = DeletedAt,
        TagIds = new List<TagId>(TagIds),
        Rev = Rev,
        DeviceId = string.IsNullOrEmpty(DeviceId) ? null : DeviceId,
        Attachments = new List<Attachment>(Attachments),
    };
}

public sealed class NotebookWire
{
    [JsonPropertyName("id")] public NotebookId Id { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("created_at")] public DateTimeOffset CreatedAt { get; set; }
    [JsonPropertyName("updated_at")] public DateTimeOffset UpdatedAt { get; set; }
    [JsonPropertyName("sort_index")] public int SortIndex { get; set; }
    [JsonPropertyName("deleted_at")] public DateTimeOffset? DeletedAt { get; set; }

    public static NotebookWire From(Notebook notebook) => new()
    {
        Id = notebook.Id,
        Name = notebook.Name,
        CreatedAt = notebook.CreatedAt,
        UpdatedAt = notebook.UpdatedAt,
        SortIndex = notebook.SortIndex,
        DeletedAt = notebook.DeletedAt,
    };

    public Notebook ToNotebook() => new()
    {
        Id = Id,
        Name = Name,
        CreatedAt = CreatedAt,
        UpdatedAt = UpdatedAt,
        SortIndex = SortIndex,
        DeletedAt = DeletedAt,
    };
}

public sealed class TagWire
{
    [JsonPropertyName("id")] public TagId Id { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("created_at")] public DateTimeOffset CreatedAt { get; set; }
    [JsonPropertyName("updated_at")] public DateTimeOffset UpdatedAt { get; set; }
    [JsonPropertyName("deleted_at")] public DateTimeOffset? DeletedAt { get; set; }

    public static TagWire From(Tag tag) => new()
    {
        Id = tag.Id,
        Name = tag.Name,
        CreatedAt = tag.CreatedAt,
        UpdatedAt = tag.UpdatedAt,
        DeletedAt = tag.DeletedAt,
    };

    public Tag ToTag() => new()
    {
        Id = Id,
        Name = Name,
        CreatedAt = CreatedAt,
        UpdatedAt = UpdatedAt,
        DeletedAt = DeletedAt,
    };
}

public sealed class NotebooksWire
{
    [JsonPropertyName("schema")] public int Schema { get; set; } = 1;
    [JsonPropertyName("rev")] public int Rev { get; set; }
    [JsonPropertyName("device_id")] public string DeviceId { get; set; } = "";
    [JsonPropertyName("notebooks")] public List<NotebookWire> Notebooks { get; set; } = new();
}

public sealed class TagsWire
{
    [JsonPropertyName("schema")] public int Schema { get; set; } = 1;
    [JsonPropertyName("rev")] public int Rev { get; set; }
    [JsonPropertyName("device_id")] public string DeviceId { get; set; } = "";
    [JsonPropertyName("tags")] public List<TagWire> Tags { get; set; } = new();
}

public sealed class IndexEntry
{
    [JsonPropertyName("id")] public EntryId Id { get; set; }
    [JsonPropertyName("rev")] public int Rev { get; set; }
    [JsonPropertyName("updated_at")] public DateTimeOffset UpdatedAt { get; set; }
    [JsonPropertyName("deleted")] public bool Deleted { get; set; }
}

public sealed class RemoteIndex
{
    [JsonPropertyName("schema")] public int Schema { get; set; } = 1;
    [JsonPropertyName("library_id")] public string LibraryId { get; set; } = "";
    [JsonPropertyName("generated_at")] public DateTimeOffset GeneratedAt { get; set; } = DateTimeOffset.UtcNow;
    [JsonPropertyName("device_id")] public string DeviceId { get; set; } = "";
    [JsonPropertyName("notebooks_rev")] public int NotebooksRev { get; set; }
    [JsonPropertyName("tags_rev")] public int TagsRev { get; set; }
    [JsonPropertyName("entries")] public List<IndexEntry> Entries { get; set; } = new();

    public Dictionary<EntryId, IndexEntry> EntryIndex() => Entries.ToDictionary(item => item.Id);
}

public sealed class RemoteManifest
{
    [JsonPropertyName("schema")] public int Schema { get; set; } = 1;
    [JsonPropertyName("library_id")] public string LibraryId { get; set; } = "";
    [JsonPropertyName("created_at")] public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    [JsonPropertyName("app")] public string App { get; set; } = "UDiary";
}
