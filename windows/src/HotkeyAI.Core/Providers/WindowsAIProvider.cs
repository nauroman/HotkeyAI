namespace HotkeyAI.Core.Providers;

public enum OnDeviceState
{
    Ready,
    /// Windows can set the model up (it is installing or updating it).
    NotReady,
    /// The PC has the model, but it can't be used now (turned off in Windows Settings, for example).
    Off,
    /// No on-device model on this PC: not a Copilot+ PC, or HotkeyAI isn't running from its package.
    Unsupported,
}

public sealed record OnDeviceStatus(OnDeviceState State, string Message)
{
    public bool IsSupported => State != OnDeviceState.Unsupported;
    public bool IsReady => State == OnDeviceState.Ready;
    public bool NeedsSetup => State == OnDeviceState.NotReady;
}

/// Windows' own language model (the Windows AI APIs). The Windows app implements it with the
/// Windows App SDK; this assembly stays free of Windows so it can be tested on any OS.
public interface IOnDeviceModel
{
    /// Where the model stands right now; cheap enough to read when a page opens.
    OnDeviceStatus Status { get; }

    /// Asks Windows to install or update the model; throws AIException when it can't.
    Task<OnDeviceStatus> PrepareAsync(CancellationToken ct = default);

    /// One answer to `input` under the system instructions; throws AIException.
    Task<string> GenerateAsync(string instructions, string input, CancellationToken ct = default);
}

/// The on-device model as an AI provider. No account, key or network: the text stays on the PC.
public sealed class WindowsAIProvider(IOnDeviceModel model) : IAIProvider
{
    public Task<string> CompleteAsync(AIRequest request, CancellationToken ct = default) =>
        model.GenerateAsync(request.Instructions, request.Input, ct);

    public Task<IReadOnlyList<ModelInfo>> ListModelsAsync(CancellationToken ct = default) =>
        Task.FromResult<IReadOnlyList<ModelInfo>>([new ModelInfo("default", "On-device model")]);
}
