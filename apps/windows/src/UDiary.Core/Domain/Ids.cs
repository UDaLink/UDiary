using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace UDiary.Core.Domain;

public readonly record struct EntryId(Guid Value)
{
    public static EntryId New() => new(Guid.NewGuid());

    public static EntryId Parse(string raw) =>
        Guid.TryParseExact(raw, "D", out var value)
            ? new EntryId(value)
            : throw new FormatException($"Invalid entry id: {raw}");

    public static bool TryParse(string? raw, out EntryId id)
    {
        if (Guid.TryParseExact(raw, "D", out var value))
        {
            id = new EntryId(value);
            return true;
        }
        id = default;
        return false;
    }

    public string Shard => ToString()[..2];

    public override string ToString() => Value.ToString("D").ToLowerInvariant();
}

public readonly record struct NotebookId(Guid Value)
{
    public static NotebookId New() => new(Guid.NewGuid());

    public static NotebookId Parse(string raw) =>
        Guid.TryParseExact(raw, "D", out var value)
            ? new NotebookId(value)
            : throw new FormatException($"Invalid notebook id: {raw}");

    public static bool TryParse(string? raw, out NotebookId id)
    {
        if (Guid.TryParseExact(raw, "D", out var value))
        {
            id = new NotebookId(value);
            return true;
        }
        id = default;
        return false;
    }

    public override string ToString() => Value.ToString("D").ToLowerInvariant();
}

public readonly record struct TagId(Guid Value)
{
    public static TagId New() => new(Guid.NewGuid());

    public static TagId Parse(string raw) =>
        Guid.TryParseExact(raw, "D", out var value)
            ? new TagId(value)
            : throw new FormatException($"Invalid tag id: {raw}");

    public static bool TryParse(string? raw, out TagId id)
    {
        if (Guid.TryParseExact(raw, "D", out var value))
        {
            id = new TagId(value);
            return true;
        }
        id = default;
        return false;
    }

    public override string ToString() => Value.ToString("D").ToLowerInvariant();
}

public sealed class EntryIdJsonConverter : JsonConverter<EntryId>
{
    public override EntryId Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options) =>
        EntryId.Parse(reader.GetString() ?? throw new JsonException("entry id is missing"));

    public override void Write(Utf8JsonWriter writer, EntryId value, JsonSerializerOptions options) =>
        writer.WriteStringValue(value.ToString());
}

public sealed class NotebookIdJsonConverter : JsonConverter<NotebookId>
{
    public override NotebookId Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options) =>
        NotebookId.Parse(reader.GetString() ?? throw new JsonException("notebook id is missing"));

    public override void Write(Utf8JsonWriter writer, NotebookId value, JsonSerializerOptions options) =>
        writer.WriteStringValue(value.ToString());
}

public sealed class TagIdJsonConverter : JsonConverter<TagId>
{
    public override TagId Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options) =>
        TagId.Parse(reader.GetString() ?? throw new JsonException("tag id is missing"));

    public override void Write(Utf8JsonWriter writer, TagId value, JsonSerializerOptions options) =>
        writer.WriteStringValue(value.ToString());
}
