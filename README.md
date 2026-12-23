# type-less

Voice dictation for your Mac. Hold `Fn`, talk, let go, and clean text lands in whatever app you're in.

A native menu-bar app in Swift, built with `swiftc` and `make` (no Xcode project). Phases 1–3 are done:
the core loop; hands-free mode, Inky the mascot, direct typing, vocabulary and retries; and context-aware
spelling, Edit Mode, provider presets and a private history.

## Setup

1. **Build and run**
   ```bash
   make dev-identity   # once: a local signing identity so macOS remembers permissions (asks for your password)
   make run
   ```
   Skipping `make dev-identity` still works, but macOS will ask for Accessibility again after every rebuild.

2. **Paste an API key.** The Settings window opens on first launch. Get a free key at
   [console.groq.com/keys](https://console.groq.com/keys), paste it in and click **Save**. It's stored in your Keychain.

3. **Allow permissions** from the same window:
   - **Microphone**: to record while you hold `Fn`.
   - **Accessibility**: to notice the `Fn` key and paste the text.

4. **Recommended:** System Settings › Keyboard › "Press 🌐 key to" → **Do Nothing**, so the emoji picker doesn't open.

## Use

```text
Hold Fn              → talk, let go, it's typed
⌘ + Fn               → hands-free: talk as long as you like, tap Fn to stop
Hold Fn, then press ⌘ → switch to hands-free without stopping
Esc                  → cancel the current recording
```

- Pick a different trigger key in Settings: Fn, Right Option, Right Command or Right Control.
- **Inky**, a small ink-drop mascot, pops up at the lower centre of the screen as soon as you press the shortcut.
  It listens (mouth and sound waves follow your voice), thinks while transcribing, smiles when the text lands,
  and looks worried on errors. A small pill under it shows the timer, progress and messages.
  Respects System Settings › Accessibility › Reduce motion.
- Holds under 0.3 s are ignored, as are Fn+key combinations (Fn+Arrow, Fn+F-keys).
- Hands-free recordings stop by themselves after 10 minutes.
- **Custom vocabulary**: names and jargon to spell exactly. They're sent to Whisper as a hint and to the cleanup step.
- **Type directly into text fields** (on by default): native apps get the text through Accessibility and your
  clipboard is left alone. Browsers and Electron apps (Chrome, Slack, VS Code) use paste. If type-less can't
  confirm the text landed, it doesn't paste a second copy; use **Paste Last Dictation** from the menu instead.
- If cleanup fails, your exact words are typed and a short notice explains why.
- Turn off **Clean up my words** in Settings for word-for-word text.
- Works with any OpenAI-compatible provider: set the base URL and model names in Settings
  (Groq by default; OpenAI, Ollama and LM Studio also work).

### Phase 3: smarter dictation

- **Context-aware spelling**: a little of the text around your cursor is sent with the cleanup request, so names
  and terms on screen come out right. Never read in password fields or password managers (1Password, Bitwarden,
  Keychain Access…), and anything that looks like an API key, token or private key is replaced with `[redacted]`.
  Chrome and Electron apps (Slack, VS Code, Notion) are asked to turn on their accessibility tree so their text can be read.
- **Edit Mode**: select text, hold `Fn`, say what to change ("make this friendlier", "translate to Hindi",
  "turn into bullets"). The pill shows *Editing selection* and the selection is rewritten in place.
- **Provider presets**: Groq (free), OpenAI, Local, Custom. Each keeps its own key in the Keychain.
- **History**: menu bar › History… (⌘Y). Stored in `~/Library/Application Support/type-less/history.json`,
  readable only by you, never uploaded. Turn it off or clear it any time.

### Running fully local (free, offline)

The **Local** preset expects two servers on your Mac:

```bash
# Cleanup and Edit Mode: Ollama (https://ollama.com)
ollama pull llama3.2
ollama serve                      # http://localhost:11434/v1

# Speech-to-text: whisper.cpp server (https://github.com/ggml-org/whisper.cpp)
whisper-server -m models/ggml-base.en.bin --port 8080 --inference-path /v1/audio/transcriptions
```

Local servers get at least 90 seconds before timing out. Nothing leaves your Mac.

### Timeouts and retries

Each request waits up to 20 seconds. Rate limits (429), server errors (5xx) and dropped connections are
retried once. Local models can be slow, so you can raise the timeouts:

```bash
defaults write app.typeless transcription_timeout_seconds -float 120
defaults write app.typeless cleanup_timeout_seconds -float 120
```

## How it's organised

Each stage of the pipeline is its own folder:

| Folder | Job |
|---|---|
| `Sources/Hotkey` | Watches the trigger key (`ShortcutMonitor`) and decides hold/toggle/cancel (`DictationShortcutStateMachine`) |
| `Sources/Audio` | Records the mic to a 16 kHz mono WAV in a private temp folder, deleted after use |
| `Sources/Providers` | Whisper and cleanup calls, provider presets, retries, vocabulary prompts |
| `Sources/Context` | Reads the app name, selection and text around the cursor; redaction rules |
| `Sources/EditMode` | Rewrites selected text from a spoken instruction |
| `Sources/History` | The private on-device history store |
| `Sources/Insertion` | Direct typing through Accessibility, with clipboard → Cmd+V → restore as the fallback |
| `Sources/Storage` | Settings (UserDefaults) and the API key (Keychain) |
| `Sources/Permissions` | Microphone and Accessibility checks |
| `Sources/UI` | Menu bar, Inky and the status pill, Settings (`Settings/`), History window (`History/`), theme |
| `Sources/App` | App startup and `DictationPipeline`, which connects the stages |

## Develop

```bash
make check   # type-check with warnings as errors, run tests, validate plists
make         # build build/type-less.app
make run     # build and launch
```

Tests use synthetic data only and never call a live provider.

## Privacy

There is no type-less server. Audio and text go only to the provider you configure. Recordings are
deleted as soon as they're processed; the last dictation is kept in memory only. Nothing is logged.

## Security

- API keys live only in the macOS Keychain (one entry per provider), never in files or settings.
- `make check` runs `scripts/check-secrets.sh`, which fails on anything that looks like a key, token,
  private key or certificate, and on `.env`, recordings or history files.
- Run `make hooks` once after cloning to run the same scan before every commit.
- Report security issues privately to the maintainer rather than in a public issue.

## Design

Typography and colors match [Notype](https://github.com/nishant-Tiwari24/notype): EB Garamond headings,
Figtree interface text, Special Elite and Courier New for the typewriter touches, on cream paper
(`#ECE7DC`) with warm ink (`#2A2825`) and a deep green accent (`#034F46`). See `THIRD_PARTY_NOTICES.md`.
