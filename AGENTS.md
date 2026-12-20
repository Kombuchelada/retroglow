# AGENTS.md

Retroglow is a desktop app for Linux, macOS and Windows that controls the lighting and DPI
of the Ducky Secret M Retro mouse over USB HID. It is four programs:

| Folder | What | Builds on |
| --- | --- | --- |
| `engine/` | Rust. Everything to do with the mouse, the settings file and the login helper | anywhere |
| `linux/` | C++17, Qt 6 Widgets (6.2 and later). The Linux window | Linux, in Docker |
| `macos/` | Swift, SwiftUI, a Swift package for macOS 14+. The Mac window | macOS |
| `windows/` | C#, WinUI 3, .NET 10. The Windows window; `Core/` and `Tests/` have no Windows in them | `App/` on Windows only, the rest anywhere |

A window runs `retroglow-engine --serve` as a child and they exchange lines of text.
[docs/ENGINE.md](docs/ENGINE.md) is that interface. A window holds no knowledge of the
mouse: anything about reports, modes or DPI values belongs in the engine.

## Checks

Run what applies before every push. CI (`.github/workflows/ci.yml`) is the full list: when
it gains a job, run that too.

```sh
# The engine, anywhere
cd engine && cargo fmt --check && cargo clippy --all-targets -- -D warnings && cargo test

# Linux, needs docker
scripts/linux-window.sh                # builds the window against Qt 6.2 and runs its tests
scripts/linux-packages.sh && scripts/linux-packages-check.sh

# macOS
scripts/macos-lint.sh                  # swift format lint --strict; --fix reformats
(cd macos && swift test)
scripts/macos-app.sh && scripts/macos-app-check.sh --adhoc

# Windows window's model, anywhere with the .NET 10 SDK; run from windows/
(cd windows && dotnet test --project Tests)
# On Windows only: the folder, and the Microsoft Store package
scripts/windows-app.ps1
scripts/windows-app.ps1 -Store

actionlint                             # after a change to a workflow
scripts/build-site.sh && vnu --errors-only build/site/index.html build/site/privacy/index.html
```

The WinUI window can't be built off Windows: push and let CI build it, then
`scripts/windows-vm-try.sh <CI run id>` runs that build in a Windows guest, and
`scripts/windows-vm-try-store.sh <CI run id>` the Store package.
`scripts/windows-vm-try-mouse.sh` hands that guest the real mouse and works the window with a
webcam watching. It is the maintainer's to ask for: it takes the mouse from the machine.

## One set of lines, four readers

[docs/engine-lines.txt](docs/engine-lines.txt) holds an example of every line the engine and
a window say. The engine's tests and each window's tests read it. Change a line in
`engine/src/lines.rs` and in `docs/ENGINE.md` first, add or change its example, then make
each window's reader match: `linux/src`, `macos/Sources/RetroglowKit`, `windows/Core/Lines.cs`.

## The mouse belongs to the maintainer

The mouse is usually plugged into the machine you are working on, it is the maintainer's
own, and no firmware image exists to put back if a command damages it.

- Tests and harnesses never open it. The engine's tests use the stand-in mouse in
  `engine/tests/support`, the windows' tests a stand-in engine. Nothing a test starts opens
  a `/dev/hidraw*` node or calls hidapi.
- Running `retroglow`, `retroglow-engine --serve` or `--background` on a machine with the
  mouse reads it and can write to it. `scripts/linux-pictures.sh`,
  `scripts/linux-packages-check.sh` and the Windows guest scripts run in containers or
  guests that have no mouse.
- Don't send the mouse a command that [the protocol notes](https://github.com/Kombuchelada/ducky-secret-m-retro-protocol)
  don't describe. In particular nothing in the `50` family but `50 55`, and no scan of
  unknown commands.
- Hardware checks are the maintainer's. Say in the PR exactly what needs checking with a
  mouse, and keep the README's Status table true: it says what has and hasn't been run with
  one.

## Things that are easy to get wrong

- The version is written once, in `engine/Cargo.toml`. The Mac bundle, the Windows project,
  the Linux packages and the release workflow all read it from there.
- The maintainer is colorblind and so are some users: state is never shown by hue alone.
  What is chosen is a filled radio button, colors have names, the connection is a filled or
  hollow dot with words.
- The Linux window must build against Qt 6.2 and run on glibc 2.34, the engine on glibc
  2.28. `packaging/linux/pack.sh` checks both.
- The Windows engine links the C runtime statically (`engine/.cargo/config.toml`), so it
  runs on a Windows with nothing installed.
- In a store build the window registers the login helper (`RETROGLOW_LOGIN=window`), and the
  helper is the engine under the name `retroglow-helper`. Elsewhere the engine registers it.
- The icon's renderings are made by `scripts/render-icon.sh` from `assets/icon.svg`, the
  pictures of the windows by `scripts/linux-pictures.sh`, `RetroglowPictures` in `macos/`
  and `scripts/windows-vm-try.sh`. Don't edit the PNGs.
- `site/kit/` is a copy of the shared Kombuchelada kit. Change it in
  `Kombuchelada/kombuchelada.github.io` and sync it; `site/site.css` is this project's own.
- Ducky's name appears only to say which mouse this is for. Product, program and bundle
  names stay Retroglow.

## Commits and PRs

- Branch from `main`. Changes reach `main` through PRs, and the maintainer merges them.
- Commit subjects are imperative and about the product. The body says what changed and why.
  End with a `Co-Authored-By:` trailer for the agent.
- A PR body says what changed, how it was tested (with evidence), and what couldn't be
  tested without the mouse. It ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- A user-visible change adds a line to `CHANGELOG.md`; a release's notes are its section.
- Releasing: follow [docs/RELEASING.md](docs/RELEASING.md). A `v<version>` tag publishes a
  notarized Mac app, the Windows folder and the Linux packages, so push one only when the
  maintainer asks.
