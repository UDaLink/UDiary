using System.Globalization;
using Microsoft.Data.Sqlite;

namespace UDiary.Core.Storage;

public sealed class Db : IDisposable
{
    private readonly SqliteConnection _connection;
    private readonly object _gate = new();
    private bool _disposed;

    public Db(string path)
    {
        var directory = Path.GetDirectoryName(Path.GetFullPath(path));
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);

        _connection = new SqliteConnection(new SqliteConnectionStringBuilder
        {
            DataSource = path,
            Mode = SqliteOpenMode.ReadWriteCreate,
            Cache = SqliteCacheMode.Private,
            ForeignKeys = true,
        }.ToString());
        _connection.Open();
        ExecuteRaw("PRAGMA journal_mode = WAL;");
        ExecuteRaw("PRAGMA foreign_keys = ON;");
        ExecuteRaw("PRAGMA synchronous = NORMAL;");
        ExecuteRaw("PRAGMA busy_timeout = 5000;");
    }

    public SqliteConnection Connection => _connection;

    public T Read<T>(Func<Db, T> body)
    {
        lock (_gate)
        {
            ThrowIfDisposed();
            return body(this);
        }
    }

    public T Write<T>(Func<Db, T> body)
    {
        lock (_gate)
        {
            ThrowIfDisposed();
            ExecuteRaw("BEGIN IMMEDIATE;");
            try
            {
                var value = body(this);
                ExecuteRaw("COMMIT;");
                return value;
            }
            catch
            {
                try { ExecuteRaw("ROLLBACK;"); } catch { /* preserve original failure */ }
                throw;
            }
        }
    }

    public void Write(Action<Db> body) => Write(db =>
    {
        body(db);
        return 0;
    });

    public int Execute(string sql, params object?[] args)
    {
        lock (_gate)
        {
            ThrowIfDisposed();
            using var command = CreateCommand(sql, args);
            return command.ExecuteNonQuery();
        }
    }

    public long ScalarLong(string sql, params object?[] args)
    {
        lock (_gate)
        {
            ThrowIfDisposed();
            using var command = CreateCommand(sql, args);
            var value = command.ExecuteScalar();
            return value is null or DBNull ? 0 : Convert.ToInt64(value, CultureInfo.InvariantCulture);
        }
    }

    public string? ScalarString(string sql, params object?[] args)
    {
        lock (_gate)
        {
            ThrowIfDisposed();
            using var command = CreateCommand(sql, args);
            var value = command.ExecuteScalar();
            return value is null or DBNull ? null : Convert.ToString(value, CultureInfo.InvariantCulture);
        }
    }

    public List<DbRow> Query(string sql, params object?[] args)
    {
        lock (_gate)
        {
            ThrowIfDisposed();
            using var command = CreateCommand(sql, args);
            using var reader = command.ExecuteReader();
            var rows = new List<DbRow>();
            while (reader.Read())
            {
                var values = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase);
                for (var i = 0; i < reader.FieldCount; i++)
                {
                    values[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i);
                }
                rows.Add(new DbRow(values));
            }
            return rows;
        }
    }

    public void ExecuteScript(string sql)
    {
        lock (_gate)
        {
            ThrowIfDisposed();
            ExecuteRaw(sql);
        }
    }

    private SqliteCommand CreateCommand(string sql, object?[] args)
    {
        var command = _connection.CreateCommand();
        command.CommandText = sql;
        for (var i = 0; i < args.Length; i++)
        {
            var value = args[i];
            command.Parameters.AddWithValue($"@p{i}", value switch
            {
                null => DBNull.Value,
                DateTimeOffset date => date.ToUnixTimeMilliseconds() / 1000.0,
                bool boolean => boolean ? 1 : 0,
                Guid guid => guid.ToString("D").ToLowerInvariant(),
                _ => value,
            });
        }
        return command;
    }

    private void ExecuteRaw(string sql)
    {
        using var command = _connection.CreateCommand();
        command.CommandText = sql;
        command.ExecuteNonQuery();
    }

    private void ThrowIfDisposed()
    {
        if (_disposed) throw new ObjectDisposedException(nameof(Db));
    }

    public void Dispose()
    {
        lock (_gate)
        {
            if (_disposed) return;
            _disposed = true;
            _connection.Dispose();
        }
    }
}

public sealed class DbRow
{
    private readonly Dictionary<string, object?> _values;

    public DbRow(Dictionary<string, object?> values)
    {
        _values = values;
    }

    public object? this[string key] => _values.TryGetValue(key, out var value) ? value : null;

    public string? String(string key) =>
        this[key] is null ? null : Convert.ToString(this[key], CultureInfo.InvariantCulture);

    public long Long(string key) =>
        this[key] is null ? 0 : Convert.ToInt64(this[key], CultureInfo.InvariantCulture);

    public int Int(string key) => checked((int)Long(key));

    public double Double(string key) =>
        this[key] is null ? 0 : Convert.ToDouble(this[key], CultureInfo.InvariantCulture);

    public bool Bool(string key) => Long(key) != 0;

    public DateTimeOffset? Date(string key)
    {
        if (this[key] is null) return null;
        var seconds = Double(key);
        return DateTimeOffset.FromUnixTimeMilliseconds((long)Math.Round(seconds * 1000.0));
    }
}
