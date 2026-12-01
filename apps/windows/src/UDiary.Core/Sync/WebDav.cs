using System.Net;
using System.Net.Http.Headers;
using System.Text;
using UDiary.Core.Crypto;

namespace UDiary.Core.Sync;

public sealed class WebDavConfiguration
{
    public Uri BaseUrl { get; set; } = new("https://dav.jianguoyun.com/dav/");
    public string Username { get; set; } = "";
    public string Password { get; set; } = "";
    public string RootPath { get; set; } = "UDiary/v1";
}

public sealed class WebDavResponse
{
    public byte[] Data { get; init; } = Array.Empty<byte>();
    public string? ETag { get; init; }
    public DateTimeOffset? ServerDate { get; init; }
    public int StatusCode { get; init; }
}

public sealed class WebDavException : Exception
{
    public int? StatusCode { get; }
    public TimeSpan? RetryAfter { get; }
    public bool IsRetryable =>
        StatusCode is 408 or 429 or 500 or 502 or 503 or 504;

    public WebDavException(string message, int? statusCode = null, TimeSpan? retryAfter = null,
        Exception? inner = null) : base(message, inner)
    {
        StatusCode = statusCode;
        RetryAfter = retryAfter;
    }

    public bool IsUnauthorized => StatusCode is 401 or 403;
    public bool IsPreconditionFailed => StatusCode == 412;
    public bool IsRateLimited => StatusCode == 429;
}

public interface IWebDavClient
{
    Task EnsureDirectoryAsync(string path, CancellationToken cancellationToken = default);
    Task<WebDavResponse?> GetAsync(string path, CancellationToken cancellationToken = default);
    Task<string?> PutAsync(byte[] data, string path, string? ifMatch,
        CancellationToken cancellationToken = default);
    Task DeleteAsync(string path, CancellationToken cancellationToken = default);
    Task TestConnectionAsync(CancellationToken cancellationToken = default);
}

public sealed class HttpWebDavClient : IWebDavClient, IDisposable
{
    private readonly WebDavConfiguration _configuration;
    private readonly HttpClient _http;
    private readonly object _ensuredGate = new();
    private readonly HashSet<string> _ensuredDirectories = new(StringComparer.Ordinal);

    public HttpWebDavClient(WebDavConfiguration configuration, HttpClient? http = null)
    {
        _configuration = configuration;
        _http = http ?? new HttpClient(new HttpClientHandler
        {
            AutomaticDecompression = DecompressionMethods.All,
        })
        {
            Timeout = TimeSpan.FromSeconds(30),
        };
    }

    public async Task TestConnectionAsync(CancellationToken cancellationToken = default)
    {
        using var request = MakeRequest(HttpMethodExtensions.PropFind, _configuration.RootPath);
        request.Headers.TryAddWithoutValidation("Depth", "0");
        using var response = await SendAsync(request, cancellationToken);
        if (response.StatusCode is not (HttpStatusCode.MultiStatus or HttpStatusCode.OK))
        {
            throw await ErrorAsync(response, cancellationToken);
        }
    }

    public async Task EnsureDirectoryAsync(string path, CancellationToken cancellationToken = default)
    {
        var components = path.Split('/', StringSplitOptions.RemoveEmptyEntries);
        var current = "";
        foreach (var component in components)
        {
            current = current.Length == 0 ? component : current + "/" + component;
            lock (_ensuredGate)
            {
                if (_ensuredDirectories.Contains(current)) continue;
            }

            using var request = MakeRequest(HttpMethodExtensions.Mkcol, current);
            request.Content = new ByteArrayContent(Array.Empty<byte>());
            using var response = await SendAsync(request, cancellationToken);
            if (response.StatusCode is not (
                HttpStatusCode.Created or HttpStatusCode.OK or HttpStatusCode.NoContent or
                HttpStatusCode.MovedPermanently or HttpStatusCode.Found or
                HttpStatusCode.MethodNotAllowed or HttpStatusCode.Conflict))
            {
                throw await ErrorAsync(response, cancellationToken);
            }

            lock (_ensuredGate) _ensuredDirectories.Add(current);
        }
    }

    public async Task<WebDavResponse?> GetAsync(string path, CancellationToken cancellationToken = default)
    {
        using var request = MakeRequest(HttpMethod.Get, path);
        using var response = await SendAsync(request, cancellationToken);
        if (response.StatusCode == HttpStatusCode.NotFound) return null;
        if (response.StatusCode != HttpStatusCode.OK)
        {
            throw await ErrorAsync(response, cancellationToken);
        }
        return new WebDavResponse
        {
            Data = await response.Content.ReadAsByteArrayAsync(cancellationToken),
            ETag = response.Headers.ETag?.Tag,
            ServerDate = response.Headers.Date,
            StatusCode = (int)response.StatusCode,
        };
    }

    public async Task<string?> PutAsync(byte[] data, string path, string? ifMatch,
        CancellationToken cancellationToken = default)
    {
        using var request = MakeRequest(HttpMethod.Put, path);
        request.Content = new ByteArrayContent(data);
        request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/octet-stream");
        if (!string.IsNullOrEmpty(ifMatch))
        {
            request.Headers.TryAddWithoutValidation("If-Match", ifMatch);
        }
        using var response = await SendAsync(request, cancellationToken);
        if (response.StatusCode is not (HttpStatusCode.OK or HttpStatusCode.Created or HttpStatusCode.NoContent))
        {
            throw await ErrorAsync(response, cancellationToken);
        }
        return response.Headers.ETag?.Tag;
    }

    public async Task DeleteAsync(string path, CancellationToken cancellationToken = default)
    {
        using var request = MakeRequest(HttpMethod.Delete, path);
        using var response = await SendAsync(request, cancellationToken);
        if (response.StatusCode is HttpStatusCode.NotFound or HttpStatusCode.NoContent or HttpStatusCode.OK) return;
        throw await ErrorAsync(response, cancellationToken);
    }

    private HttpRequestMessage MakeRequest(HttpMethod method, string path)
    {
        var uri = BuildUri(path);
        var request = new HttpRequestMessage(method, uri);
        var credential = Convert.ToBase64String(Encoding.UTF8.GetBytes(
            $"{_configuration.Username}:{_configuration.Password}"));
        request.Headers.Authorization = new AuthenticationHeaderValue("Basic", credential);
        request.Headers.TryAddWithoutValidation("User-Agent", "UDiary/1.0 (Windows)");
        return request;
    }

    private Uri BuildUri(string path)
    {
        var baseText = _configuration.BaseUrl.AbsoluteUri;
        if (!baseText.EndsWith('/')) baseText += "/";
        var components = path.Split('/', StringSplitOptions.RemoveEmptyEntries)
            .Select(Uri.EscapeDataString);
        return new Uri(baseText + string.Join("/", components));
    }

    private async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,
        CancellationToken cancellationToken)
    {
        try
        {
            return await _http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            throw new WebDavException("WebDAV request timed out.");
        }
        catch (HttpRequestException error)
        {
            throw new WebDavException(error.Message, inner: error);
        }
    }

    private static async Task<WebDavException> ErrorAsync(HttpResponseMessage response,
        CancellationToken cancellationToken)
    {
        var status = (int)response.StatusCode;
        var body = await response.Content.ReadAsStringAsync(cancellationToken);
        if (body.Length > 400) body = body[..400];
        TimeSpan? retryAfter = null;
        if (response.Headers.RetryAfter?.Delta is { } delta)
        {
            retryAfter = delta;
        }
        else if (response.Headers.RetryAfter?.Date is { } date)
        {
            retryAfter = date - DateTimeOffset.UtcNow;
        }
        var message = status switch
        {
            401 or 403 => "WebDAV authentication failed.",
            412 => "WebDAV precondition failed.",
            429 => "WebDAV rate limited.",
            _ => $"WebDAV HTTP {status}: {body}",
        };
        return new WebDavException(message, status, retryAfter);
    }

    public void Dispose() => _http.Dispose();
}

internal static class HttpMethodExtensions
{
    public static readonly HttpMethod PropFind = new("PROPFIND");
    public static readonly HttpMethod Mkcol = new("MKCOL");
}
