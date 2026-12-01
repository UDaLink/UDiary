using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using UDiary.Core.Crypto;
using UDiary.Core.Sync;

namespace UDiary.Windows;

public sealed class SettingsStore : ObservableObject
{
    private sealed class SettingsFile
    {
        public string ServerUrl { get; set; } = "https://dav.jianguoyun.com/dav/";
        public string Username { get; set; } = "";
        public string RootPath { get; set; } = "UDiary/v1";
        public string ProtectedPassword { get; set; } = "";
        public bool AppLockEnabled { get; set; } = true;
        public bool HelloEnabled { get; set; } = true;
        public int AutoLockMinutes { get; set; } = 5;
        public DateTimeOffset? LastSyncAt { get; set; }
    }

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    private readonly string _path;
    private string _serverUrl = "https://dav.jianguoyun.com/dav/";
    private string _username = "";
    private string _rootPath = "UDiary/v1";
    private string _password = "";
    private bool _appLockEnabled = true;
    private bool _helloEnabled = true;
    private int _autoLockMinutes = 5;
    private DateTimeOffset? _lastSyncAt;

    public SettingsStore()
    {
        var directory = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "UDiary");
        Directory.CreateDirectory(directory);
        _path = Path.Combine(directory, "settings.json");
        Load();
    }

    public string ServerUrl
    {
        get => _serverUrl;
        set { if (SetProperty(ref _serverUrl, value ?? "")) Save(); }
    }

    public string Username
    {
        get => _username;
        set { if (SetProperty(ref _username, value ?? "")) Save(); }
    }

    public string RootPath
    {
        get => _rootPath;
        set { if (SetProperty(ref _rootPath, value ?? "")) Save(); }
    }

    public string Password
    {
        get => _password;
        set
        {
            if (!SetProperty(ref _password, value ?? "")) return;
            Save();
            OnPropertyChanged(nameof(IsSyncConfigured));
        }
    }

    public bool AppLockEnabled
    {
        get => _appLockEnabled;
        set { if (SetProperty(ref _appLockEnabled, value)) Save(); }
    }

    public bool HelloEnabled
    {
        get => _helloEnabled;
        set { if (SetProperty(ref _helloEnabled, value)) Save(); }
    }

    /// <summary>0 means never.</summary>
    public int AutoLockMinutes
    {
        get => _autoLockMinutes;
        set { if (SetProperty(ref _autoLockMinutes, value)) Save(); }
    }

    public DateTimeOffset? LastSyncAt
    {
        get => _lastSyncAt;
        set { if (SetProperty(ref _lastSyncAt, value)) Save(); }
    }

    public bool IsSyncConfigured =>
        Uri.TryCreate(ServerUrl, UriKind.Absolute, out _) && !string.IsNullOrWhiteSpace(Username) &&
        !string.IsNullOrEmpty(Password);

    public WebDavConfiguration? Configuration
    {
        get
        {
            if (!IsSyncConfigured || !Uri.TryCreate(ServerUrl, UriKind.Absolute, out var uri)) return null;
            return new WebDavConfiguration
            {
                BaseUrl = uri,
                Username = Username,
                Password = Password,
                RootPath = string.IsNullOrWhiteSpace(RootPath) ? "UDiary/v1" : RootPath.Trim(),
            };
        }
    }

    private void Load()
    {
        try
        {
            if (!File.Exists(_path)) return;
            var data = JsonSerializer.Deserialize<SettingsFile>(File.ReadAllText(_path), JsonOptions);
            if (data is null) return;
            _serverUrl = data.ServerUrl;
            _username = data.Username;
            _rootPath = data.RootPath;
            _appLockEnabled = data.AppLockEnabled;
            _helloEnabled = data.HelloEnabled;
            _autoLockMinutes = data.AutoLockMinutes;
            _lastSyncAt = data.LastSyncAt;
            _password = Unprotect(data.ProtectedPassword);
        }
        catch
        {
            // A broken settings file should not prevent the diary from opening.
        }
    }

    private void Save()
    {
        try
        {
            var data = new SettingsFile
            {
                ServerUrl = ServerUrl,
                Username = Username,
                RootPath = RootPath,
                ProtectedPassword = Protect(Password),
                AppLockEnabled = AppLockEnabled,
                HelloEnabled = HelloEnabled,
                AutoLockMinutes = AutoLockMinutes,
                LastSyncAt = LastSyncAt,
            };
            var temp = _path + ".tmp";
            File.WriteAllText(temp, JsonSerializer.Serialize(data, JsonOptions), new UTF8Encoding(false));
            File.Move(temp, _path, overwrite: true);
        }
        catch
        {
            // Settings persistence must never take the app down.
        }
    }

    private static string Protect(string value)
    {
        if (string.IsNullOrEmpty(value)) return "";
        try
        {
            var bytes = ProtectedData.Protect(
                Encoding.UTF8.GetBytes(value), null, DataProtectionScope.CurrentUser);
            return Convert.ToBase64String(bytes);
        }
        catch
        {
            return "";
        }
    }

    private static string Unprotect(string value)
    {
        if (string.IsNullOrEmpty(value)) return "";
        try
        {
            var bytes = ProtectedData.Unprotect(
                Convert.FromBase64String(value), null, DataProtectionScope.CurrentUser);
            return Encoding.UTF8.GetString(bytes);
        }
        catch
        {
            return "";
        }
    }
}
