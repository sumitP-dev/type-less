# Security

type-less handles sensitive things: your voice, what's on your screen, and API keys. This page explains
how they're protected and how to report a problem.

## How your data is handled

- **No type-less server.** Audio and text go only to the provider you choose (Groq, OpenAI, or a server
  on your own Mac). Nothing else is sent anywhere, except an optional once-a-day check of GitHub for
  a newer version, which sends no personal data and can be turned off.
- **API keys** live only in the macOS Keychain, one entry per provider. They're never written to files,
  settings or logs.
- **Recordings** go to a private temporary folder and are deleted right after transcription.
- **Nearby text** (context-aware spelling) is read only when you dictate, never from password fields or
  password managers, and anything that looks like a key or token is replaced with `[redacted]`.
- **History** stays on your Mac (`~/Library/Application Support/type-less/history.json`, readable only by
  you). Turn it off or clear it any time.
- No analytics, telemetry or crash reporting.

## Reporting a vulnerability

Please **don't** open a public issue for security problems. Use GitHub's private
[security advisory form](https://github.com/sumitP-dev/type-less/security/advisories/new) instead, with
steps to reproduce. You'll get a reply as soon as possible.

## For contributors

- `make check` includes a secret scan (`scripts/check-secrets.sh`). Run `make hooks` once to scan before
  every commit too.
- Never commit real keys, recordings, screenshots of private content, or history files. Tests use
  made-up data only and never call a live provider.
