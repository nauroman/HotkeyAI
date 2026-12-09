using System.Runtime.CompilerServices;
using HotkeyAI.Core.Providers;
using Microsoft.Windows.AI;
using Microsoft.Windows.AI.Text;

namespace HotkeyAI.Platform;

/// Windows' on-device language model (the Windows AI APIs: Phi Silica, then Aion Instruct), which
/// Copilot+ PCs have. It needs the package identity, the systemAIModels capability and the Windows
/// App Runtime framework the package depends on (packaging/AppxManifest.xml), so a run outside the
/// package never touches it.
internal sealed class WindowsOnDeviceModel : IOnDeviceModel
{
    private static readonly OnDeviceStatus NotInPackage =
        new(OnDeviceState.Unsupported, "Windows AI works only in HotkeyAI installed from the Microsoft Store.");

    private static readonly OnDeviceStatus NoModel =
        new(OnDeviceState.Unsupported, "This PC doesn't have Windows AI. It comes with Copilot+ PCs.");

    private readonly SemaphoreSlim _gate = new(1, 1);
    private LanguageModel? _model;
    private bool _loggedStatusError;

    public OnDeviceStatus Status
    {
        get
        {
            if (!PackageInfo.IsPackaged) return NotInPackage;
            try
            {
                return Describe(ReadyState());
            }
            catch (Exception e)
            {
                // A Windows without the Windows AI APIs.
                if (!_loggedStatusError) Log.Error("Windows AI status", e);
                _loggedStatusError = true;
                return NoModel;
            }
        }
    }

    // Kept apart so a run outside the package never loads the Windows AI types.
    [MethodImpl(MethodImplOptions.NoInlining)]
    private static AIFeatureReadyState ReadyState() => LanguageModel.GetReadyState();

    private static OnDeviceStatus Describe(AIFeatureReadyState state) => state switch
    {
        AIFeatureReadyState.Ready => new(OnDeviceState.Ready, "Ready"),
        AIFeatureReadyState.NotReady => new(OnDeviceState.NotReady, "Windows hasn't finished setting up its on-device model."),
        AIFeatureReadyState.DisabledByUser => new(OnDeviceState.Off, "Windows AI is turned off in Windows Settings."),
        AIFeatureReadyState.CapabilityMissing => new(OnDeviceState.Off, "This copy of HotkeyAI isn't allowed to use Windows AI."),
        AIFeatureReadyState.OSUpdateNeeded => new(OnDeviceState.Unsupported, "Windows AI needs a newer version of Windows."),
        _ => NoModel, // NotSupportedOnCurrentSystem, NotCompatibleWithSystemHardware
    };

    public async Task<OnDeviceStatus> PrepareAsync(CancellationToken ct = default)
    {
        AIFeatureReadyResult result;
        try
        {
            result = await LanguageModel.EnsureReadyAsync().AsTask(ct);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            Log.Error("Windows AI setup", e);
            throw AIException.Msg($"Windows couldn't set up its on-device model: {e.Message}");
        }
        if (result.Status != AIFeatureReadyResultState.Success)
            throw AIException.Msg(result.ErrorDisplayText is { Length: > 0 } text ? text : "Windows couldn't set up its on-device model.");
        return Status;
    }

    public async Task<string> GenerateAsync(string instructions, string input, CancellationToken ct = default)
    {
        var status = Status;
        if (status.NeedsSetup) status = await PrepareAsync(ct);
        if (!status.IsReady) throw AIException.NotConfigured(status.Message);

        var model = await ModelAsync(ct);
        LanguageModelResponseResult result;
        try
        {
            using var context = model.CreateContext(instructions);
            result = await model.GenerateResponseAsync(context, input, new LanguageModelOptions()).AsTask(ct);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            // Windows may have unloaded the model; load it again next time.
            await ForgetAsync(model);
            Log.Error("Windows AI", e);
            throw AIException.Msg($"Windows AI failed: {e.Message}");
        }

        return result.Status switch
        {
            LanguageModelResponseStatus.Complete =>
                result.Text?.Trim() is { Length: > 0 } text ? text : throw AIException.Empty(),
            LanguageModelResponseStatus.PromptLargerThanContext =>
                throw AIException.Msg("The text is too long for Windows AI. Select a shorter passage."),
            LanguageModelResponseStatus.PromptBlockedByContentModeration
                or LanguageModelResponseStatus.ResponseBlockedByContentModeration
                or LanguageModelResponseStatus.BlockedByPolicy => throw AIException.Refused(),
            LanguageModelResponseStatus.UnsupportedLanguage =>
                throw AIException.Msg("Windows AI doesn't support this language yet."),
            LanguageModelResponseStatus.LanguageMismatch =>
                throw AIException.Msg("Windows AI won't answer in another language than the text's. Choose another provider for this action."),
            LanguageModelResponseStatus.InsufficientVideoRam =>
                throw AIException.Msg("There isn't enough video memory for Windows AI. Close other apps and try again."),
            LanguageModelResponseStatus.BlockedByGameMode =>
                throw AIException.Msg("Windows AI is paused while Game Mode is on."),
            _ => throw AIException.Msg("Windows AI failed" + (result.ExtendedError?.Message is { Length: > 0 } m ? $": {m}" : ".")),
        };
    }

    /// The model stays loaded between actions: loading it takes a moment, and Windows unloads it
    /// itself when memory runs low.
    private async Task<LanguageModel> ModelAsync(CancellationToken ct)
    {
        await _gate.WaitAsync(ct);
        try
        {
            return _model ??= await LanguageModel.CreateAsync().AsTask(ct);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            Log.Error("Windows AI model", e);
            throw AIException.Msg($"Windows AI couldn't load its model: {e.Message}");
        }
        finally
        {
            _gate.Release();
        }
    }

    private async Task ForgetAsync(LanguageModel model)
    {
        await _gate.WaitAsync();
        try
        {
            if (ReferenceEquals(_model, model)) _model = null;
        }
        finally
        {
            _gate.Release();
        }
        try { model.Dispose(); }
        catch (Exception) { /* already gone */ }
    }
}
