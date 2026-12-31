# Changelog

All notable changes to Retroglow are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Retroglow uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Each release's GitHub notes are taken from its section here, so add a section for the new
version before tagging it (see [docs/RELEASING.md](docs/RELEASING.md)).

## [Unreleased]

### Added

- Windows: Retroglow can be installed with winget: `winget install Kombuchelada.Retroglow`.

## [0.1.1] - 2026-12-20

### Fixed

- Linux: the package's udev rule gave nobody the mouse on Ubuntu, Linux Mint, Debian and RHEL's kin (udev 257 and older), so Retroglow there said it had no permission to use the mouse. It worked on Fedora, openSUSE Tumbleweed and Arch. After updating, the mouse works without replugging it.

## [0.1.0] - 2026-12-20

The first release.

### Added

- Pick the mouse's lighting mode: Color cycle, Breathe, On click, Steady or Off. The mouse keeps the choice itself.
- Custom color: one color of your choosing on the wheel and the side strip, by name or from a color picker, with its own brightness. The mouse cannot store a color, so Retroglow paints it on, and an optional login helper paints it again whenever the mouse is plugged in or the computer restarts.
- Choose what the DPI light under the mouse shows while a custom color is on: the DPI step, fully lit, or off.
- See and change which of the seven DPI steps is in use, and set the DPI of each step. Both are saved in the mouse.
- A window native to each system: Qt on Linux, SwiftUI on macOS, WinUI on Windows. Nothing in it relies on telling colors apart: choices show as filled radio buttons, colors have names, and the connection shows as a filled or hollow dot with words.
- Linux packages for apt, dnf and pacman, for x86-64 and 64-bit ARM, from the repositories at [kombuchelada.github.io/packages](https://kombuchelada.github.io/packages/). The package installs the udev rule that lets you use the mouse's command interface without being root.
- A macOS app, universal (Apple silicon and Intel), sandboxed, signed and notarized, installable with Homebrew.
- A Windows build, as a folder that runs as it is.
