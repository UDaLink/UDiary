using System.Text;

namespace UDiary.Core.Domain;

public sealed class Attachment
{
    public string Id { get; set; } = "";
    public string Kind { get; set; } = "";
    public string FileName { get; set; } = "";
    public int ByteSize { get; set; }
    public string Sha256 { get; set; } = "";
}

public sealed class Notebook
{
    public NotebookId Id { get; set; } = NotebookId.New();
    public string Name { get; set; } = "";
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset UpdatedAt { get; set; } = DateTimeOffset.UtcNow;
    public int SortIndex { get; set; }
    public DateTimeOffset? DeletedAt { get; set; }
    public int Rev { get; set; }
}

public sealed class Tag
{
    public TagId Id { get; set; } = TagId.New();
    public string Name { get; set; } = "";
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset UpdatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? DeletedAt { get; set; }
    public int Rev { get; set; }
}

public sealed class DiaryEntry
{
    public EntryId Id { get; set; } = EntryId.New();
    public NotebookId NotebookId { get; set; }
    public string Body { get; set; } = "";
    public DateTimeOffset DatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset UpdatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? DeletedAt { get; set; }
    public List<TagId> TagIds { get; set; } = new();
    public int Rev { get; set; }
    public string? DeviceId { get; set; }
    public List<Attachment> Attachments { get; set; } = new();

    public bool IsDeleted => DeletedAt is not null;
}

public static class EntryFormatting
{
    public static string Excerpt(string body, int limit = 140)
    {
        var firstLine = body
            .Split('\n', '\r')
            .FirstOrDefault(line => !string.IsNullOrWhiteSpace(line)) ?? "";
        var collapsed = string.Join(" ", firstLine.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        if (collapsed.Length <= limit) return collapsed;
        return string.Concat(collapsed.AsSpan(0, limit), "…");
    }
}

public static class WordCount
{
    public static int Count(string text)
    {
        var total = 0;
        var inLatinWord = false;
        foreach (var rune in text.EnumerateRunes())
        {
            if (IsCjk(rune.Value))
            {
                total++;
                inLatinWord = false;
            }
            else if (Rune.IsLetterOrDigit(rune))
            {
                if (!inLatinWord)
                {
                    total++;
                    inLatinWord = true;
                }
            }
            else
            {
                inLatinWord = false;
            }
        }
        return total;
    }

    private static bool IsCjk(int value) =>
        value is >= 0x3040 and <= 0x30FF
            or >= 0x3400 and <= 0x4DBF
            or >= 0x4E00 and <= 0x9FFF
            or >= 0xAC00 and <= 0xD7AF
            or >= 0xF900 and <= 0xFAFF;
}
