using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using HotkeyAI.Core.Providers;
using HotkeyAI.Platform;

namespace HotkeyAI.Views;

public partial class ProvidersPage : UserControl, INotifyPropertyChanged
{
    private AppModel _model = null!;
    private IReadOnlyList<Choice> _providerChoices = [];

    public event PropertyChangedEventHandler? PropertyChanged;

    public ProvidersPage()
    {
        InitializeComponent();
    }

    public AppModel Model => _model;

    /// Windows AI is offered only on a PC that has it.
    public IReadOnlyList<Choice> ProviderChoices
    {
        get => _providerChoices;
        private set
        {
            _providerChoices = value;
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(ProviderChoices)));
        }
    }

    public ProviderState OnDeviceProvider => _model.Providers[ProviderKind.WindowsAI];

    internal void Attach(AppModel model)
    {
        _model = model;
        model.RefreshOnDeviceStatus();
        ProviderChoices = ChoicesFor(model);
        var chatGPT = model.Providers[ProviderKind.ChatGPT];
        // The window is made anew each time it opens: listen only while the page is shown.
        Loaded += (_, _) =>
        {
            model.PropertyChanged += OnModelChanged;
            chatGPT.PropertyChanged += OnChatGPTChanged;
            ShowChatGPTHint();
            if (ProviderChoices.Count != model.ProviderChoices(model.DefaultProvider).Count) ProviderChoices = ChoicesFor(model);
        };
        Unloaded += (_, _) =>
        {
            model.PropertyChanged -= OnModelChanged;
            chatGPT.PropertyChanged -= OnChatGPTChanged;
        };
        DataContext = this;
        ChatGPTModel.Provider = chatGPT;
        ChatGPTModel.SetBinding(ModelPicker.TextProperty, new Binding(nameof(ProviderState.DefaultModel)) { Source = chatGPT });
    }

    // Not on DefaultProvider changes: the list must not be rebuilt while the combo box writes its selection.
    private void OnModelChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(AppModel.HasOnDeviceModel)) ProviderChoices = ChoicesFor(_model);
    }

    private void OnChatGPTChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(ProviderState.Models)) ShowChatGPTHint();
    }

    private void ShowChatGPTHint() => ChatGPTModel.Hint = "Used by actions that don't name a model."
        + (_model.Providers[ProviderKind.ChatGPT].Models is [var first, ..] ? $" Leave empty to use {first.Id}." : "");

    private static List<Choice> ChoicesFor(AppModel model) =>
        model.ProviderChoices(model.DefaultProvider).Select(k => new Choice(k, k.DisplayName())).ToList();

    private async void PrepareOnDevice_Click(object sender, RoutedEventArgs e)
    {
        if (!OnDeviceProvider.IsLoading) await _model.PrepareOnDeviceAsync();
    }

    private async void SignIn_Click(object sender, RoutedEventArgs e) => await _model.ChatGPT.SignInAsync();

    private async void AllowPlan_Click(object sender, RoutedEventArgs e) => await _model.ChatGPT.SignInAsync(requestConsent: true);

    private void CancelSignIn_Click(object sender, RoutedEventArgs e) => _model.ChatGPT.CancelSignIn();

    private async void SignOut_Click(object sender, RoutedEventArgs e) => await _model.ChatGPT.SignOutAsync();

    private void ManageUsage_Click(object sender, RoutedEventArgs e) => WindowInfo.OpenUrl(ChatGPTAuth.ManageUsageUrl);
}
