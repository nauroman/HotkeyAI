using System.Text.Json;
using System.Text.Json.Nodes;

namespace HotkeyAI.Core.Providers;

/// Streaming client for POST https://api.openai.com/v1/responses.
/// Used both with an API key and with a "Sign in with ChatGPT" access token —
/// the plan-usage flow requires `store: false` and `stream: true`, so we use
/// that shape for both.
public static class OpenAIResponses
{
    public const string DefaultBaseUrl = "https://api.openai.com/v1";

    /// `timeout` limits the whole request, the streamed answer included; by default it is the
    /// HttpClient's timeout (2 minutes, 5 for slow requests), the same limits as on the Mac.
    public static async Task<string> RunAsync(string bearer, AIRequest request, string? effort, string providerName,
        string baseUrl = DefaultBaseUrl, CancellationToken ct = default, TimeSpan? timeout = null)
    {
        var body = new JsonObject
        {
            ["model"] = request.Model,
            ["instructions"] = request.Instructions,
            ["input"] = new JsonArray(new JsonObject { ["role"] = "user", ["content"] = request.Input }),
            ["store"] = false,
            ["stream"] = true,
        };
        if (request.WebSearch)
        {
            body["tools"] = new JsonArray(new JsonObject { ["type"] = "web_search" });
            // GPT-5 models can't search with minimal reasoning.
            if (effort == "minimal") effort = "low";
        }
        if (!string.IsNullOrEmpty(effort)) body["reasoning"] = new JsonObject { ["effort"] = effort };

        using var req = Http.JsonRequest(HttpMethod.Post, baseUrl + "/responses",
            new Dictionary<string, string> { ["Authorization"] = $"Bearer {bearer}", ["Accept"] = "text/event-stream" },
            body);
        // HttpClient.Timeout stops counting once the response headers arrive, so a stream that
        // stalls (the PC sleeps, Wi-Fi changes, a VPN reconnects) would otherwise wait forever.
        var client = Http.ClientFor(request);
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(timeout ?? client.Timeout);
        try
        {
            using var response = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, deadline.Token);
            var status = (int)response.StatusCode;
            if (!response.IsSuccessStatusCode)
            {
                var text = await response.Content.ReadAsStringAsync(deadline.Token);
                if (text.Length > 64_000) text = text[..64_000];
                var (code, message) = Http.ErrorInfo(text);
                throw AIException.Http(providerName, status, code, message);
            }

            var stream = new SseAccumulator(providerName, status);
            using var reader = new StreamReader(await response.Content.ReadAsStreamAsync(deadline.Token));
            while (await reader.ReadLineAsync(deadline.Token) is { } line)
            {
                if (stream.Consume(line)) break;
            }
            return stream.Result();
        }
        catch (OperationCanceledException) when (deadline.IsCancellationRequested && !ct.IsCancellationRequested)
        {
            throw new TimeoutException($"{providerName} did not answer in time.");
        }
    }
}

/// Collects text from Responses API server-sent events. Only the last message counts:
/// with web search, a model may write a short message before it searches.
public sealed class SseAccumulator(string providerName, int status = 200)
{
    private readonly System.Text.StringBuilder _text = new();

    public bool Completed { get; private set; }

    /// Feeds one SSE line. Returns true when the stream is finished.
    public bool Consume(string line)
    {
        if (!line.StartsWith("data:", StringComparison.Ordinal)) return false;
        var payload = line[5..].Trim();
        if (payload == "[DONE]") return true;
        JsonObject? ev;
        try { ev = JsonNode.Parse(payload) as JsonObject; }
        catch (JsonException) { return false; }
        if (ev is null || Http.Str(ev["type"]) is not { } type) return false;

        switch (type)
        {
            case "response.output_item.added":
                if (Http.Str(ev["item"]?["type"]) == "message") _text.Clear();
                break;
            case "response.output_text.delta":
                _text.Append(Http.Str(ev["delta"]));
                break;
            case "response.refusal.delta" or "response.refusal.done":
                throw AIException.Refused();
            case "response.completed":
                Completed = true;
                return true;
            case "response.incomplete":
                throw AIException.Incomplete(Http.Str(ev["response"]?["incomplete_details"]?["reason"]));
            case "response.failed":
            {
                var err = ev["response"]?["error"];
                throw AIException.Http(providerName, status, Http.Str(err?["code"]) ?? "unknown_error", Http.Str(err?["message"]));
            }
            case "error":
            {
                var err = ev["error"] as JsonObject ?? ev;
                throw AIException.Http(providerName, status, Http.Str(err["code"]), Http.Str(err["message"]));
            }
        }
        return false;
    }

    public string Result()
    {
        if (!Completed) throw AIException.Incomplete("the stream ended early");
        var result = _text.ToString().Trim();
        if (result.Length == 0) throw AIException.Empty();
        return result;
    }
}

/// OpenAI Platform with the user's own API key.
public sealed class OpenAIKeyProvider(string apiKey) : IAIProvider
{
    /// For the end-to-end test only: a local stand-in for the API. Other hosts are ignored,
    /// so the variable can't redirect a real key anywhere else.
    internal static string BaseUrl
    {
        get
        {
            var overrideUrl = Environment.GetEnvironmentVariable("HOTKEYAI_TEST_OPENAI_BASE_URL");
            return Uri.TryCreate(overrideUrl, UriKind.Absolute, out var uri) && uri.IsLoopback
                ? overrideUrl!.TrimEnd('/')
                : OpenAIResponses.DefaultBaseUrl;
        }
    }

    public Task<string> CompleteAsync(AIRequest request, CancellationToken ct = default)
    {
        var effort = request.ReasoningEffort;
        // Same default as the Windows tool: gpt-5-nano runs with minimal reasoning.
        if (string.IsNullOrEmpty(effort)) effort = request.Model.StartsWith("gpt-5-nano", StringComparison.Ordinal) ? "minimal" : null;
        return OpenAIResponses.RunAsync(apiKey, request, effort, "OpenAI", BaseUrl, ct);
    }

    public async Task<IReadOnlyList<ModelInfo>> ListModelsAsync(CancellationToken ct = default)
    {
        using var req = Http.JsonRequest(HttpMethod.Get, BaseUrl + "/models",
            new Dictionary<string, string> { ["Authorization"] = $"Bearer {apiKey}" });
        var obj = await Http.JsonAsync(req, "OpenAI", ct);
        string[] skip = ["audio", "realtime", "tts", "transcribe", "image", "embedding", "moderation", "search", "dall-e", "whisper", "sora"];
        return (obj["data"] as JsonArray ?? [])
            .Select(m => Http.Str(m?["id"]))
            .OfType<string>()
            .Where(id => (id.StartsWith("gpt", StringComparison.Ordinal) || id.StartsWith('o')) && !skip.Any(id.Contains))
            .Order(StringComparer.Ordinal)
            .Select(id => new ModelInfo(id, id))
            .ToList();
    }
}
