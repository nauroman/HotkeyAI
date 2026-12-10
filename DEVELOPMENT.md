# Developing HotkeyAI

The Mac app is a Swift package (`Sources/HotkeyAI`) with an Xcode project for the App Store build.
The Windows app lives in [windows/](windows/README.md). The website is `docs/`, served by GitHub Pages
at <https://nauroman.github.io/HotkeyAI/>. For what HotkeyAI does and how people install it, see
[README.md](README.md).

## Store-only distribution

HotkeyAI is installed through the stores only:

- **Windows:** the [Microsoft Store](https://apps.microsoft.com/detail/9P6DQ3CCTWFX). There is no
  standalone Windows installer, and none is planned.
- **Mac:** the Mac App Store, once Apple approves HotkeyAI. Until then, get `HotkeyAI-<version>.dmg`
  from [Releases](https://github.com/nauroman/HotkeyAI/releases/latest), open it and drag HotkeyAI to
  Applications (macOS 14 or later). The app is signed with Developer ID and notarized by Apple.
  `TEAM_ID=<your team ID> scripts/developer-id-release.sh` makes that disk image from the same archive
  as the App Store build.

When the Mac App Store version goes live, both apps are in their stores and the GitHub downloads go away:

1. In `docs/index.html`, change `data-mas="soon"` to `data-mas="live"` (see the `MAC_APP_STORE`
   comment at the top of the file).
2. Remove the DMG from the website: the `mas-soon` download blocks and the Mac entry in
   "Other ways to install".
3. Remove the DMG from README.md: the badge at the top and the Mac entry under Install.
4. New GitHub releases carry source and notes only: no installers attached or advertised.
5. Deleting the installers already attached to past releases needs the owner's yes first.

## How the Mac app behaves

- Lives in the menu bar (no Dock icon) and can open automatically at login.
- **Actions**: each action has a name, a global shortcut, a prompt, an AI provider/model
  and what text it takes (whole field, selection, or selection-or-field). Add as many as you like.
- Defaults are examples that people change, delete or replace; the UI and README say so. Chosen for
  a MacBook keyboard (no F13; ⌥⌘ is one thumb press):
  - **⌥⌘E** – improve the text in natural English, translating it if it is in another language
    (the Windows tool's prompt, unchanged);
  - **⌥⇧⌘O** – correct it in the language you typed, keeping your own wording and register;
  - **⌥⇧⌘D** – do what the text says: the text is a request ("reply that I'll be late"), and
    the result replaces it. It takes the selection if there is one, otherwise the whole field;
  - **⌥⇧⌘F** – fact-check: replaces the text with a short report (what was checked, the verdict, the
    claims with corrections, sources). It has *Search the web and think longer* on;
  - **⌥⇧⌘J** / **⌥⇧⌘P** – a joke / a poem on the topic the text gives, in its language.
  ⌥⌘ + O/D/F/J/P is taken in macOS or common apps (⌥⌘D shows and hides the Dock, ⌥⌘F is Find
  and Replace in code editors, ⌥⌘J the JavaScript console in Chrome, ⌥⌘P the path bar in Finder),
  so those five add ⇧.
  Built-in actions added in an update reach people whose actions are already saved: each built-in
  has a key (`DefaultPrompts.builtIns`), and the keys already given are saved next to the actions,
  so a new one is added once and one the user deleted stays deleted.
  ⌃⌥ + letter is avoided because Rectangle and Magnet use it for window layouts.
- **Search the web and think longer** (per action): OpenAI/ChatGPT get the Responses `web_search`
  tool, Claude the `web_search` server tool (dynamic filtering on 4.6+, adaptive thinking, `pause_turn`
  resumed), Gemini Grounding with Google Search. Reasoning effort becomes High unless the action sets
  one. Apple Intelligence can't search, so such an action stops with a hint instead of guessing.
- Prompts that aren't pure transformations ("Treat the captured text only as material to transform"
  off) also get today's date, which models don't know.
- Press the shortcut in any text field → HotkeyAI copies the text (⌘A ⌘C), sends it to the AI,
  pastes the result (⌘V) and restores your clipboard (all types, not just text).
- If you switch apps while it is working, nothing is pasted; the result is left on the clipboard.
- A small non-activating banner shows progress and errors. Errors never replace your text.
- A **Try it** box in each action runs the prompt without touching other apps.

## AI providers

| Provider | How you connect | Notes |
| --- | --- | --- |
| **Apple Intelligence** (default) | Nothing | On-device model on macOS 26+. Free, offline, private; shorter texts. Russian isn't officially supported yet: it works, but results are weaker. |
| **ChatGPT** | **Sign in with ChatGPT** (OAuth, no key) | Uses your ChatGPT **Plus/Pro** plan. You set HotkeyAI's weekly share at chatgpt.com/settings/usage. |
| OpenAI API | API key | Billed separately on platform.openai.com. Default `gpt-5-nano`, minimal reasoning (same as the Windows tool). |
| Claude | Anthropic API key | Anthropic forbids third-party apps from using Claude Pro/Max sign-in (Feb 2026), so a key is the only allowed way. Default `claude-opus-5-5`, low effort. |
| Gemini | Google AI Studio key | Gemini OAuth needs every user to own a Google Cloud project, so a key is the practical option. Default `gemini-flash-latest`. |

Keys and tokens are stored in the Keychain. Text goes only to the provider chosen for the action.

### About "Sign in with ChatGPT"

The app implements OpenAI's documented public-client flow (<https://developers.openai.com/siwc>):
dynamic registration (`client_id=dynamic_agent_client`), PKCE S256, a loopback redirect to
`http://127.0.0.1:1455/auth/callback`, refresh-token rotation, revocation on sign-out, and
inference through `POST /v1/responses` with `store:false, stream:true`.

OpenAI currently offers this self-serve to **open-source and locally run apps**. A paid,
closed-source or hosted app must apply through OpenAI's interest form. If you publish this
code (as with ChatGPTHotkey) you are on the self-serve path; confirm with OpenAI before
shipping a closed-source App Store build.

## Build and run (no Xcode required)

```bash
scripts/test.sh                 # unit tests: parsing, prompts, menus, icons, OAuth loopback listener
scripts/build-app.sh            # → build/HotkeyAI.app (sandboxed, ad-hoc signed)
open build/HotkeyAI.app
```

Move the app to /Applications for "Open at Login" to be reliable.

macOS ties the Accessibility permission to the app's signature. Run
`scripts/make-signing-cert.sh` once: it creates a self-signed "HotkeyAI Local Signing"
certificate in your login keychain, and `build-app.sh` then signs every build with it, so the
permission survives rebuilds. Without it the build is signed ad-hoc and must be re-approved
after every rebuild. To use another certificate: `SIGN_IDENTITY="Apple Development: …" scripts/build-app.sh`.

### Permission

To press ⌘A/⌘C/⌘V in other apps, macOS asks once for permission under
**System Settings → Privacy & Security → Accessibility**. If it is missing, HotkeyAI opens
that page itself (on first launch, from the menu's "Allow keyboard access…", or when a
shortcut is pressed), waits for the switch and confirms. If the switch is on but access
still isn't detected (typical after a rebuild), remove HotkeyAI with − and add it again. HotkeyAI only *posts* key events
(the sandbox-compatible "post event" privilege); it does not read the screen or other apps.

## Mac App Store

App Store Connect only accepts builds made with a release version of Xcode, so the store
build uses `HotkeyAI.xcodeproj` (same sources; the SwiftPM build stays for quick local work).

1. Install Xcode, open it once, and add your Apple ID in Xcode → Settings → Accounts.
2. In App Store Connect create the app (bundle ID `com.nauroman.HotkeyAI`). All texts, URLs,
   review notes and privacy answers are in [AppStore/SUBMISSION.md](AppStore/SUBMISSION.md).
3. `TEAM_ID=<your team ID> scripts/appstore-upload.sh` archives, signs and uploads the build.
   Bump `CFBundleVersion` in `Resources/Info.plist` before each new upload.
4. Add screenshots, pick the build and submit for review.

The support and privacy pages live in `docs/` and are served by GitHub Pages at
<https://nauroman.github.io/HotkeyAI/>.

Already in place: App Sandbox (`network.client`, `network.server` for the loopback sign-in),
hardened runtime, `LSUIElement`, SMAppService login item that is only enabled with the user's
consent (guideline 2.4.5(iii)), privacy manifest, 1024-px icon, weak-linked FoundationModels
so macOS 14–15 are supported.

**Main review risk – guideline 2.4.5.** Apple's engineers confirm that posting key events is
allowed in the sandbox, but App Review has rejected at least one clipboard app for using
`CGEvent.post` to paste. Explain in the review notes that the user explicitly triggers each
action with their own shortcut, and that the app only sends ⌘A/⌘C/⌘V to the focused field.
If review still refuses, the same build can be distributed outside the store with a
Developer ID signature and notarization, with no code changes.

## Icons

The icon is `docs/icon.svg`: a violet keycap with a cream AI sparkle. `Sources/HotkeyAI/IconArt.swift`
draws it in code (the same paths), in three forms:
- as it is, for Windows and the website;
- for the Mac, in Apple's icon shape: the key fills the squircle, so macOS 26 and later show it
  as it is instead of on a gray tile;
- as the single-color menu bar glyph: the key with the sparkle cut out and its front wall below a
  thin gap. It is a template image, so macOS recolors it for light and dark menu bars; while an
  action runs, the sparkle turns into "•••".

`scripts/make-icons.sh` re-renders `Resources/AppIcon.icns`, `Resources/AppIcon-1024.png`, the
asset catalog, `Resources/MenuBarIcon/` (PNG @1x–3x and PDF, for an Xcode asset catalog set to
"Template Image") and `docs/icon.png` (the site's og:image). A preview sheet is written to
`build/icons/preview.png`. To change the icon, change `docs/icon.svg` and the paths in
`IconArt.swift` together, then run this script and `windows/packaging/make-assets.sh`. The
Windows tray icon (`windows/src/HotkeyAI/TrayIcon.cs`) draws the same paths with GDI+.

## Layout

```
Sources/HotkeyAI/
  HotkeyAIApp.swift      menu bar, app menu, first-run welcome
  AppState.swift         settings, hotkey bindings, the capture → AI → paste pipeline
  HotkeyManager.swift    Carbon RegisterEventHotKey (no permission needed, sandbox-safe)
  TextBridge.swift       ⌘A/⌘C/⌘V posting, clipboard snapshot/restore
  ShortcutRecorder.swift, KeyNames.swift, HUD.swift, Keychain.swift, LoginItem.swift
  Providers/             ChatGPT sign-in + loopback server, OpenAI, Anthropic, Gemini, Apple
  Views/                 Settings window: Actions, AI Providers, General
Resources/               Info.plist, entitlements, privacy manifest, icon
```

## Known limitations

- Rich formatting is not preserved; the result is pasted as plain text.
- In editors that copy the current line when nothing is selected (VS Code, JetBrains),
  use "Whole field" or "Selected text only" rather than "Selection, or whole field".
- UI is English only for now.
