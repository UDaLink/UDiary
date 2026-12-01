using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Serialization;
using Konscious.Security.Cryptography;

namespace UDiary.Core.Crypto;

public sealed class CryptoException : Exception
{
    public CryptoException(string message) : base(message) { }
    public CryptoException(string message, Exception inner) : base(message, inner) { }
}

public sealed class KdfParameters
{
    [JsonPropertyName("algorithm")] public string Algorithm { get; set; } = "argon2id";
    [JsonPropertyName("version")] public uint Version { get; set; } = 0x13;
    [JsonPropertyName("memory_kib")] public uint MemoryKiB { get; set; } = 65_536;
    [JsonPropertyName("iterations")] public uint Iterations { get; set; } = 3;
    [JsonPropertyName("parallelism")] public uint Parallelism { get; set; } = 1;
    [JsonPropertyName("salt")] public byte[] Salt { get; set; } = Array.Empty<byte>();

    public static KdfParameters Random()
    {
        var salt = RandomNumberGenerator.GetBytes(16);
        return new KdfParameters { Salt = salt };
    }

    public KdfParameters Clone() => new()
    {
        Algorithm = Algorithm,
        Version = Version,
        MemoryKiB = MemoryKiB,
        Iterations = Iterations,
        Parallelism = Parallelism,
        Salt = (byte[])Salt.Clone(),
    };
}

public static class KeyDerivation
{
    public const int KeyLength = 32;

    public static string Normalize(string passphrase) => passphrase.Normalize(NormalizationForm.FormKC);

    public static byte[] DeriveKey(string passphrase, KdfParameters parameters)
    {
        var normalized = Normalize(passphrase);
        if (string.IsNullOrWhiteSpace(normalized))
        {
            throw new CryptoException("Passphrase must not be empty.");
        }

        try
        {
            using var argon = new Argon2id(Encoding.UTF8.GetBytes(normalized))
            {
                Salt = parameters.Salt,
                MemorySize = checked((int)parameters.MemoryKiB),
                Iterations = checked((int)parameters.Iterations),
                DegreeOfParallelism = checked((int)parameters.Parallelism),
            };
            return argon.GetBytes(KeyLength);
        }
        catch (Exception error) when (error is not CryptoException)
        {
            throw new CryptoException("Argon2id key derivation failed.", error);
        }
    }
}

public static class CryptoContext
{
    public const string Index = "udiary:v1:index";
    public const string Notebooks = "udiary:v1:notebooks";
    public const string Tags = "udiary:v1:tags";
    public const string BackupPayload = "udiary:v1:backup";
    public const string PassphraseCheck = "udiary:v1:passphrase-check";

    public static string ForEntry(Domain.EntryId id) => $"udiary:v1:entry:{id}";
}

public sealed class Envelope
{
    public static readonly byte[] Magic = { 0x55, 0x44, 0x59, 0x31 }; // UDY1
    public const byte KdfArgon2id = 1;
    public const int NonceLength = 12;
    public const int TagLength = 16;
    public const int FixedHeaderLength = 18;
    private const int MaxSaltLength = 255;

    public static byte[] Seal(ReadOnlySpan<byte> plaintext, byte[] key, string context, KdfParameters parameters)
    {
        if (key.Length != KeyDerivation.KeyLength)
        {
            throw new CryptoException("AES key must be 32 bytes.");
        }
        if (parameters.Salt.Length > MaxSaltLength)
        {
            throw new CryptoException("KDF salt is too long.");
        }

        var header = new byte[FixedHeaderLength + parameters.Salt.Length];
        Magic.CopyTo(header, 0);
        header[4] = KdfArgon2id;
        WriteUInt32LittleEndian(header, 5, parameters.MemoryKiB);
        WriteUInt32LittleEndian(header, 9, parameters.Iterations);
        WriteUInt32LittleEndian(header, 13, parameters.Parallelism);
        header[17] = (byte)parameters.Salt.Length;
        parameters.Salt.CopyTo(header, FixedHeaderLength);

        var nonce = RandomNumberGenerator.GetBytes(NonceLength);
        var aad = new byte[header.Length + Encoding.UTF8.GetByteCount(context)];
        header.CopyTo(aad, 0);
        Encoding.UTF8.GetBytes(context, aad.AsSpan(header.Length));

        var ciphertext = new byte[plaintext.Length];
        var tag = new byte[TagLength];
        using (var aes = new AesGcm(key, TagLength))
        {
            aes.Encrypt(nonce, plaintext, ciphertext, tag, aad);
        }

        var output = new byte[header.Length + NonceLength + ciphertext.Length + TagLength];
        header.CopyTo(output, 0);
        nonce.CopyTo(output, header.Length);
        ciphertext.CopyTo(output, header.Length + NonceLength);
        tag.CopyTo(output, header.Length + NonceLength + ciphertext.Length);
        return output;
    }

    public static byte[] Open(ReadOnlySpan<byte> envelope, byte[] key, string context)
    {
        if (key.Length != KeyDerivation.KeyLength)
        {
            throw new CryptoException("AES key must be 32 bytes.");
        }

        var parsed = Parse(envelope);
        var aad = new byte[parsed.HeaderWithoutNonce.Length + Encoding.UTF8.GetByteCount(context)];
        parsed.HeaderWithoutNonce.CopyTo(aad, 0);
        Encoding.UTF8.GetBytes(context, aad.AsSpan(parsed.HeaderWithoutNonce.Length));

        var plaintext = new byte[parsed.Ciphertext.Length];
        try
        {
            using var aes = new AesGcm(key, TagLength);
            aes.Decrypt(parsed.Nonce, parsed.Ciphertext, parsed.Tag, plaintext, aad);
            return plaintext;
        }
        catch (CryptographicException error)
        {
            throw new CryptoException("Authentication failed.", error);
        }
    }

    public static KdfParameters ParametersOf(ReadOnlySpan<byte> envelope) => Parse(envelope).Parameters;

    public static ParsedEnvelope Parse(ReadOnlySpan<byte> data)
    {
        if (data.Length < FixedHeaderLength + NonceLength + TagLength)
        {
            throw new CryptoException("Invalid envelope: too short.");
        }
        if (!data[..4].SequenceEqual(Magic))
        {
            throw new CryptoException("Invalid envelope: bad magic.");
        }
        if (data[4] != KdfArgon2id)
        {
            throw new CryptoException("Unsupported envelope version.");
        }

        var memory = ReadUInt32LittleEndian(data, 5);
        var iterations = ReadUInt32LittleEndian(data, 9);
        var parallelism = ReadUInt32LittleEndian(data, 13);
        var saltLength = data[17];
        var headerLength = FixedHeaderLength + saltLength;
        if (data.Length < headerLength + NonceLength + TagLength)
        {
            throw new CryptoException("Invalid envelope: truncated header.");
        }

        var parameters = new KdfParameters
        {
            Algorithm = "argon2id",
            Version = 0x13,
            MemoryKiB = memory,
            Iterations = iterations,
            Parallelism = parallelism,
            Salt = data.Slice(FixedHeaderLength, saltLength).ToArray(),
        };

        var headerWithoutNonce = data[..headerLength].ToArray();
        var nonce = data.Slice(headerLength, NonceLength).ToArray();
        var ciphertext = data.Slice(headerLength + NonceLength, data.Length - headerLength - NonceLength - TagLength).ToArray();
        var tag = data[^TagLength..].ToArray();
        return new ParsedEnvelope(parameters, headerWithoutNonce, nonce, ciphertext, tag);
    }

    private static void WriteUInt32LittleEndian(Span<byte> target, int offset, uint value)
    {
        target[offset] = (byte)(value & 0xff);
        target[offset + 1] = (byte)((value >> 8) & 0xff);
        target[offset + 2] = (byte)((value >> 16) & 0xff);
        target[offset + 3] = (byte)((value >> 24) & 0xff);
    }

    private static uint ReadUInt32LittleEndian(ReadOnlySpan<byte> source, int offset) =>
        (uint)(source[offset]
               | (source[offset + 1] << 8)
               | (source[offset + 2] << 16)
               | (source[offset + 3] << 24));
}

public sealed record ParsedEnvelope(
    KdfParameters Parameters,
    byte[] HeaderWithoutNonce,
    byte[] Nonce,
    byte[] Ciphertext,
    byte[] Tag);

public sealed class CryptoVault
{
    private readonly object _gate = new();
    private byte[]? _key;

    public string LibraryId { get; }
    public KdfParameters? Parameters { get; private set; }
    public bool IsUnlocked
    {
        get { lock (_gate) return _key is not null; }
    }

    public CryptoVault(string libraryId)
    {
        LibraryId = libraryId;
    }

    public void Unlock(string passphrase, KdfParameters parameters)
    {
        var derived = KeyDerivation.DeriveKey(passphrase, parameters);
        lock (_gate)
        {
            Parameters = parameters.Clone();
            _key = derived;
        }
    }

    public void Lock()
    {
        lock (_gate)
        {
            if (_key is not null) CryptographicOperations.ZeroMemory(_key);
            _key = null;
            Parameters = null;
        }
    }

    public byte[] Seal(ReadOnlySpan<byte> plaintext, string context)
    {
        byte[] key;
        KdfParameters parameters;
        lock (_gate)
        {
            key = _key ?? throw new CryptoException("The library is locked.");
            parameters = Parameters ?? throw new CryptoException("KDF parameters are missing.");
        }
        return Envelope.Seal(plaintext, key, context, parameters);
    }

    public byte[] Open(ReadOnlySpan<byte> envelope, string context)
    {
        byte[] key;
        lock (_gate)
        {
            key = _key ?? throw new CryptoException("The library is locked.");
        }
        return Envelope.Open(envelope, key, context);
    }

    public byte[] MakePassphraseCheck()
    {
        return Seal(Encoding.UTF8.GetBytes("UDiary passphrase check"), CryptoContext.PassphraseCheck);
    }

    public bool VerifyPassphraseCheck(byte[] envelope)
    {
        try
        {
            Open(envelope, CryptoContext.PassphraseCheck);
            return true;
        }
        catch (CryptoException)
        {
            return false;
        }
    }
}
