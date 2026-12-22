# Microsoft Store submission — HotkeyAI for Windows

First release 1.0.0 (2026-11-24). Update 1.0.1 (section 10) went to certification on 2026-11-25.
1.0.5 (section 14, Windows AI) and 1.0.6 (section 15, the new icon) are in the Store since
December 2026. Next update: 1.0.7 (section 16). For the one after it, add a section and raise
`<Version>` first (section 2).

Everything to paste into Partner Center. Publisher account: the one that already
publishes ReasonKey and Arrow Keys. Field lengths are checked by `windows/store/check-listing.py`.

## 1. Product (reserved 2026-11-23)

| Partner Center | Value |
| --- | --- |
| Product name | HotkeyAI |
| Store ID | 9P6DQ3CCTWFX — https://apps.microsoft.com/detail/9P6DQ3CCTWFX |
| Package/Identity/Name | RotorlashLabs.HotkeyAI |
| Package/Identity/Publisher | CN=0EB9C82F-5B55-416E-AF5F-023ED1301555 |
| Package/Properties/PublisherDisplayName | Rotorlash Labs |
| Package family name | RotorlashLabs.HotkeyAI_5mfc7h91dnj4r |

These values are in `windows/packaging/StoreIdentity.json` (they are public: every installed
package carries them). The name must be submitted within three months of the reservation.

## 2. The package

Every run of the **Windows** workflow builds `HotkeyAI_<version>.msixbundle` (x64 + arm64)
with this identity and uploads it as the **HotkeyAI-Store** artifact, after the tests pass.
On a Windows PC: `.\windows\packaging\Build-Msix.ps1 -Store -OutputDirectory build\store`.
Upload the `.msixbundle` in Partner Center → Packages. It is unsigned on purpose: the Store
signs it. `build.json` next to it records the identity, version and SHA-256 of every file.
For an update, raise `<Version>` in `windows/Directory.Build.props` first.

## 3. Pricing and availability

Free · all markets · public · no time limit.

## 4. Properties

| Field | Value |
| --- | --- |
| Category | Productivity (subcategory: none; secondary: Utilities + tools if offered) |
| Privacy policy URL | https://nauroman.github.io/HotkeyAI/privacy.html |
| Website | https://nauroman.github.io/HotkeyAI/ |
| Support contact | https://github.com/nauroman/HotkeyAI/issues |
| Product declarations | ☐ Kinect, ☐ pen; "This app has been tested to meet accessibility guidelines" — leave unchecked unless tested |
| System requirements | Minimum: keyboard. Recommended: internet connection |

## 5. Age ratings (IARC questionnaire)

Category: Utility/productivity. Answer **No** to violence, sexuality, gambling, drugs, language,
purchases, location sharing and personal-info sharing. Users don't interact with each other.
If asked whether the app contains or generates AI content: **Yes** — it rewrites the user's own
text with an AI provider the user chooses; it has no web browser and no chat with other people.

## 6. Packages

Upload the `.msixbundle`. Device families: Desktop only.

## 7. Store listing — English (United States)

**Product name**
HotkeyAI

**Short description** (≤ 270)
One shortcut in any app: turn a draft into clear, natural English, fix it in your own language, check its facts, or get a joke or a poem on its topic. The actions are examples: change them or add your own prompts.

**Description** (≤ 10000)
HotkeyAI improves the text you are typing without leaving the app you are in. Press a shortcut in any text field — Outlook, Teams, Slack, Word, a browser — and HotkeyAI replaces your draft with a clearer version.

SIX ACTIONS TO START WITH
• Win+Alt+E — Improve in English: translates from any language into natural, fluent English, or polishes text that is already in English.
• Win+Alt+Shift+O — Fix in your language: corrects spelling, grammar and punctuation while keeping your own words and tone.
• Win+Alt+Shift+D — Do what the text says: type a request ("reply that I'll be 10 minutes late") and get the result in its place.
• Win+Alt+Shift+F — Fact-check: searches the web and replaces the text with a short report: what was checked, true or false, the correct facts and the sources.
• Win+Alt+Shift+J — Joke on this topic: type a topic and get a short joke in the same language.
• Win+Alt+Shift+P — Poem on this topic: type a topic or a wish ("a birthday poem for my mom") and get a rhymed poem.

THEY ARE ONLY EXAMPLES
• Change any action's prompt, shortcut and AI, delete the ones you don't need, or add your own: "make it shorter", "make it polite", "reply to this email", "explain this code".
• Choose what each action works on: the whole field, the selection, or the selection when there is one.
• Let any action search the web and think longer.
• Try any prompt in Settings before you use it.

YOUR AI, YOUR ACCOUNT
• Sign in with your ChatGPT Plus or Pro account, or use your own OpenAI, Anthropic (Claude) or Google Gemini API key.
• On a Copilot+ PC, use Windows AI: the language model built into Windows rewrites your text on your PC. No account, no key, and your text stays on your PC.
• Your text goes straight from your PC to the provider you chose. Keys and sign-in tokens are encrypted for your Windows account. No account with us, no analytics, no tracking.

MADE FOR WINDOWS
• Lives in the notification area and can open when you sign in.
• Restores your clipboard after every action and keeps its own paste out of clipboard history.
• If you switch windows while it is working, nothing is replaced: the result is left on the clipboard.

HotkeyAI presses Ctrl+A, Ctrl+C and Ctrl+V for you, only in the field you are typing in and only when you press one of your shortcuts. Windows doesn't let apps type into programs running as administrator, so HotkeyAI can't change text there.

An AI provider is required: a ChatGPT Plus or Pro plan, or an API key from OpenAI, Anthropic or Google (Google AI Studio offers free keys with a daily limit). On a Copilot+ PC, Windows AI works without either. HotkeyAI is open source: github.com/nauroman/HotkeyAI

**What's new in this version**
New built-in actions: Do what the text says (Win+Alt+Shift+D), Fact-check (Win+Alt+Shift+F), Joke on this topic (Win+Alt+Shift+J) and Poem on this topic (Win+Alt+Shift+P). Fix in your language moves to Win+Alt+Shift+O for new users. Any action can now search the web and think longer. The built-in actions are only examples: change them or add your own in Settings → Actions. Already using HotkeyAI? The new actions are added at the end of your list, and your own actions and shortcuts stay as they are.

**Product features** (≤ 20, each ≤ 200)
- Win+Alt+E turns your draft into clear, natural English, translating from any language
- Win+Alt+Shift+O fixes spelling, grammar and punctuation in the language you typed
- Win+Alt+Shift+D does what your text asks: type a request, get the result in its place
- Win+Alt+Shift+F checks the facts with a web search; Win+Alt+Shift+J and P write a joke or a poem on the topic
- The built-in actions are examples: change them, or add your own with any prompt
- Any action can search the web and think longer
- Works on the whole field, the selection, or the selection when there is one
- Sign in with ChatGPT, or use an OpenAI, Claude or Gemini API key
- On a Copilot+ PC, Windows AI rewrites your text on your PC, with no account or key
- Restores your clipboard after every action
- Keys and tokens encrypted for your Windows account; no analytics
- Open source

**Search terms** (≤ 7, each ≤ 30)
grammar · translate · proofread · rewrite · spelling · AI writing · hotkey

**Copyright and trademark info**
© 2026 nauroman

**Additional license terms**
MIT License — https://github.com/nauroman/HotkeyAI/blob/main/LICENSE

**Developed by**
nauroman

**Screenshots** (desktop, PNG, 1920×1080): `windows/store/screenshots/1-welcome.png`,
`2-actions.png`, `3-providers.png`. They frame the real windows captured on Windows by the CI
self-test (HotkeyAI-tests artifact); rebuild them with `windows/store/make-screenshots.sh`.

**Store logos**
9:16 poster art: `windows/store/images/PosterArt-1440x2160.png`; 1:1 box art:
`windows/store/images/BoxArt-1080x1080.png` (both from `windows/packaging/make-assets.sh`).

## 8. Notes for certification (Additional Testing Information)

```
HotkeyAI is an open-source, full-trust Win32 tray utility (WPF, .NET 10) packaged as MSIX. It rewrites the text in the focused text field when the user presses one of their own global shortcuts.

How to test:
1. Launch HotkeyAI from Start. A welcome window explains the shortcuts. The "Open HotkeyAI when I sign in to Windows" box is unticked by default; the startup task is only enabled if the user ticks it (or turns it on in Settings → General).
2. HotkeyAI needs an AI provider. Use the Google Gemini test API key from the Credentials section of this page: in Settings > AI Providers, paste it under "Google Gemini", press Save, then set "Default provider" at the top of that page to "Gemini (Google API key)". ("Sign in with ChatGPT" also works with any ChatGPT Plus or Pro account.)
3. In Settings → Actions, choose "Improve in English" and press "Run on this text" in the Try it box. The Russian sample is translated into English.
4. Open Notepad, type "we has two ideas and i thinks they is good", and press Win+Alt+E. The text is replaced with corrected English and a banner above the taskbar says "Done". Win+Alt+Shift+O corrects text in its own language; Win+Alt+Shift+F replaces it with a fact-check (it searches the web, so it takes longer).
5. The keycap icon in the notification area (it may be under ^) opens Settings with a left click; a right click shows the actions, Settings, About HotkeyAI… (opens https://nauroman.github.io/HotkeyAI/ in the default browser) and Quit.

Restricted capability runFullTrust: HotkeyAI is a Win32 desktop app. Full trust is used only to (a) register the user's global shortcuts with RegisterHotKey, (b) send Ctrl+A, Ctrl+C and Ctrl+V with SendInput to the focused window after the user presses one of those shortcuts, (c) read and restore the clipboard around that copy and paste, and (d) show a notification-area icon. It runs at the user's normal privilege level, does not install drivers or services, does not use a keyboard hook, does not read the screen and does not record typing.

Capability systemAIModels: used only by the optional "Windows AI (on-device)" provider, which runs the language model built into Windows (Windows App SDK, Microsoft.Windows.AI.Text.LanguageModel) on the PC. Settings shows it only on Copilot+ PCs that have this model; on other PCs it is hidden and the steps above don't change. Text processed with it never leaves the PC.

Network: HTTPS requests go only to the AI provider the user configured (api.openai.com, auth.openai.com for "Sign in with ChatGPT", api.anthropic.com or generativelanguage.googleapis.com). "Sign in with ChatGPT" opens the system browser and receives the OAuth redirect on a temporary listener at http://127.0.0.1:1455/auth/callback. Windows AI makes no network requests. The publisher runs no server and collects no data; API keys and tokens are stored encrypted with DPAPI in the package's local app data.

Source code and privacy policy: https://github.com/nauroman/HotkeyAI and https://nauroman.github.io/HotkeyAI/privacy.html
```

These notes go to Partner Center → Supplemental info → **Additional Testing Information**
(Description). The test key itself goes in **Credentials** on the same page, never in the text:
a free Google AI Studio key created only for certification, revoked after publication.

## 9. After certification

- Install the public build on a clean Windows user profile; check first launch, both shortcuts in
  Notepad and Word, the tray menu, open-at-sign-in on and off, and uninstall.
- Revoke the certification test key once the app is published.

## 10. Update 1.0.1

What changed: **About HotkeyAI…** in the notification-area menu, last before Quit, opens
https://nauroman.github.io/HotkeyAI/ (pull request #3). Nothing else in the listing changes.

1. Merge #1 (Windows port) and then #3 (About HotkeyAI…) into `main`.
2. Wait for the **Windows** workflow run on `main` to pass, and download its **HotkeyAI-Store**
   artifact: `HotkeyAI_1.0.1.0.msixbundle` plus `build.json` (identity `RotorlashLabs.HotkeyAI`,
   version `1.0.1.0`, SHA-256 of every file).
3. Partner Center → HotkeyAI → **Start update**. Only these pages change:
   - **Packages**: remove 1.0.0.0, upload `HotkeyAI_1.0.1.0.msixbundle` (about 150 MB, drag it in).
   - **Store listings → English (United States) → What's new in this version**: "About HotkeyAI… in the
     notification-area menu opens the HotkeyAI website, with setup steps, answers to common questions
     and the privacy policy."
   - **Submission options → Notes for certification**: section 8 as it is now (step 5 mentions
     About HotkeyAI…). Put a working test key in **Credentials** again if the first one was revoked.
4. Choose when to publish (automatically after certification is the default), then
   **Submit to the Store**.

## 11. Update 1.0.2

What changed: Settings → General → About links to the website first, then the privacy policy, the
source code and Report a problem (pull request "About links"). The links come from
`HotkeyAI.Core/AppLinks.cs`, which the tray menu's About HotkeyAI… uses too.

Wait until 1.0.1 has passed certification; Partner Center allows one submission in progress.
Then repeat the steps of section 10 with `HotkeyAI_1.0.2.0.msixbundle` and the What's new text in
section 7. The certification notes in section 8 stay the same.

## 12. Update 1.0.3

What changed (from the December 2026 audit):
- A ChatGPT or OpenAI answer that stops arriving (the PC slept, Wi-Fi changed) now ends after
  2 minutes (5 with web search) with "The AI did not answer in time" instead of waiting forever.
- The result is pasted only after the user lets go of Shift, Ctrl, Alt and Win, so Ctrl+V can't turn
  into Ctrl+Shift+V or Win+Ctrl+V.
- Something the user copies while the AI works stays on the clipboard afterwards.
- Turning off the progress banner while an action runs hides it.
- Pressing an action's shortcut again while it runs, or Cancel in the notification-area menu,
  stops it; the text and the clipboard stay as they were.
- HotkeyAI doesn't press Ctrl+C in terminals (Windows Terminal, the classic console, Git Bash,
  ConEmu, PuTTY), where it would stop the running program; it says so instead.
- If the user moves to another tab of the same window while the AI works (the window title
  changes), the result goes to the clipboard instead of replacing text there.
- When an app answers the copy late, HotkeyAI no longer replaces the whole field with a result
  made from the selection.

Repeat the steps of section 10 with `HotkeyAI_1.0.3.0.msixbundle` from the Windows run on main.
What's new in this version: "Press an action's shortcut again to stop it. A request that stops
answering now ends with a message instead of waiting forever, something you copy while HotkeyAI
works stays on the clipboard, and HotkeyAI no longer types into terminals or into another tab."

## 13. Update 1.0.4

What changed: when the Microsoft Store updates HotkeyAI while it runs, Windows closes it, and until
now the user had to start it again from Start or the Store. HotkeyAI now asks Windows to start it
again after an update (`RegisterApplicationRestart`), and it comes back to the notification area
without opening Settings. Windows does this only for a copy that has been running for a minute or
more. A crash, a hang or a restart of the PC doesn't start it; "Open at sign-in" covers sign-in.
The CI install test checks the registration, updates the package while the app runs and starts
the new version with `--restarted`. It can't wait for Windows to restart the app: GitHub's runners
are Windows Server, which closes a registered app for an update but doesn't start it again
(Windows 10 and 11 do).

The running copy is what asks to be restarted, so the update from 1.0.3 to 1.0.4 still closes
HotkeyAI for good; updates from 1.0.4 on bring it back.

Repeat the steps of section 10 with `HotkeyAI_1.0.4.0.msixbundle` from the Windows run on main.
What's new in this version: "From the next update on, HotkeyAI starts again by itself after the
Microsoft Store updates it, back in the notification area."

## 14. Update 1.0.5

What changed: a new AI provider, **Windows AI (on-device)**, the language model built into Windows
on Copilot+ PCs (Phi Silica, followed by Aion Instruct through the same API). It needs no account
or key, and the text stays on the PC. Settings → AI Providers and each action's AI list show it only
where Windows reports the model (Copilot+ PC, Windows 11 25H2 or later, not in China); a **Set up**
button asks Windows to get the model when it isn't ready yet. It uses the short prompts of the Mac's
Apple Intelligence and guesses the reply language from the text's script. It can't search the web:
an action with web search turned on says so. ChatGPT stays the default for new users.

The package changes too:
- It depends on the Windows App Runtime 2.7 framework (`Microsoft.WindowsAppRuntime.2`). The Store
  installs it with HotkeyAI, once per PC (about 50 MB; many PCs already have it). HotkeyAI's own
  package grows by about 3 MB.
- New capability `systemAIModels`, explained in the certification notes (section 8);
  `MaxVersionTested` is 10.0.26226.0.

Before submitting, try it on a Copilot+ PC. Windows AI works only in an installed package, so the
easiest way is a package flight: Partner Center → HotkeyAI → Package flights, a flight group with the
tester's Microsoft account, and the 1.0.5 bundle. Check:
- the Windows AI card in Settings → AI Providers (Status, Set up);
- Improve in English on Russian text: Windows may refuse to answer in another language than the input
  (LanguageMismatch or UnsupportedLanguage), and HotkeyAI then shows that message;
- Fix in your language, Do what the text says, the joke and the poem in Russian and in English;
- a long text (the model's context is small) and an action with web search.

Then repeat the steps of section 10 with `HotkeyAI_1.0.5.0.msixbundle` from the Windows run on main,
and also update in Partner Center:
- **Store listings → Description** and **Product features**: the Windows AI lines in section 7;
- **Submission options → Notes for certification**: section 8 (the systemAIModels paragraph and
  "Windows AI makes no network requests").

What's new in this version: "On a Copilot+ PC, HotkeyAI can now use Windows AI, the language model
built into Windows: your text stays on your PC, with no account or key. Choose it in Settings →
AI Providers, for every action or only for some."

1.0.5 went out without that test, at the publisher's choice. Once it was live, the website got Windows AI
next to Apple Intelligence: the AI table, the notes under it and under Download, and the Windows setup steps.

## 15. Update 1.0.6

What changed: a new icon, the keycap of `docs/icon.svg` (a violet key with a cream sparkle), the
same as on the Mac and the website. It replaces the app icon, the MSIX logos (Start, taskbar,
Explorer), the icon of the Welcome and Settings windows and the notification-area icon, which is now
in color like the app icon (it was a white or black outline that followed the taskbar's theme). The
Welcome window shows the icon from a 256-pixel PNG, so it is sharp on 150% and 200% displays too
(WPF stretched the .ico's 48-pixel image).

Two small things the Mac already did: a shortcut that Windows or another app already uses is orange
in the list of actions (before, only the action's details said so), and the Settings window opens
again where, and as large as, it was last closed.

Repeat the steps of section 10 with `HotkeyAI_1.0.6.0.msixbundle` from the Windows run on main, and
also replace in **Store listings → English (United States)**:
- **Store logos**: the 9:16 poster art and the 1:1 box art in `windows/store/images/` (section 7);
- **Screenshots**: the three in `windows/store/screenshots/`, rebuilt from the 1.0.6 self-test
  (the new icon in the Welcome window, and the six actions; the listing still shows the first three).

What's new in this version: "HotkeyAI has a new icon: a keycap with a sparkle, in the notification
area too. A shortcut another app already uses is now orange in the list of actions, and Settings
opens where you left it."

## 16. Update 1.0.7

What changed (from the review of December 2026, pull request #36):
- Deeper reasoning and long texts (over 2,000 characters) get up to 5 minutes, as web searches
  already did; an OpenAI answer that fails halfway says why instead of "HTTP 200".
- With the progress banner turned off, errors, hints and "The result is on the clipboard" still
  appear; turning it off while an action runs hides the one on the screen.
- Deleting an action asks first.
- Choosing another AI for an action, or another default one, clears the model that belonged to the
  old one. The first ChatGPT model is the default without being saved as the user's choice.
- Alacritty, WezTerm, Hyper, Tabby, Warp and other terminals are recognized too: HotkeyAI doesn't
  press Ctrl+C there.
- A settings file that another program holds is waited for (2 seconds); after that HotkeyAI starts
  with the default settings, says so, and saves nothing over the user's file. In a damaged file one
  bad value costs only itself.
- Signing out of ChatGPT while its sign-in is being renewed no longer signs the user in again.
- Claude Opus 5.6 and Sonnet 5.6 hand a refused request to another Claude model; Gemini's sources
  are listed by name; the "Try it" samples are in English.

Try it on a Windows PC before submitting: delete an action (Cancel, then Delete), turn the progress
banner off and press a shortcut in an empty field (the hint must appear), change an action's AI and
look at its model, and press a shortcut in Alacritty or WezTerm.

Repeat the steps of section 10 with `HotkeyAI_1.0.7.0.msixbundle` from the Windows run on main.
The listing, the screenshots and the certification notes stay the same.

What's new in this version: "Long texts and deeper reasoning get more time to finish. Errors and hints
appear even when the progress banner is off, deleting an action asks first, and switching an action
to another AI no longer keeps the old model. HotkeyAI also stays out of more terminals, such as
Alacritty and WezTerm, and takes better care of your settings file."
