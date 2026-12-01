using System.Globalization;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using UDiary.Core.Domain;

namespace UDiary.Core.Json;

public static class UDiaryJson
{
    public static JsonSerializerOptions Options { get; } = CreateOptions();

    private static JsonSerializerOptions CreateOptions()
    {
        var options = new JsonSerializerOptions
        {
            PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower,
            DictionaryKeyPolicy = JsonNamingPolicy.SnakeCaseLower,
            PropertyNameCaseInsensitive = true,
            ReadCommentHandling = JsonCommentHandling.Skip,
            AllowTrailingCommas = true,
            Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
            DefaultIgnoreCondition = JsonIgnoreCondition.Never,
        };
        options.Converters.Add(new DateTimeOffsetJsonConverter());
        options.Converters.Add(new EntryIdJsonConverter());
        options.Converters.Add(new NotebookIdJsonConverter());
        options.Converters.Add(new TagIdJsonConverter());
        return options;
    }

    public static byte[] SerializeToUtf8Bytes<T>(T value, bool pretty = false)
    {
        var node = JsonSerializer.SerializeToNode(value, Options)
                   ?? throw new JsonException("value serialized to null");
        var sorted = Sort(node);
        var writeOptions = new JsonSerializerOptions
        {
            WriteIndented = pretty,
            Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        };
        return JsonSerializer.SerializeToUtf8Bytes(sorted, writeOptions);
    }

    public static string Serialize<T>(T value, bool pretty = false) =>
        System.Text.Encoding.UTF8.GetString(SerializeToUtf8Bytes(value, pretty));

    public static T Deserialize<T>(string json) =>
        JsonSerializer.Deserialize<T>(json, Options)
        ?? throw new JsonException("value deserialized to null");

    public static T Deserialize<T>(ReadOnlySpan<byte> utf8) =>
        JsonSerializer.Deserialize<T>(utf8, Options)
        ?? throw new JsonException("value deserialized to null");

    private static JsonNode Sort(JsonNode node) => node switch
    {
        JsonObject obj => new JsonObject(
            obj.OrderBy(pair => pair.Key, StringComparer.Ordinal)
                .Select(pair => KeyValuePair.Create(pair.Key, pair.Value is null ? null : Sort(pair.Value)))),
        JsonArray array => new JsonArray(array.Select(item => item is null ? null : Sort(item)).ToArray()),
        _ => node.DeepClone(),
    };
}

public sealed class DateTimeOffsetJsonConverter : JsonConverter<DateTimeOffset>
{
    public override DateTimeOffset Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        var raw = reader.GetString() ?? throw new JsonException("date is missing");
        if (!DateTimeOffset.TryParse(
                raw,
                CultureInfo.InvariantCulture,
                DateTimeStyles.RoundtripKind | DateTimeStyles.AllowWhiteSpaces,
                out var value))
        {
            throw new JsonException($"Invalid ISO-8601 date: {raw}");
        }
        return value;
    }

    public override void Write(Utf8JsonWriter writer, DateTimeOffset value, JsonSerializerOptions options)
    {
        writer.WriteStringValue(value.ToUniversalTime()
            .ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture));
    }
}

public sealed class NullableDateTimeOffsetJsonConverter : JsonConverter<DateTimeOffset?>
{
    private readonly DateTimeOffsetJsonConverter _inner = new();

    public override DateTimeOffset? Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        if (reader.TokenType == JsonTokenType.Null) return null;
        return _inner.Read(ref reader, typeof(DateTimeOffset), options);
    }

    public override void Write(Utf8JsonWriter writer, DateTimeOffset? value, JsonSerializerOptions options)
    {
        if (value is null)
        {
            writer.WriteNullValue();
            return;
        }
        _inner.Write(writer, value.Value, options);
    }
}
