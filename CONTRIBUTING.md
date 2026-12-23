# Contributing to type-less

Thanks for helping! type-less is a small, native macOS app: Swift, built with `swiftc` and `make`
(no Xcode project, no dependencies).

## Set up

```bash
git clone https://github.com/sumitP-dev/type-less.git && cd type-less
make hooks          # scan for secrets before every commit
make dev-identity   # optional: a local signing identity so macOS remembers permissions between builds
make run
```

You need macOS 13+ and the Xcode command-line tools (`xcode-select --install`).

## Before opening a pull request

```bash
make check   # type-check (warnings are errors), 190+ tests, plist checks, secret scan
```

- Keep changes focused, and add a test when the behaviour can be tested without the mic, keyboard or network.
- Each stage of the app lives in its own folder (`Sources/Hotkey`, `Audio`, `Providers`, `Context`,
  `EditMode`, `Insertion`, `History`, `UI`). Keep new code in the folder for its stage.
- Use the shared theme (`Sources/UI/Theme`) for fonts and colours rather than hard-coded values.
- Anything touching the microphone, shortcuts, Accessibility, the clipboard or what's sent to providers
  needs a short manual test note in the PR.

## Privacy rules

Never log, store or send transcripts, selected text, screen contents or keys beyond what the feature needs,
and never add telemetry. See [SECURITY.md](SECURITY.md).
