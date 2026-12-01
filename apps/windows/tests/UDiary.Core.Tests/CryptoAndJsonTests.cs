using System.Text;
using UDiary.Core.Crypto;
using UDiary.Core.Domain;
using UDiary.Core.Json;

namespace UDiary.Core.Tests;

public sealed class CryptoAndJsonTests
{
    [Fact]
    public void EnvelopeRoundTripsAndRejectsWrongContext()
    {
        var parameters = new KdfParameters
        {
            MemoryKiB = 1024,
            Iterations = 1,
            Parallelism = 1,
            Salt = Enumerable.Range(0, 16).Select(i => (byte)i).ToArray(),
        };
        var key = KeyDerivation.DeriveKey("correct horse battery staple", parameters);
        var plaintext = Encoding.UTF8.GetBytes("今天开始用予记。\nA quiet Tuesday.");

        var sealedBytes = Envelope.Seal(plaintext, key, CryptoContext.Index, parameters);
        var opened = Envelope.Open(sealedBytes, key, CryptoContext.Index);

        Assert.Equal(plaintext, opened);
        Assert.Equal(parameters.Salt, Envelope.ParametersOf(sealedBytes).Salt);
        Assert.Throws<CryptoException>(() => Envelope.Open(sealedBytes, key, CryptoContext.Tags));

        sealedBytes[^1] ^= 0x01;
        Assert.Throws<CryptoException>(() => Envelope.Open(sealedBytes, key, CryptoContext.Index));
    }

    [Fact]
    public void WrongPassphraseDoesNotOpen()
    {
        var parameters = KdfParameters.Random();
        parameters.MemoryKiB = 1024;
        parameters.Iterations = 1;
        var key = KeyDerivation.DeriveKey("right", parameters);
        var wrong = KeyDerivation.DeriveKey("wrong", parameters);
        var sealedBytes = Envelope.Seal(Encoding.UTF8.GetBytes("secret"), key, CryptoContext.BackupPayload, parameters);

        Assert.Throws<CryptoException>(() =>
            Envelope.Open(sealedBytes, wrong, CryptoContext.BackupPayload));
    }

    [Theory]
    [InlineData("entry-basic.json")]
    [InlineData("entry-cjk.json")]
    [InlineData("entry-deleted.json")]
    [InlineData("entry-empty.json")]
    public void EntryVectorParsesAndReserializes(string name)
    {
        var path = Path.Combine(AppContext.BaseDirectory, "fixtures", "entries", name);
        var json = File.ReadAllText(path);
        var entry = UDiaryJson.Deserialize<EntryWire>(json);

        Assert.Equal(1, entry.Schema);
        Assert.False(string.IsNullOrWhiteSpace(entry.Id.ToString()));

        var roundTrip = UDiaryJson.Serialize(entry, pretty: true);
        var again = UDiaryJson.Deserialize<EntryWire>(roundTrip);

        Assert.Equal(entry.Id, again.Id);
        Assert.Equal(entry.NotebookId, again.NotebookId);
        Assert.Equal(entry.Body, again.Body);
        Assert.Equal(entry.TagIds, again.TagIds);
        Assert.Equal(entry.DeletedAt, again.DeletedAt);
        Assert.Equal(entry.CreatedAt, again.CreatedAt);
    }

    [Fact]
    public void DatesUseMillisecondUtc()
    {
        var wire = new EntryWire
        {
            Id = EntryId.Parse("11111111-1111-4111-8111-111111111111"),
            NotebookId = NotebookId.Parse("22222222-2222-4222-8222-222222222222"),
            DatedAt = DateTimeOffset.Parse("2026-03-03T12:00:00.000Z"),
            CreatedAt = DateTimeOffset.Parse("2026-03-03T20:01:02.345Z"),
            UpdatedAt = DateTimeOffset.Parse("2026-03-03T20:01:02.345Z"),
        };

        var json = UDiaryJson.Serialize(wire);
        Assert.Contains("\"dated_at\":\"2026-03-03T12:00:00.000Z\"", json);
    }
}
