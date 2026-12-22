import AppKit
import Observation

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var actions: [HotkeyAction] {
        didSet {
            if let data = try? JSONEncoder().encode(actions) {
                UserDefaults.standard.set(data, forKey: Keys.actions)
            }
            // Re-register only when something hotkey-related changed, not on every prompt keystroke.
            if Self.hotkeySignature(oldValue) != Self.hotkeySignature(actions) { registerHotkeys() }
        }
    }

    private static func hotkeySignature(_ actions: [HotkeyAction]) -> [String] {
        actions.map { "\($0.id)|\($0.enabled)|\($0.shortcut?.keyCode ?? 0)|\($0.shortcut?.modifiers ?? 0)" }
    }
    var defaultProvider: ProviderKind {
        didSet {
            UserDefaults.standard.set(defaultProvider.rawValue, forKey: Keys.defaultProvider)
            // Actions that follow the default have moved to another provider: their models don't exist there.
            guard defaultProvider != oldValue,
                  actions.contains(where: { $0.provider == nil && !$0.model.isEmpty }) else { return }
            actions = actions.map { action in
                var action = action
                if action.provider == nil { action.model = "" }
                return action
            }
        }
    }
    /// Default model per provider (keyed by ProviderKind.rawValue).
    var providerModels: [String: String] {
        didSet { UserDefaults.standard.set(providerModels, forKey: Keys.providerModels) }
    }
    var showHUD: Bool {
        didSet {
            UserDefaults.standard.set(showHUD, forKey: Keys.showHUD)
            HUD.shared.enabled = showHUD
        }
    }
    /// While the shortcut recorder is active, global hotkeys are paused so it can capture them.
    var hotkeysSuspended = false {
        didSet { registerHotkeys() }
    }

    private(set) var failedShortcuts: Set<KeyCombo> = []
    private(set) var runningActionName: String?
    private var runningActionID: UUID?
    private var runningTask: Task<Void, Never>?
    var isWorking: Bool { runningActionName != nil }
    private(set) var keyIsSaved: [ProviderKind: Bool] = [:]
    var modelLists: [ProviderKind: [ModelInfo]] = [:]

    let chatGPT = ChatGPTAuth()

    private enum Keys {
        static let actions = "actions.v1"
        /// A copy of saved actions that couldn't all be read, so they aren't lost for good.
        static let unreadableActions = "actions.v1.unreadable"
        // v2: Apple Intelligence became the default; earlier saved choices are not carried over.
        static let defaultProvider = "defaultProvider.v2"
        /// Apple Intelligence was the default without the user choosing it (see initialProvider).
        static let appleWasDefault = "appleWasDefault.v1"
        static let providerModels = "providerModels"
        /// The saved ChatGPT model was checked once (see modelToKeep).
        static let chatGPTModelChecked = "chatGPTModelChecked.v1"
        static let showHUD = "showHUD"
        static let onboarded = "onboarded.v1"
        /// Keys of the built-in actions saved actions have been given (DefaultPrompts.builtIns).
        static let builtInsGiven = "builtInsGiven.v1"
    }

    private init() {
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey: Keys.actions)
        let decoded = data.flatMap(HotkeyAction.decodeList)
        if let data, decoded?.damaged ?? true { defaults.set(data, forKey: Keys.unreadableActions) }
        if let decoded, !(decoded.damaged && decoded.actions.isEmpty) {
            var saved = decoded.actions
            // Built-in actions added in an update reach people who have changed their actions too.
            let given = defaults.stringArray(forKey: Keys.builtInsGiven).map(Set.init) ?? DefaultPrompts.firstBuiltInKeys
            let count = saved.count
            let nowGiven = DefaultPrompts.addNewBuiltIns(to: &saved, given: given)
            if saved.count != count, let data = try? JSONEncoder().encode(saved) {
                defaults.set(data, forKey: Keys.actions)
            }
            defaults.set(nowGiven.sorted(), forKey: Keys.builtInsGiven)
            actions = saved
        } else {
            // Unsaved actions always follow the current defaults.
            actions = DefaultPrompts.defaultActions
            defaults.set(DefaultPrompts.builtIns.map(\.key).sorted(), forKey: Keys.builtInsGiven)
        }
        let provider = Self.initialProvider(saved: defaults.string(forKey: Keys.defaultProvider),
                                            appleAvailable: AppleProvider.isAvailable || AppleProvider.isGettingReady,
                                            appleWasDefault: defaults.bool(forKey: Keys.appleWasDefault))
        defaultProvider = provider
        if provider == .apple { defaults.set(true, forKey: Keys.appleWasDefault) }
        providerModels = defaults.dictionary(forKey: Keys.providerModels) as? [String: String] ?? [:]
        showHUD = defaults.object(forKey: Keys.showHUD) as? Bool ?? true
        for kind in ProviderKind.allCases where kind.usesAPIKey {
            keyIsSaved[kind] = Keychain.string(for: Keychain.apiKeyAccount(kind)) != nil
        }
    }

    /// The provider the user chose; until they choose, Apple Intelligence where this Mac has it
    /// (macOS 26, Apple silicon, turned on), otherwise ChatGPT, as on Windows: its error asks the
    /// user to sign in, which is something they can do, unlike "requires macOS 26".
    /// Once it has been Apple Intelligence it stays so, even when it can't run right now (turned off,
    /// its model downloading): text the user expects to stay on the Mac must not start going to OpenAI.
    nonisolated static func initialProvider(saved: String?, appleAvailable: Bool,
                                            appleWasDefault: Bool = false) -> ProviderKind {
        saved.flatMap(ProviderKind.init(rawValue:)) ?? (appleAvailable || appleWasDefault ? .apple : .chatGPT)
    }

    var isFirstLaunch: Bool { !UserDefaults.standard.bool(forKey: Keys.onboarded) }
    func markOnboarded() { UserDefaults.standard.set(true, forKey: Keys.onboarded) }

    func start() {
        HUD.shared.enabled = showHUD
        registerHotkeys()
    }

    // MARK: Hotkeys

    func registerHotkeys() {
        guard !hotkeysSuspended else {
            HotkeyManager.shared.unregisterAll()
            return
        }
        var seen = Set<KeyCombo>()
        var bindings: [(combo: KeyCombo, handler: () -> Void)] = []
        for action in actions where action.enabled {
            guard let combo = action.shortcut, seen.insert(combo).inserted else { continue }
            let id = action.id
            bindings.append((combo, { [weak self] in self?.perform(actionID: id) }))
        }
        failedShortcuts = HotkeyManager.shared.setBindings(bindings)
    }

    /// Other enabled actions that use the same shortcut as `action`.
    func conflicts(for action: HotkeyAction) -> [HotkeyAction] {
        guard let combo = action.shortcut else { return [] }
        return actions.filter { $0.id != action.id && $0.enabled && $0.shortcut == combo }
    }

    // MARK: Keys & models

    func apiKey(for kind: ProviderKind) -> String? {
        Keychain.string(for: Keychain.apiKeyAccount(kind))
    }

    func setAPIKey(_ key: String?, for kind: ProviderKind) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (trimmed?.isEmpty ?? true) ? nil : trimmed
        Keychain.setString(value, for: Keychain.apiKeyAccount(kind))
        // Read it back: a keychain write can fail, and "Saved in Keychain" must not say otherwise.
        keyIsSaved[kind] = Keychain.string(for: Keychain.apiKeyAccount(kind)) != nil
        modelLists[kind] = nil
    }

    func defaultModel(for kind: ProviderKind) -> String {
        let saved = providerModels[kind.rawValue] ?? ""
        guard saved.isEmpty else { return saved }
        // ChatGPT's models depend on the account, so its first one is the default. It isn't saved:
        // when OpenAI retires it, the next first one takes its place.
        return kind == .chatGPT ? modelLists[kind]?.first?.id ?? "" : kind.builtInModel
    }

    /// Up to 1.0 the first ChatGPT model was saved as if the user had chosen it. Such a choice, and
    /// one that is no longer offered, becomes "no choice"; another model the user did choose.
    nonisolated static func modelToKeep(_ saved: String, offered: [ModelInfo]) -> String {
        saved == offered.first?.id || !offered.contains { $0.id == saved } ? "" : saved
    }

    /// The models belong to the signed-in account: forget them when it changes.
    func signInToChatGPT(requestConsent: Bool = false) async {
        await chatGPT.signIn(requestConsent: requestConsent)
        modelLists[.chatGPT] = nil
        if chatGPT.phase == .signedIn && chatGPT.planUsageGranted { try? await loadModels(for: .chatGPT) }
    }

    func signOutOfChatGPT() async {
        modelLists[.chatGPT] = nil
        await chatGPT.signOut()
    }

    func provider(for kind: ProviderKind) throws -> AIProvider {
        func key() throws -> String {
            guard let key = apiKey(for: kind) else {
                throw AIError.notConfigured("Add your \(kind.shortName) API key in HotkeyAI → Settings → AI Providers.")
            }
            return key
        }
        switch kind {
        case .chatGPT: return ChatGPTProvider(auth: chatGPT)
        case .openAI: return OpenAIKeyProvider(apiKey: try key())
        case .anthropic: return AnthropicProvider(apiKey: try key())
        case .gemini: return GeminiProvider(apiKey: try key())
        case .apple: return AppleProvider()
        }
    }

    func loadModels(for kind: ProviderKind) async throws {
        let models = try await provider(for: kind).listModels()
        modelLists[kind] = models
        if kind == .chatGPT && !models.isEmpty && !chatGPTModelChecked {
            if let saved = providerModels[kind.rawValue], !saved.isEmpty {
                providerModels[kind.rawValue] = Self.modelToKeep(saved, offered: models)
            }
            UserDefaults.standard.set(true, forKey: Keys.chatGPTModelChecked)
        }
    }

    private var chatGPTModelChecked: Bool { UserDefaults.standard.bool(forKey: Keys.chatGPTModelChecked) }

    // MARK: Running actions

    /// Sends `text` through the action's prompt and provider; used by hotkeys and the "Try it" box.
    func transform(_ text: String, with action: HotkeyAction) async throws -> String {
        let kind = action.provider ?? defaultProvider
        if kind == .apple && action.webSearch {
            // The on-device model can't search, and from memory it gets facts wrong.
            throw AIError.notConfigured("“\(action.name)” searches the web, which Apple Intelligence can't do. "
                + "In Settings → Actions, choose ChatGPT, OpenAI, Claude or Gemini for it, or turn off “Search the web”.")
        }
        var model = action.model.trimmingCharacters(in: .whitespaces)
        if model.isEmpty {
            model = defaultModel(for: kind)
            if kind == .chatGPT && (model.isEmpty || !chatGPTModelChecked) {
                do { try await loadModels(for: .chatGPT) } catch where !model.isEmpty { /* the saved model may still work */ }
                model = defaultModel(for: .chatGPT)
            }
        }
        guard !model.isEmpty else {
            throw AIError.notConfigured("Choose a \(kind.shortName) model in Settings → AI Providers.")
        }
        let request: AIRequest
        if kind == .apple {
            let compact = DefaultPrompts.appleRequest(for: action, text: text)
            request = AIRequest(instructions: compact.instructions, input: compact.input,
                                model: model, reasoningEffort: "")
        } else {
            // Searching the web goes with deeper reasoning unless the action sets its own effort.
            request = AIRequest(instructions: DefaultPrompts.instructions(for: action),
                                input: DefaultPrompts.userPayload(for: text),
                                model: model,
                                reasoningEffort: action.webSearch && action.reasoningEffort.isEmpty
                                    ? "high" : action.reasoningEffort,
                                webSearch: action.webSearch)
        }
        let result = try await provider(for: kind).complete(request)
        return kind == .apple ? DefaultPrompts.cleanAppleOutput(result, source: text, action: action) : result
    }

    func perform(actionID: UUID) {
        guard let action = actions.first(where: { $0.id == actionID }) else { return }
        // The same shortcut again while its action runs: stop it.
        if runningActionID == actionID {
            cancelRunningAction()
            return
        }
        perform(action)
    }

    /// Stops the running action. It puts the clipboard back and leaves the text as it was.
    func cancelRunningAction() {
        runningTask?.cancel()
    }

    func perform(_ action: HotkeyAction, delay: TimeInterval = 0) {
        guard !isWorking else {
            HUD.shared.show("Still working on “\(runningActionName ?? "")”. To stop it, press its shortcut again "
                            + "or choose Cancel in the menu.", style: .info, autoHide: 3)
            return
        }
        runningActionName = action.name
        runningActionID = action.id
        runningTask = Task {
            defer {
                runningActionName = nil
                runningActionID = nil
                runningTask = nil
            }
            if delay > 0 { await TextBridge.pause(delay) }
            await run(action)
        }
    }

    private func showCancelled() {
        HUD.shared.show("Cancelled. Your text was not changed.", style: .info)
    }

    /// Puts the result on the clipboard instead of pasting it, and says why.
    private func leaveOnClipboard(_ result: String, because reason: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result, forType: .string)
        HUD.shared.show(reason + " The result is on the clipboard.", style: .info, autoHide: 5)
    }

    private func run(_ action: HotkeyAction) async {
        guard !Task.isCancelled else { return showCancelled() }
        if TextBridge.isTerminal(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) {
            HUD.shared.show("HotkeyAI doesn't work in terminals: there it can't replace the text you typed.",
                            style: .info, autoHide: 4)
            return
        }
        // Don't trust macOS's answer alone: try the copy, and ask for access only if it fails.
        let accessKnown = KeyboardAccess.shared.refresh()
        guard await TextBridge.waitForModifierRelease() else {
            if Task.isCancelled { return showCancelled() }
            HUD.shared.show("Release the shortcut keys to start.", style: .info)
            return
        }
        let sourceApp = NSWorkspace.shared.frontmostApplication
        let sourceWindow = sourceApp.flatMap { TextBridge.frontWindow(of: $0.processIdentifier) }
        var snapshot = PasteboardSnapshot.take()

        guard let capture = await TextBridge.copyText(mode: action.captureMode), !Task.isCancelled else {
            snapshot.restore()
            if Task.isCancelled { return showCancelled() }
            if !accessKnown {
                KeyboardAccess.shared.requestInteractively()
                return
            }
            HUD.shared.show(action.captureMode == .selection ? "Select some text first." : "No text found in the current field.",
                            style: .info)
            return
        }
        let text = capture.text
        if !accessKnown { KeyboardAccess.shared.noteEventsWork() }
        // The pasteboard as the copy left it. The AI can take minutes, and the user may copy
        // something else meanwhile: that, not the older snapshot, is what to leave on the pasteboard.
        let copied = NSPasteboard.general.changeCount
        HUD.shared.show(action.webSearch ? "\(action.name): searching the web…" : "\(action.name)…", style: .progress)

        do {
            let result = try await transform(text, with: action)
            try Task.checkCancellation()
            if capture.afterSelectAll && TextBridge.lateWholeFieldCopy(since: copied, captured: text) {
                leaveOnClipboard(result, because: "The app was slow to copy, so nothing was replaced.")
                return
            }
            if TextBridge.userCopied(since: copied, besides: text) { snapshot = PasteboardSnapshot.take() }
            // Don't paste into another app or window; tabs inside one window can't be told apart.
            let sameApp = NSWorkspace.shared.frontmostApplication?.processIdentifier == sourceApp?.processIdentifier
            let sameWindow = sourceWindow == nil
                || sourceApp.flatMap { TextBridge.frontWindow(of: $0.processIdentifier) } == sourceWindow
            guard sameApp && sameWindow else {
                leaveOnClipboard(result, because: "The active window changed, so nothing was replaced.")
                return
            }
            await TextBridge.paste(result)
            snapshot.restore()
            HUD.shared.show("Done", style: .success, autoHide: 1.0)
        } catch {
            if !TextBridge.userCopied(since: copied, besides: text) { snapshot.restore() }
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                return showCancelled()
            }
            HUD.shared.show(friendlyMessage(for: error) + " Your text was not changed.", style: .error)
        }
    }
}
