<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="type-less icon: Inky, an ink drop listening">
</p>

<h1 align="center">type-less</h1>

<p align="center">
  <b>Talk instead of type.</b> Hold <code>Fn</code>, speak, let go, and clean, punctuated text appears in whatever app you're using.<br>
  Free, open source, private, and native to macOS.
</p>

<p align="center">
  <a href="https://github.com/sumitP-dev/type-less/releases/latest"><b>Download for Mac</b></a> ·
  <a href="https://sumitp-dev.github.io/type-less/">Website</a> ·
  <a href="#install">Install</a> ·
  <a href="#use">Use</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="SECURITY.md">Privacy &amp; security</a>
</p>

<p align="center">
  <a href="https://github.com/sumitP-dev/type-less/actions/workflows/ci.yml"><img src="https://github.com/sumitP-dev/type-less/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-2A2825" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-034F46" alt="Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-5E224A" alt="MIT license"></a>
</p>

---

## Why type-less

- **No key, no account, no internet** on macOS 26: speech-to-text runs on your Mac with Apple's on-device
  models, with **live words** as you speak. Cleanup runs on-device too when Apple Intelligence is on.
- **Free everywhere else.** Older Macs and extra languages use [Groq](https://console.groq.com/keys)'s free tier.
  No subscription.
- **Works everywhere you type**: Notes, Mail, Slack, Chrome, VS Code, Messages.
- **Speaks your language.** 60+ languages, including Hindi, Bengali, Tamil, Telugu, Marathi, Gujarati, Kannada,
  Malayalam, Punjabi and Urdu, plus **Hinglish** typed in Roman letters.
- **Writes like you meant it.** Removes "um"s, fixes punctuation, and spells names on your screen correctly.
- **Edits, too.** Select text and say "make this friendlier" or "turn this into bullet points".
- **Private by design.** No type-less server, no analytics. Keys live in your Keychain, recordings are deleted
  immediately, and history never leaves your Mac.
- **Meet Inky**, the little ink drop who listens while you talk.

## Install

1. Download **type-less-x.y.z.dmg** from the [latest release](https://github.com/sumitP-dev/type-less/releases/latest),
   open it, and drag **type-less** into **Applications**.
2. Open type-less. The first time, macOS says it can't verify the developer, because type-less is free and
   isn't registered with Apple's paid developer programme. Open **System Settings › Privacy & Security**,
   scroll down and click **Open Anyway**. You only do this once.
3. The **welcome guide** walks you through two permissions and a practice run. On macOS 26 that's it; on older
   Macs (or for extra languages) it also helps you add a free Groq key, with a **Test key** button.
4. Recommended: **System Settings › Keyboard › "Press 🌐 key to" → Do Nothing**, so the emoji picker stays closed.

Works on Apple Silicon and Intel Macs, macOS 13 Ventura or later. On-device dictation needs macOS 26. Each release lists a SHA-256 checksum you can
check with `shasum -a 256 type-less-x.y.z.dmg`.

## Use

```text
Hold Fn               → talk, let go, it's typed
⌘ + Fn                → hands-free: talk as long as you like, tap Fn to stop
Hold Fn, then press ⌘ → switch to hands-free without stopping
Esc                   → cancel
Select text, hold Fn  → speak an instruction to rewrite the selection (Edit Mode)
```

- **Trigger key**: Fn, Right Option, Right Command or Right Control (Settings › Shortcut).
- **Speaking language**: Auto-detect, or pick yours from the menu bar (Speaking Language ▸) or Settings.
  Picking it is faster and more accurate. Text is written in the language's own script (Devanagari, Gurmukhi,
  Tamil, Arabic…) and never translated; English words you mix in stay as you said them.
  **Hinglish** (Hindi + English) is typed in Roman letters: *"Kal ki meeting 5 baje hai, please join karna."*
- **Inky** appears at the bottom of the screen: listening while you talk, thinking while it transcribes,
  smiling when the text lands. Respects *Reduce motion*.
- **Context-aware spelling**: a little text around your cursor helps spell names correctly. Never read from
  password fields or password managers, and anything that looks like a key or token is replaced with `[redacted]`.
- **Custom vocabulary**: names and jargon to always spell exactly.
- **History** (menu bar › History…, ⌘Y): searchable, stored only on your Mac. Turn it off or clear it any time.
- **Paste Last Dictation** from the menu if text ever lands in the wrong place.
- **Open at login** and **update checks** in Settings › General.

## Engines

type-less picks the most private option that works for your language (Settings › Engine):

| | Speech-to-text | Cleanup & Edit Mode |
|---|---|---|
| **On this Mac** (macOS 26) | Apple's on-device speech models: 50+ languages including English, Hindi, Spanish, French, German, Japanese, Chinese, Arabic, Russian. One-time model download per language, managed by macOS. Live preview. | Apple Intelligence (when it's switched on): English, French, German, Spanish, Japanese, Chinese and more |
| **Provider** (fallback) | Whisper on Groq: Hinglish, Tamil, Telugu and other languages your Mac doesn't cover | Groq: every language |

- **Auto** (default): on this Mac when possible, otherwise the provider. If something goes wrong on-device, the same
  recording goes to the provider, so nothing you said is lost.
- **Only this Mac**: nothing ever leaves your computer. Languages your Mac can't handle show a clear message.
- Without Apple Intelligence or a key, your words are typed as heard, already punctuated.

## Providers

| Preset | Cost | What you need |
|---|---|---|
| **Groq** (default) | Free tier | A key from [console.groq.com/keys](https://console.groq.com/keys) |
| **OpenAI** | Paid | A key with credit from [platform.openai.com](https://platform.openai.com/api-keys) |
| **Local** | Free, offline | Ollama + a Whisper server on your Mac (below) |
| **Custom** | Up to you | Any OpenAI-compatible server (LM Studio, etc.) |

### Fully local and offline

```bash
# Cleanup and Edit Mode: Ollama (https://ollama.com)
ollama pull llama3.2
ollama serve                      # http://localhost:11434/v1

# Speech-to-text: whisper.cpp server (https://github.com/ggml-org/whisper.cpp)
whisper-server -m models/ggml-base.en.bin --port 8080 --inference-path /v1/audio/transcriptions
```

Then choose **Local** in Settings. Nothing leaves your Mac. Local servers get at least 90 seconds per request; to
allow more for slow models:

```bash
defaults write app.typeless transcription_timeout_seconds -float 120
defaults write app.typeless cleanup_timeout_seconds -float 120
```

## Privacy

There's no type-less server. Audio and text go only to the provider you pick. Recordings are deleted right after
transcription, keys are stored in the macOS Keychain, and there's no analytics or crash reporting. The only other
network request is an optional once-a-day check of GitHub for a newer version. More in [SECURITY.md](SECURITY.md).

## Build from source

Needs macOS 13+ and the Xcode command-line tools (`xcode-select --install`). No other dependencies.

```bash
git clone https://github.com/sumitP-dev/type-less.git && cd type-less
make dev-identity   # optional, once: macOS then keeps permissions across rebuilds
make run            # build and launch
```

| Command | What it does |
|---|---|
| `make check` | Type-check (warnings are errors), 220+ tests, plist and workflow checks, secret scan |
| `make run` | Build and launch |
| `make dmg` | Make a drag-to-Applications installer (`ARCH=universal` for Apple Silicon + Intel) |
| `make icon` | Re-render the app icon from Inky's drawing code |
| `make marketing` | Re-render the social preview card and website images (`docs/assets`) |
| `make hooks` | Run the secret scan before every commit |

### Releasing

Releases are built and published by GitHub Actions, for free:

```bash
echo 1.1.0 > VERSION
git commit -am "Release 1.1.0" && git tag v1.1.0
git push origin main v1.1.0
```

The workflow checks that the tag matches `VERSION`, runs every check, builds the universal DMG, and attaches it
with its checksum to a new GitHub Release. Installed copies see the update within a day.

### How it's organised

Each stage of the pipeline is its own folder:

| Folder | Job |
|---|---|
| `Sources/Hotkey` | Watches the trigger key and decides hold / hands-free / cancel |
| `Sources/Audio` | Records a 16 kHz mono WAV to a private temp folder, deleted after use |
| `Sources/Providers` | Speech-to-text and cleanup calls, presets, retries, key test |
| `Sources/OnDevice` | Apple's on-device speech and language models, plus the rules for picking an engine |
| `Sources/Languages` | The speaking languages, their scripts, and the language rules for Whisper and cleanup |
| `Sources/Context` | Reads the app, selection and text near the cursor; redaction rules |
| `Sources/EditMode` | Rewrites selected text from a spoken instruction |
| `Sources/Insertion` | Types through Accessibility, with clipboard paste (then restore) as the fallback |
| `Sources/History` | The private on-device history |
| `Sources/Storage` | Settings (UserDefaults) and keys (Keychain) |
| `Sources/Permissions` | Microphone and Accessibility |
| `Sources/Updates` | The once-a-day GitHub release check |
| `Sources/UI` | Menu bar, Inky, status pill, welcome guide, Settings, History, theme |
| `Sources/App` | Startup, login item, and `DictationPipeline`, which connects the stages |

Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Design & credits

The look follows [Notype](https://github.com/nishant-Tiwari24/notype) (MIT): EB Garamond headings, Figtree
interface text and Special Elite typewriter titles, on cream paper (`#ECE7DC`) with warm ink (`#2A2825`) and a deep
green accent (`#034F46`). Fonts are under the SIL Open Font License and Apache 2.0; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Inky and the type-less name are original.

## License

[MIT](LICENSE): free to use, change and share.
