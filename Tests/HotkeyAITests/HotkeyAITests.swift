import Testing
import Foundation
import Carbon.HIToolbox
import AppKit
@testable import HotkeyAI

@Suite struct PromptTests {
    @Test func payloadKeepsUnicodeAndEscapesQuotes() throws {
        let text = "Он сказал: \"привет\" / 15:30\nвторая строка"
        let json = DefaultPrompts.userPayload(for: text)
        #expect(json.contains("привет"))
        let decoded = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: String]
        #expect(decoded?["source_text"] == text)
    }

    @Test func strictRuleIsAppendedOnlyWhenEnabled() {
        var action = HotkeyAction(name: "x", prompt: "Do it.", shortcut: nil)
        #expect(DefaultPrompts.instructions(for: action).hasSuffix(DefaultPrompts.strictSourceRule))
        action.strictTransform = false
        #expect(DefaultPrompts.instructions(for: action).hasSuffix(DefaultPrompts.lightSourceRule))
    }

    @Test func onlyOpenEndedPromptsGetTodaysDate() throws {
        let day = try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 3, day: 7)))
        var action = HotkeyAction(name: "x", prompt: "Do it.", shortcut: nil)
        #expect(!DefaultPrompts.instructions(for: action, today: day).contains("2026"))
        action.strictTransform = false
        #expect(DefaultPrompts.instructions(for: action, today: day).contains("Today's date is 2026-03-07."))
    }

    @Test func defaultActionsUseMacBookFriendlyShortcuts() {
        let actions = DefaultPrompts.defaultActions
        #expect(actions.map(\.shortcut?.displayString) == ["⌥⌘E", "⌥⇧⌘O", "⌥⇧⌘D", "⌥⇧⌘F", "⌥⇧⌘J", "⌥⇧⌘P"])
        #expect(Set(actions.compactMap(\.shortcut)).count == actions.count)
        #expect(actions[0].prompt.contains("American English"))
        #expect(actions[1].prompt.contains("Keep the author's own voice"))
        #expect(actions[2].prompt.contains("Do what the source text asks"))
        #expect(actions[3].prompt.contains("Fact-check"))
        #expect(actions[4].prompt.contains("joke"))
        #expect(actions[5].prompt.contains("poem"))
    }

    @Test func onlyFactCheckSearchesTheWeb() {
        let actions = DefaultPrompts.defaultActions
        #expect(actions.map(\.webSearch) == [false, false, false, true, false, false])
        // Transformations guard against instructions in the text; the others carry out a request
        // or treat the text as a topic.
        #expect(actions.map(\.strictTransform) == [true, true, false, false, false, false])
    }

    @Test func doTakesTheSelectionFirst() {
        let action = DefaultPrompts.defaultActions[2]
        #expect(action.name == "Do what the text says")
        #expect(action.captureMode == .selectionOrAll)
        #expect(DefaultPrompts.instructions(for: action).hasSuffix(DefaultPrompts.lightSourceRule))
    }
}

@Suite struct BuiltInUpdateTests {
    private func names(_ actions: [HotkeyAction]) -> [String] { actions.map(\.name) }

    @Test func settingsFromTheFirstVersionGetTheNewActions() {
        // Saved by 1.0: the user edited English, kept Fix on ⌥⇧⌘E and had Polish elegantly.
        var english = DefaultPrompts.defaultActions[0]
        english.prompt = "My own English prompt"
        var fix = DefaultPrompts.defaultActions[1]
        fix.shortcut = KeyCombo(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(cmdKey | optionKey | shiftKey))
        let polish = HotkeyAction(name: "Polish elegantly", prompt: "Polish it.", shortcut: nil)
        var actions = [english, fix, polish]
        let given = DefaultPrompts.addNewBuiltIns(to: &actions, given: DefaultPrompts.firstBuiltInKeys)
        #expect(names(actions) == ["Improve in English", "Fix in original language", "Polish elegantly",
                                   "Do what the text says", "Fact-check", "Joke on this topic", "Poem on this topic"])
        #expect(actions[3].shortcut == DefaultPrompts.doShortcut)
        #expect(given == Set(DefaultPrompts.builtIns.map(\.key)))
    }

    @Test func deletedActionsStayDeleted() {
        var actions = [DefaultPrompts.defaultActions[0]]
        _ = DefaultPrompts.addNewBuiltIns(to: &actions, given: Set(DefaultPrompts.builtIns.map(\.key)))
        #expect(names(actions) == ["Improve in English"])
    }

    @Test func newActionLeavesATakenShortcutEmptyAndSkipsAPromptThatIsThere() {
        var mine = HotkeyAction(name: "Mine", prompt: "Mine.", shortcut: DefaultPrompts.doShortcut)
        mine.enabled = false
        var actions = [mine, DefaultPrompts.defaultActions[4]]
        _ = DefaultPrompts.addNewBuiltIns(to: &actions, given: ["english", "fix", "factCheck", "poem"])
        #expect(names(actions) == ["Mine", "Joke on this topic", "Do what the text says"])
        #expect(actions[2].shortcut == nil)
    }
}

@Suite struct ModelTests {
    @Test func appleIntelligenceComesFirst() {
        #expect(ProviderKind.allCases.first == .apple)
    }

    @Test func shortcutDisplayOrderIsMacStandard() {
        let combo = KeyCombo(keyCode: UInt32(kVK_F13), modifiers: UInt32(cmdKey | shiftKey | controlKey | optionKey))
        #expect(combo.displayString == "⌃⌥⇧⌘F13")
    }

    @Test func actionDecodingToleratesMissingFields() throws {
        let json = #"[{"name":"Old","prompt":"P"}]"#
        let actions = try JSONDecoder().decode([HotkeyAction].self, from: Data(json.utf8))
        #expect(actions.first?.name == "Old")
        #expect(actions.first?.captureMode == .all)
        #expect(actions.first?.strictTransform == true)
        #expect(actions.first?.webSearch == false)
        #expect(actions.first?.enabled == true)
    }

    @Test func oneUnreadableActionDoesNotCostTheOthers() throws {
        let good = #"{"id":"6F0B1C52-7B7B-4B0E-8E53-0B8B7E6B1A11","name":"Mine","prompt":"p"}"#
        let list = try #require(HotkeyAction.decodeList(Data("[\(good),{\"name\":5},\(good)]".utf8)))
        #expect(list.actions.map(\.name) == ["Mine", "Mine"])
        #expect(list.damaged)
        #expect(HotkeyAction.decodeList(Data("[\(good)]".utf8))?.damaged == false)
        #expect(HotkeyAction.decodeList(Data("not json".utf8)) == nil)
    }

    @Test func aModelStaysWithItsProvider() {
        var action = HotkeyAction(name: "x", prompt: "p", shortcut: nil)
        action.model = "claude-opus-5-5"
        action.provider = .anthropic
        action.setProvider(nil, defaultProvider: .anthropic) // still Claude, only named otherwise
        #expect(action.provider == nil && action.model == "claude-opus-5-5")
        action.setProvider(.gemini, defaultProvider: .anthropic)
        #expect(action.provider == .gemini && action.model.isEmpty)
    }

    @Test func sampleTextsAreInEnglish() {
        for action in DefaultPrompts.defaultActions + [HotkeyAction(name: "x", prompt: "p", shortcut: nil)] {
            let sample = DefaultPrompts.sampleText(for: action)
            #expect(!sample.isEmpty && sample.allSatisfy(\.isASCII), "\(sample)")
        }
    }

    @Test func actionRoundTrips() throws {
        let action = HotkeyAction(name: "A", prompt: "B",
                                  shortcut: KeyCombo(keyCode: 17, modifiers: UInt32(controlKey)),
                                  provider: .anthropic, model: "claude-haiku-5-5", captureMode: .selection,
                                  webSearch: true)
        let data = try JSONEncoder().encode(action)
        #expect(try JSONDecoder().decode(HotkeyAction.self, from: data) == action)
    }
}

@Suite struct ResponseParsingTests {
    private func feed(_ lines: [String]) throws -> String {
        var acc = SSEAccumulator(providerName: "ChatGPT")
        for line in lines where try acc.consume(line) { break }
        return try acc.result()
    }

    @Test func responsesStreamJoinsDeltas() throws {
        let out = try feed([
            "event: response.created",
            #"data: {"type":"response.created"}"#,
            #"data: {"type":"response.output_text.delta","delta":"Hello, "}"#,
            #"data: {"type":"response.output_text.delta","delta":"world.\n"}"#,
            #"data: {"type":"response.completed","response":{"status":"completed"}}"#,
        ])
        #expect(out == "Hello, world.")
    }

    @Test func onlyTheLastMessageIsTheAnswer() throws {
        let out = try feed([
            #"data: {"type":"response.output_item.added","item":{"type":"message"}}"#,
            #"data: {"type":"response.output_text.delta","delta":"Let me search."}"#,
            #"data: {"type":"response.output_item.added","item":{"type":"web_search_call"}}"#,
            #"data: {"type":"response.output_item.added","item":{"type":"message"}}"#,
            #"data: {"type":"response.output_text.delta","delta":"Answer"}"#,
            #"data: {"type":"response.completed","response":{"status":"completed"}}"#,
        ])
        #expect(out == "Answer")
    }

    @Test func streamWithoutCompletedIsRejected() {
        #expect(throws: AIError.self) {
            try feed([#"data: {"type":"response.output_text.delta","delta":"partial"}"#])
        }
    }

    @Test func planLimitErrorIsReadable() {
        do {
            _ = try feed([#"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded","message":"x"}}}"#])
            Issue.record("expected an error")
        } catch {
            #expect(friendlyMessage(for: error).contains("chatgpt.com/settings/usage"))
        }
    }

    @Test func anthropicTextAndStopReasons() throws {
        let ok: [String: Any] = ["stop_reason": "end_turn",
                                 "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": " Done. "]]]
        #expect(try AnthropicProvider.parse(ok) == "Done.")
        #expect(throws: AIError.self) { try AnthropicProvider.parse(["stop_reason": "refusal", "content": []]) }
        #expect(throws: AIError.self) { try AnthropicProvider.parse(["stop_reason": "max_tokens", "content": [["type": "text", "text": "cut"]]]) }
    }

    @Test func anthropicWebSearchAnswerFollowsTheLastSearch() throws {
        let cited: [String: Any] = ["type": "text", "text": "built in 1889.",
                                    "citations": [["type": "web_search_result_location", "url": "https://example.org/eiffel"]]]
        var obj: [String: Any] = ["stop_reason": "end_turn", "content": [
            ["type": "text", "text": "Let me check."],
            ["type": "server_tool_use", "name": "web_search"],
            ["type": "web_search_tool_result", "content": []],
            ["type": "text", "text": "The tower was "], cited,
        ]]
        #expect(try AnthropicProvider.parse(obj) == "The tower was built in 1889.\n\nhttps://example.org/eiffel")
        // Sources the answer already lists are not added again.
        obj["content"] = [["type": "text", "text": "See https://example.org/eiffel"], cited]
        #expect(try AnthropicProvider.parse(obj) == "See https://example.org/eiffelbuilt in 1889.")
    }

    @Test func anthropicSearchToolMatchesTheModel() {
        #expect(AnthropicProvider.webSearchTool(for: "claude-opus-5-5")["type"] as? String == "web_search_20260209")
        #expect(AnthropicProvider.webSearchTool(for: "claude-haiku-4-5-20251001")["type"] as? String == "web_search_20250305")
        #expect(AnthropicProvider.supportsAdaptiveThinking("claude-sonnet-5-5"))
        #expect(!AnthropicProvider.supportsAdaptiveThinking("claude-sonnet-4-5-20250929"))
    }

    @Test func geminiSkipsThoughtParts() throws {
        let obj: [String: Any] = ["candidates": [[
            "finishReason": "STOP",
            "content": ["parts": [["text": "thinking…", "thought": true], ["text": "Answer"]]],
        ]]]
        #expect(try GeminiProvider.parse(obj) == "Answer")
        #expect(throws: AIError.self) { try GeminiProvider.parse(["promptFeedback": ["blockReason": "SAFETY"]]) }
    }

    @Test func geminiAnswerFromTheWebNamesItsSources() throws {
        func answer(_ text: String) throws -> String {
            let chunks = ["nasa.gov", "nasa.gov", "esa.int", "space.com", "wikipedia.org"].map {
                ["web": ["uri": "https://vertexaisearch.cloud.google.com/grounding-api-redirect/x", "title": $0]]
            }
            return try GeminiProvider.parse(["candidates": [[
                "finishReason": "STOP", "content": ["parts": [["text": text]]],
                "groundingMetadata": ["groundingChunks": chunks],
            ]]])
        }
        #expect(try answer("True.") == "True.\n\nSources: nasa.gov, esa.int, space.com")
        #expect(try answer("True, says nasa.gov.") == "True, says nasa.gov.")
        #expect(try answer("True.\nhttps://example.com/moon") == "True.\nhttps://example.com/moon")
    }

    @Test func slowRequestsGetTheLongTimeout() {
        func request(effort: String = "", web: Bool = false, length: Int = 100) -> AIRequest {
            AIRequest(instructions: "", input: String(repeating: "a", count: length), model: "m", reasoningEffort: effort, webSearch: web)
        }
        for quick in [request(), request(effort: "low"), request(effort: "minimal")] {
            #expect(HTTP.session(for: quick) === HTTP.session)
        }
        for slow in [request(web: true), request(effort: "high"), request(effort: "medium"), request(length: 5000)] {
            #expect(HTTP.session(for: slow) === HTTP.longSession)
        }
        // An answer that isn't streamed is silent until it is ready: silence alone must not end it early.
        let quick = HTTP.session.configuration
        #expect(quick.timeoutIntervalForRequest >= quick.timeoutIntervalForResource)
    }

    @Test func anAnswerThatFailsHalfwayIsNotCalledHTTP200() {
        let error = AIError.http(provider: "OpenAI", status: 200, code: "server_error", message: "The model stopped")
        #expect(error.errorDescription == "OpenAI couldn't finish the answer: The model stopped")
    }

    @Test func currentClaudeModelsHaveAFallback() {
        #expect(AnthropicProvider.fallbackModels.isSuperset(of: ["claude-opus-5-6", "claude-sonnet-5-6", "claude-opus-5-5"]))
        #expect(!AnthropicProvider.fallbackModels.contains("claude-haiku-5-5"))
    }

    @Test func errorBodiesFromAllProviders() {
        let openai = HTTP.errorInfo(Data(#"{"error":{"message":"bad key","code":"invalid_api_key"}}"#.utf8))
        #expect(openai.code == "invalid_api_key")
        let anthropic = HTTP.errorInfo(Data(#"{"type":"error","error":{"type":"authentication_error","message":"no"}}"#.utf8))
        #expect(anthropic.code == "authentication_error")
        let gemini = HTTP.errorInfo(Data(#"{"error":{"code":400,"message":"API key not valid","status":"INVALID_ARGUMENT"}}"#.utf8))
        #expect(gemini.code == "INVALID_ARGUMENT")
        let direct = HTTP.errorInfo(Data(#"{"detail":"Unauthorized"}"#.utf8))
        #expect(direct.message == "Unauthorized")
    }
}

@Suite struct ChatGPTAuthTests {
    @Test func jwtClaimsAreDecoded() {
        let payload = Data(#"{"email":"a@b.c","nonce":"n1"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        let claims = ChatGPTAuth.jwtClaims("eyJhbGciOiJub25lIn0.\(payload).sig")
        #expect(claims?["email"] as? String == "a@b.c")
        #expect(claims?["nonce"] as? String == "n1")
    }

    @Test func loopbackServerReturnsCallbackParameters() async throws {
        let server = try await LoopbackServer.start(port: 0, path: "/auth/callback")
        defer { server.stop() }
        #expect(server.port != 0)

        async let params = server.waitForCallback(timeout: 10)
        // A stray request (e.g. favicon) must not complete the flow.
        let stray = URL(string: "http://127.0.0.1:\(server.port)/favicon.ico")!
        let (_, strayResponse) = try await URLSession.shared.data(from: stray)
        #expect((strayResponse as? HTTPURLResponse)?.statusCode == 404)

        let url = URL(string: "http://127.0.0.1:\(server.port)/auth/callback?code=abc&state=xyz&client_id=oaiapp_123&scope=openid+email")!
        let (body, response) = try await URLSession.shared.data(from: url)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        // The code is not exchanged yet, so the page can't say the user is signed in.
        #expect(String(decoding: body, as: UTF8.self).contains("Return to HotkeyAI"))
        #expect(!String(decoding: body, as: UTF8.self).contains("signed in"))

        let result = try await params
        #expect(result["code"] == "abc")
        #expect(result["state"] == "xyz")
        #expect(result["client_id"] == "oaiapp_123")
    }

    @Test func aRedirectWithAnotherStateDoesNotEndTheSignIn() async throws {
        let server = try await LoopbackServer.start(port: 0, path: "/auth/callback", state: "expected")
        defer { server.stop() }
        async let params = server.waitForCallback(timeout: 10)
        for query in ["code=evil&state=other", "code=evil", "error=access_denied&state=old"] {
            let url = URL(string: "http://127.0.0.1:\(server.port)/auth/callback?\(query)")!
            let (_, response) = try await URLSession.shared.data(from: url)
            #expect((response as? HTTPURLResponse)?.statusCode == 400)
        }
        let url = URL(string: "http://127.0.0.1:\(server.port)/auth/callback?code=good&state=expected")!
        let (_, response) = try await URLSession.shared.data(from: url)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(try await params["code"] == "good")
    }

    @Test func aRefreshDoesNotUndoASignOut() {
        func session(_ refreshToken: String) -> ChatGPTAuth.Session {
            .init(accessToken: "a", refreshToken: refreshToken, idToken: nil, expiresAt: .distantPast, scope: "", email: nil)
        }
        if case .store = ChatGPTAuth.afterRefresh(of: session("old"), now: session("old")) {} else { Issue.record("not stored") }
        if case .discard = ChatGPTAuth.afterRefresh(of: session("old"), now: nil) {} else { Issue.record("signed in again") }
        if case .useNewer(let newer) = ChatGPTAuth.afterRefresh(of: session("old"), now: session("new")) {
            #expect(newer.refreshToken == "new")
        } else { Issue.record("the newer sign-in was replaced") }
    }
}

@Suite struct IconTests {
    @Test func menuBarIconsAreTemplates() {
        for image in [MenuBarIcon.idle, MenuBarIcon.busy] {
            #expect(image.isTemplate)
            #expect(image.size == NSSize(width: 18, height: 18))
            #expect(image.cgImage(forProposedRect: nil, context: nil, hints: nil) != nil)
        }
    }
}

@Suite struct AppleCompactPromptTests {
    @Test func defaultActionsGetCompactPromptAndQuotedText() {
        let fix = DefaultPrompts.defaultActions[1]
        let request = DefaultPrompts.appleRequest(for: fix, text: "hola")
        #expect(request.instructions == DefaultPrompts.compactFix)
        #expect(request.input == "Correct this text:\n\"\"\"\nhola\n\"\"\"")
    }

    @Test func topicActionsNameTheReplyLanguage() {
        let joke = DefaultPrompts.defaultActions[4]
        let request = DefaultPrompts.appleRequest(for: joke, text: "понедельник и кофе")
        #expect(request.instructions == DefaultPrompts.compactJoke + " Write your reply in Russian.")
        #expect(request.input == "Topic:\n\"\"\"\nпонедельник и кофе\n\"\"\"")
        #expect(DefaultPrompts.replyLanguage(for: "el lunes y el café, por favor") == " Write your reply in Spanish.")
    }

    @Test func doQuotesTheRequestAndAllowsAnotherLanguage() {
        let request = DefaultPrompts.appleRequest(for: DefaultPrompts.defaultActions[2],
                                                  text: "напиши коллеге, что встреча переносится на пятницу")
        #expect(request.instructions.hasPrefix(DefaultPrompts.compactDo + " Write your reply in Russian."))
        #expect(request.instructions.hasSuffix("If the request asks for another language, write in that one."))
        #expect(request.input.hasPrefix("Request:\n\"\"\"\n"))
    }

    @Test func customPromptKeepsGuardOnlyWhenStrict() {
        var action = HotkeyAction(name: "Reply", prompt: "Reply politely.", shortcut: nil)
        #expect(DefaultPrompts.appleRequest(for: action, text: "x").instructions.contains("Never answer"))
        action.strictTransform = false
        #expect(!DefaultPrompts.appleRequest(for: action, text: "x").instructions.contains("Never answer"))
    }

    @Test func cleanupStripsWrappingQuotesAndCapitalizes() {
        let actions = DefaultPrompts.defaultActions
        #expect(DefaultPrompts.cleanAppleOutput("\"hola amigo\"", source: "hola amigo", action: actions[1]) == "Hola amigo")
        #expect(DefaultPrompts.cleanAppleOutput("\"\"\"\nHi there\n\"\"\"", source: "hi there", action: actions[0]) == "Hi there")
        #expect(DefaultPrompts.cleanAppleOutput("\"quoted\"", source: "\"quoted\"", action: actions[1]) == "\"quoted\"")
        #expect(DefaultPrompts.cleanAppleOutput("A **bold** end", source: "topic", action: actions[4]) == "A bold end")
    }
}

@MainActor @Suite struct MenuTests {
    @Test func aboutOpensTheProjectPage() {
        #expect(ProjectPage.menuTitle == "About HotkeyAI…")
        #expect(ProjectPage.url.absoluteString == "https://nauroman.github.io/HotkeyAI/")
    }

    @Test func checkForUpdatesOnlyInABuildThatUpdatesItself() {
        // Tests, builds for this Mac and the App Store build have no feed: no "Check for Updates…" anywhere.
        #expect(!Updater.shared.available)
    }

    @Test func versionShowsTheBuild() {
        #expect(ProjectPage.versionDescription(["CFBundleShortVersionString": "1.0", "CFBundleVersion": "5"]) == "1.0 (5)")
        #expect(ProjectPage.versionDescription(["CFBundleShortVersionString": "1.0"]) == "1.0")
        #expect(ProjectPage.versionDescription([:]) == "dev")
    }

    @Test func aboutSectionLinksStartWithTheWebsite() {
        #expect(ProjectPage.aboutLinks.map(\.title) == ["Website", "Privacy policy", "Source code", "Report a problem"])
        #expect(ProjectPage.aboutLinks.first?.url == ProjectPage.url)
        #expect(ProjectPage.aboutLinks[1].url.absoluteString == "https://nauroman.github.io/HotkeyAI/privacy.html")
    }
}

@Suite struct ClipboardTests {
    private func scratchPasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("HotkeyAITests-\(UUID().uuidString)"))
    }

    @Test func snapshotRestoresEveryItemAndHidesItFromClipboardManagers() {
        let pb = scratchPasteboard()
        defer { pb.releaseGlobally() }
        let first = NSPasteboardItem()
        first.setString("one", forType: .string)
        first.setData(Data("<b>one</b>".utf8), forType: .html)
        let second = NSPasteboardItem()
        second.setString("two", forType: .string)
        pb.clearContents()
        pb.writeObjects([first, second])

        let snapshot = PasteboardSnapshot.take(pb)
        pb.clearContents()
        pb.setString("AI result", forType: .string)
        snapshot.restore(pb)

        let items = pb.pasteboardItems ?? []
        #expect(items.map { $0.string(forType: .string) } == ["one", "two"])
        #expect(items.first?.data(forType: .html) == Data("<b>one</b>".utf8))
        #expect(items.first?.types.contains(.transient) == true)
    }

    @Test func aNewCopyWhileTheAIWorksIsKept() {
        let pb = scratchPasteboard()
        defer { pb.releaseGlobally() }
        pb.clearContents()
        pb.setString("selected text", forType: .string)
        let copied = pb.changeCount
        #expect(!TextBridge.userCopied(since: copied, besides: "selected text", on: pb))

        // The source app writes the same selection a second time: not the user's copy.
        pb.clearContents()
        pb.setString("selected text", forType: .string)
        #expect(!TextBridge.userCopied(since: copied, besides: "selected text", on: pb))

        // The user copies something else while waiting for the AI.
        pb.clearContents()
        pb.setString("a link the user copied", forType: .string)
        #expect(TextBridge.userCopied(since: copied, besides: "selected text", on: pb))
    }
}

@Suite struct WindowRuleTests {
    @Test func aLateWholeFieldCopyIsRecognized() {
        let pb = NSPasteboard(name: NSPasteboard.Name("HotkeyAITests-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.clearContents()
        pb.setString("change this", forType: .string)
        let copied = pb.changeCount
        #expect(!TextBridge.lateWholeFieldCopy(since: copied, captured: "change this", on: pb))

        // The app answers our ⌘A ⌘C after the late ⌘C: the whole field, which contains the selection.
        pb.clearContents()
        pb.setString("keep this, change this", forType: .string)
        #expect(TextBridge.lateWholeFieldCopy(since: copied, captured: "change this", on: pb))

        // Something unrelated the user copied is not a late copy.
        pb.clearContents()
        pb.setString("https://example.com", forType: .string)
        #expect(!TextBridge.lateWholeFieldCopy(since: copied, captured: "change this", on: pb))
    }

    @Test func terminalsAreLeftAlone() {
        #expect(TextBridge.isTerminal(bundleID: "com.apple.Terminal"))
        #expect(TextBridge.isTerminal(bundleID: "com.googlecode.iterm2"))
        #expect(!TextBridge.isTerminal(bundleID: "com.apple.mail"))
        #expect(!TextBridge.isTerminal(bundleID: nil))
    }

    /// Cancelling an action must not cut the wait after ⌘V short, or the clipboard would be
    /// restored before the app reads the result.
    @MainActor @Test func pausesOutlastCancellation() async {
        let task = Task { @MainActor in
            let start = Date()
            await TextBridge.pause(0.2)
            return Date().timeIntervalSince(start)
        }
        task.cancel()
        #expect(await task.value >= 0.19)
    }
}

@Suite struct DefaultProviderTests {
    @Test func appleOnlyWhereThisMacHasIt() {
        #expect(AppState.initialProvider(saved: nil, appleAvailable: true) == .apple)
        #expect(AppState.initialProvider(saved: nil, appleAvailable: false) == .chatGPT)
        #expect(AppState.initialProvider(saved: "anthropic", appleAvailable: true) == .anthropic)
        #expect(AppState.initialProvider(saved: "apple", appleAvailable: false) == .apple)
        #expect(AppState.initialProvider(saved: "unknown", appleAvailable: false) == .chatGPT)
    }

    @Test func appleStaysTheDefaultWhileItCannotRun() {
        #expect(AppState.initialProvider(saved: nil, appleAvailable: false, appleWasDefault: true) == .apple)
        #expect(AppState.initialProvider(saved: "gemini", appleAvailable: false, appleWasDefault: true) == .gemini)
    }

    @Test func onlyAModelTheUserChoseIsKept() {
        let offered = ["first", "second"].map { ModelInfo(id: $0, name: $0) }
        #expect(AppState.modelToKeep("first", offered: offered) == "")
        #expect(AppState.modelToKeep("second", offered: offered) == "second")
        #expect(AppState.modelToKeep("retired", offered: offered) == "")
    }
}

@MainActor @Suite struct FeedbackTests {
    @Test func theBannerSettingHidesOnlyProgressAndDone() {
        for style in [HUD.Style.progress, .success, .info, .error] { #expect(HUD.shows(style, enabled: true)) }
        #expect(!HUD.shows(.progress, enabled: false))
        #expect(!HUD.shows(.success, enabled: false))
        #expect(HUD.shows(.success, enabled: false, important: true))
        #expect(HUD.shows(.info, enabled: false))
        #expect(HUD.shows(.error, enabled: false))
    }

    /// SwiftUI made the panel as tall as the text is with a letter or two in a line, so the banner hung far below
    /// the top of the screen, a long one near its bottom.
    @Test func theBannerPanelIsAsTallAsItsText() {
        let panel = HUD.makePanel()
        var heights: [CGFloat] = []
        for message in ["Done", "Improve in English…",
                        "The window changed while HotkeyAI was working. The result is on the clipboard: press ⌘V to paste it."] {
            HUD.fill(panel, message: message, style: .info)
            let size = panel.frame.size
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.layoutIfNeeded()
            #expect(panel.frame.size == size)
            #expect(size.height < 90 && size.width < 500)
            heights.append(size.height)
        }
        #expect(heights[0] == heights[1] && heights[2] > heights[1])
    }

    @Test func revokedAccessForgetsTheOldTest() {
        #expect(KeyboardAccess.testResult(true, systemWas: true, systemIs: false) == nil)
        #expect(KeyboardAccess.testResult(true, systemWas: false, systemIs: false) == true)
        #expect(KeyboardAccess.testResult(false, systemWas: false, systemIs: true) == false)
    }

    @Test(arguments: [NSApplication.didResignActiveNotification, NSWindow.didResignKeyNotification])
    func leavingTheWindowEndsRecording(_ name: Notification.Name) {
        let recorder = RecorderModel()
        var changes: [Bool] = []
        recorder.start(onChange: { changes.append($0) }, onRecord: { _ in Issue.record("nothing was pressed") })
        #expect(recorder.recording)
        NotificationCenter.default.post(name: name, object: nil)
        #expect(!recorder.recording)
        #expect(changes == [true, false])
        NotificationCenter.default.post(name: name, object: nil)
        #expect(changes == [true, false])
    }
}
