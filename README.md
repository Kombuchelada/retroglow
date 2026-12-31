<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Retroglow app icon">
</p>

<h1 align="center">Retroglow</h1>

<p align="center">
  <a href="https://github.com/Kombuchelada/retroglow/actions/workflows/ci.yml"><img src="https://github.com/Kombuchelada/retroglow/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI status"></a>
  <a href="https://github.com/Kombuchelada/retroglow/releases/latest"><img src="https://img.shields.io/github/v/release/Kombuchelada/retroglow" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/Kombuchelada/retroglow" alt="License: MIT"></a>
</p>

<p align="center">
  <b>Lighting and DPI control for the Ducky Secret M Retro mouse.</b><br>
  A small native app for Linux, macOS and Windows. The mouse comes with no software: this is some.
</p>

<p align="center">
  <img src="docs/images/linux-window.png" width="504" alt="Retroglow's window on Linux with KDE Plasma's Breeze style: the mouse is connected, Custom color is chosen with Cyan at 80% brightness, and DPI step 2 of 7 is in use at 800">
</p>

The Ducky Secret M Retro is set up with button shortcuts, and its lights can only step
through five built-in modes. Retroglow talks to the mouse over USB and gives you a window for
it: pick the lighting mode, put one color of your choosing on it, and set the DPI steps.

## What it does

- **Lighting mode**: Color cycle, Breathe, On click, Steady or Off. The mouse keeps the
  choice itself, with Retroglow closed or on another computer.
- **Custom color**: one color on the wheel and the side strip, chosen by name or from a
  color picker, at the brightness you set. The mouse has nowhere to store a color, so
  Retroglow paints it on, and it lasts until the mouse loses power.
- **Keep the color**: an optional helper starts when you log in and paints the color again
  whenever the mouse is plugged in. It does nothing else, and nothing at all while no custom
  color is asked for.
- **DPI light**: while a custom color is on, the light under the mouse can show the DPI
  step, stay fully lit, or stay off.
- **DPI**: see which of the seven steps is in use, switch to another, and set the DPI of
  each. These are saved in the mouse.
- **Usable without telling colors apart**: what is chosen shows as a filled radio button,
  colors have names, and the connection is a filled or hollow dot with words beside it.
- **Small**: the part that talks to the mouse is a 500 KB program that uses a few megabytes
  of memory. Each system gets a window built with its own toolkit, so it looks and behaves like
  the rest of your desktop.

| Linux (Qt, here in Plasma's Breeze) | macOS (SwiftUI) | Windows (WinUI) |
| --- | --- | --- |
| <img src="docs/images/linux-window-modes.png" width="300" alt="The Linux window with the mouse's Breathe mode chosen"> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/macos-window-dark.png"><img src="docs/images/macos-window-light.png" width="300" alt="The Mac window with Custom color chosen"></picture> | <img src="docs/images/windows-window.png" width="300" alt="The Windows window with Custom color chosen"> |

## Supported mice

| Mouse | Status |
| --- | --- |
| Ducky Secret M Retro (`3233:000b`), firmware V1.00.07 | ✅ Developed with this mouse |
| The same mouse with other firmware | Untested |
| Other Ducky mice | Not supported: nothing here was tried on one |

Retroglow only talks to a mouse with that USB ID.

## Status

Retroglow is new, and not everything has been checked on hardware yet:

| | |
| --- | --- |
| Linux | Used with the mouse: lighting modes, custom color, the DPI step |
| macOS | Used with the mouse: it is found and read, and the lighting modes work. **Custom color and the login helper not yet** |
| Windows | Run with the mouse in a Windows 11 virtual machine: lighting modes, custom color and its brightness, the DPI step. **Not yet on a PC, and the login helper not with a mouse** |
| DPI of each step | The mouse stores a number per step. Retroglow shows it as DPI on the reading that fits the lower steps (400, 800, 1200, 1600). **The higher steps have not been measured**, and neither has what the mouse does with a value it wasn't shipped with |

## Install

### Linux

Add the [Kombuchelada package repository](https://kombuchelada.github.io/packages/) for your
distribution once, then install `retroglow`. It updates with the rest of your system.

**Debian, Ubuntu, Linux Mint** (Ubuntu 22.04 or Debian 12 and later):

```sh
sudo install -d -m 0755 /etc/apt/keyrings
sudo curl -fsSL -o /etc/apt/keyrings/kombuchelada.asc https://kombuchelada.github.io/packages/key.asc
echo "deb [signed-by=/etc/apt/keyrings/kombuchelada.asc] https://kombuchelada.github.io/packages/apt stable main" | sudo tee /etc/apt/sources.list.d/kombuchelada.list
sudo apt update
sudo apt install retroglow
```

**Fedora** (and AlmaLinux, Rocky Linux or RHEL 9 with EPEL enabled):

```sh
sudo curl -fsSL -o /etc/yum.repos.d/kombuchelada.repo https://kombuchelada.github.io/packages/rpm/kombuchelada.repo
sudo dnf install retroglow
```

**Arch Linux:**

```sh
curl -fsSL https://kombuchelada.github.io/packages/key.asc | sudo pacman-key --add -
sudo pacman-key --lsign-key A268521A4870053F4D8B494E7D226F0F9384A49D
printf '\n[kombuchelada]\nServer = https://kombuchelada.github.io/packages/arch/$arch\n' | sudo tee -a /etc/pacman.conf
sudo pacman -Sy retroglow
```

The packages are signed with the key `A268 521A 4870 053F 4D8B  494E 7D22 6F0F 9384 A49D`.
Each [release](https://github.com/Kombuchelada/retroglow/releases) also has the `.deb`, the
`.rpm` and the Arch package to download, for x86-64 and 64-bit ARM.

The package installs a udev rule that lets the person logged in use the mouse's command
interface. If the mouse was plugged in during the install and Retroglow says it has no
permission, unplug it and plug it in again.

The window is Qt 6, so it takes on your desktop's style: Breeze on KDE Plasma.

### macOS

```sh
brew install --cask kombuchelada/tap/retroglow
```

Or download `Retroglow-<version>.zip` from the
[latest release](https://github.com/Kombuchelada/retroglow/releases/latest), unzip it and
move Retroglow to Applications. macOS 14 or later, Apple silicon or Intel. The app is signed
and notarized, and runs in the App Sandbox with access to USB and nothing else.

### Windows

```powershell
winget install Kombuchelada.Retroglow
```

winget puts Retroglow on your PATH with no Start menu entry: start it by typing `retroglow`
in a terminal. `winget upgrade` brings it up to date.

Or download `Retroglow-<version>-x64.zip` from the
[latest release](https://github.com/Kombuchelada/retroglow/releases/latest), unzip it
anywhere and run `Retroglow.exe` in it. Nothing else needs installing. Windows 10 version
2004 or later, on a 64-bit Intel or AMD PC.

The download isn't signed, so Windows asks before running it the first time: choose
**More info**, then **Run anyway**.

## Good to know

- **Closing the window keeps the color.** A painted color stays until the mouse loses
  power. Turn on "Keep this color after replugging or restarting" to have it put back.
- **Steady is the mouse's own steady color**, which Retroglow can't change: where the mouse
  keeps it hasn't been found. Custom color is the way to choose one.
- **The mouse's own shortcuts still work.** If you change the mode or the DPI step with the
  mouse's buttons, the window follows within a second.
- **Each DPI change is a write to the mouse's own storage**, so Retroglow sends a value once
  you've stopped changing it, not at every step on the way.
- **No network.** Retroglow makes no connections and collects nothing. Its settings are one
  small text file on your computer.

## How it's built

Retroglow is four programs that share one design:

| | | |
| --- | --- | --- |
| `engine/` | Rust | Everything to do with the mouse: the protocol, the settings file, the login helper. The same program on all three systems |
| `linux/` | C++, Qt 6 Widgets | The Linux window |
| `macos/` | Swift, SwiftUI | The Mac window |
| `windows/` | C#, WinUI 3 | The Windows window |

Each window runs the engine as a child program and they talk in lines of text, which
[docs/ENGINE.md](docs/ENGINE.md) describes. The examples in
[docs/engine-lines.txt](docs/engine-lines.txt) are read by the tests of all four, so none can
drift from the others unnoticed.

```sh
(cd engine && cargo test)                    # the engine, anywhere
scripts/linux-window.sh                      # the Linux window and its tests, in Docker
scripts/linux-packages.sh                    # the .deb, the .rpm and the Arch package
scripts/linux-packages-check.sh              # each installed in a clean container
(cd macos && swift test)                     # the Mac window's model, on a Mac
scripts/macos-app.sh                         # Retroglow.app
(cd windows && dotnet test --project Tests)  # the Windows window's model, anywhere
scripts/windows-app.ps1                      # the Windows folder, on Windows
```

No test touches a real mouse: the engine's tests run against a stand-in that behaves as the
real one was seen to, and the windows' tests against a stand-in engine.

## The protocol

How the mouse is talked to was worked out by sending it packets and watching. All of it is
written down, with every packet and reply, in
[ducky-secret-m-retro-protocol](https://github.com/Kombuchelada/ducky-secret-m-retro-protocol),
for anyone who wants to add the mouse to OpenRGB or anything else.

## Support

- **Questions and ideas:** ask in [Discussions](https://github.com/Kombuchelada/kombuchelada.github.io/discussions), one forum for all my projects.
- **Bugs:** [open an issue](https://github.com/Kombuchelada/retroglow/issues/new/choose).
- **No GitHub account:** [other ways to reach me](https://kombuchelada.github.io/#help).

If Retroglow is useful to you, you can [support my work on Ko-fi](https://ko-fi.com/captain_dan).

## Disclaimer

Retroglow is an independent project. It is not affiliated with, endorsed by or supported by
DuckyChannel International Co., Ltd. Ducky's names and marks belong to their owner and are
used here only to say which mouse this is for. Sending commands to your mouse is at your own
risk.

## License

[MIT](LICENSE)
