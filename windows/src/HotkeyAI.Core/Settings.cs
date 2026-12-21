using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;

namespace HotkeyAI.Core;

/// Everything HotkeyAI remembers except secrets, stored as JSON.
public sealed class SettingsData
{
    [JsonPropertyName("actions")] public List<HotkeyAction>? Actions { get; set; }
    [JsonPropertyName("defaultProvider")] public string? DefaultProvider { get; set; }
    [JsonPropertyName("providerModels")] public Dictionary<string, string> ProviderModels { get; set; } = [];
    [JsonPropertyName("showHUD")] public bool ShowHud { get; set; } = true;
    [JsonPropertyName("onboarded")] public bool Onboarded { get; set; }
    /// Keys of the built-in actions the saved actions have been given (DefaultPrompts.BuiltInKeys).
    [JsonPropertyName("builtInsGiven")] public List<string>? BuiltInsGiven { get; set; }
    /// Small non-secret values, e.g. the ChatGPT client registration ID.
    [JsonPropertyName("values")] public Dictionary<string, string> Values { get; set; } = [];
}

public sealed class SettingsStore(string directory)
{
    private readonly object _lock = new();

    public string Directory { get; } = directory;
    public string FilePath => Path.Combine(Directory, "settings.json");

    public static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        Converters = { new JsonStringEnumConverter(JsonNamingPolicy.CamelCase, allowIntegerValues: true) },
    };

    /// %LOCALAPPDATA%\HotkeyAI (inside an MSIX package Windows keeps this per package).
    /// HOTKEYAI_DATA_DIR overrides it for tests.
    public static string DefaultDirectory =>
        Environment.GetEnvironmentVariable("HOTKEYAI_DATA_DIR") is { Length: > 0 } dir
            ? dir
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HotkeyAI");

    /// How long Load waits for another program (a backup, an antivirus) to let go of the file.
    public TimeSpan ReadPatience { get; init; } = TimeSpan.FromSeconds(2);

    /// The settings file is there but couldn't be read. The app then runs with the default settings and
    /// saves nothing until it starts again: saving would replace the user's settings with the defaults.
    public bool IsUnreadable { get; private set; }

    public SettingsData Load()
    {
        lock (_lock)
        {
            IsUnreadable = false;
            if (!File.Exists(FilePath)) return new SettingsData();
            if (ReadFile() is not { } json)
            {
                IsUnreadable = true;
                return new SettingsData();
            }
            SettingsData data;
            try
            {
                data = JsonSerializer.Deserialize<SettingsData>(json, JsonOptions) ?? new SettingsData();
            }
            catch (Exception e) when (e is JsonException or NotSupportedException)
            {
                // Keep the damaged file for inspection, and what can be read of it: one bad value
                // (say, from a newer version) shouldn't cost every action.
                try { File.Copy(FilePath, FilePath + ".bad", overwrite: true); }
                catch (Exception copy) when (copy is IOException or UnauthorizedAccessException) { }
                data = Salvage(json);
            }
            data.ProviderModels ??= [];
            data.Values ??= [];
            return data;
        }
    }

    /// The file's text, or null when it can't be read for as long as ReadPatience.
    private string? ReadFile()
    {
        var waiting = System.Diagnostics.Stopwatch.StartNew();
        while (true)
        {
            try { return File.ReadAllText(FilePath, Encoding.UTF8); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException)
            {
                if (waiting.Elapsed >= ReadPatience) return null;
                Thread.Sleep(100);
            }
        }
    }

    private static SettingsData Salvage(string json)
    {
        try
        {
            if (JsonNode.Parse(json) is not JsonObject root) return new SettingsData();
            var actions = (root["actions"] as JsonArray)?.OfType<JsonObject>().Select(ReadableParts<HotkeyAction>).ToList();
            root.Remove("actions");
            var data = ReadableParts<SettingsData>(root);
            data.Actions = actions is { Count: > 0 } ? actions : null;
            return data;
        }
        catch (Exception e) when (e is JsonException or ArgumentException)
        {
            return new SettingsData(); // not JSON at all, or the same name twice
        }
    }

    /// A T made of the values that fit it; the others keep their defaults.
    private static T ReadableParts<T>(JsonObject source) where T : new()
    {
        var kept = new JsonObject();
        foreach (var (name, value) in source)
        {
            try
            {
                new JsonObject { [name] = value?.DeepClone() }.Deserialize<T>(JsonOptions);
                kept[name] = value?.DeepClone();
            }
            catch (Exception e) when (e is JsonException or NotSupportedException) { }
        }
        return kept.Deserialize<T>(JsonOptions) ?? new T();
    }

    public void Save(SettingsData data)
    {
        if (IsUnreadable) return;
        var json = JsonSerializer.Serialize(data, JsonOptions);
        lock (_lock)
        {
            System.IO.Directory.CreateDirectory(Directory);
            var temp = FilePath + ".tmp";
            File.WriteAllText(temp, json, new UTF8Encoding(false));
            File.Move(temp, FilePath, overwrite: true);
        }
    }
}

/// Where API keys and sign-in tokens live. Windows: DPAPI-encrypted files for the current user.
public interface ISecretStore
{
    byte[]? Get(string account);
    void Set(string account, byte[]? value);
}

public static class SecretStoreExtensions
{
    public static string? GetString(this ISecretStore store, string account) =>
        store.Get(account) is { } bytes ? Encoding.UTF8.GetString(bytes) : null;

    public static void SetString(this ISecretStore store, string account, string? value) =>
        store.Set(account, value is null ? null : Encoding.UTF8.GetBytes(value));

    public static string ApiKeyAccount(ProviderKind kind) => "apikey." + kind.Id();
}

public sealed class MemorySecretStore : ISecretStore
{
    private readonly Dictionary<string, byte[]> _items = [];
    public byte[]? Get(string account) => _items.TryGetValue(account, out var v) ? v : null;
    public void Set(string account, byte[]? value)
    {
        if (value is null) _items.Remove(account); else _items[account] = value;
    }
}
