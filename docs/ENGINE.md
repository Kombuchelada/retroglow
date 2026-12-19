# The engine and its windows

Retroglow is four programs. One of them, the **engine** (`retroglow-engine`, in Rust, in
`engine/`), does everything with the mouse and is the same on every system. The other three
are **windows**, one per system, each written in that system's own toolkit so it looks and
behaves like the rest of the desktop:

| System | Window | In |
| --- | --- | --- |
| Linux | Qt 6 Widgets (C++) | `linux/` |
| macOS | SwiftUI | `macos/` |
| Windows | WinUI 3 (C#) | `windows/` |

A window draws the controls and nothing else. It runs the engine as a child process with
`--serve`, writes what the user asked to the engine's standard input, and shows what the
engine writes to its standard output. When the window closes it closes the engine's standard
input, and the engine finishes what it was asked, saves, and ends.

So the windows cannot disagree about what a click does to the mouse, and a window holds no
knowledge of USB, of the mouse's protocol, or of where the settings are kept.

## The lines

Each message is one line of UTF-8 text ending in a newline: a word saying what it is, then
`key=value` pairs separated by single spaces. [engine-lines.txt](engine-lines.txt) holds an
example of every line. The engine's tests and each window's tests read that file, so a
change to a line on one side that the others haven't followed fails their tests.

### What the engine says

```text
settings custom=off color=FF4200 brightness=100 indicator=dpi helper=off
```

The saved settings. Said once, first.

| Key | Values | Meaning |
| --- | --- | --- |
| `custom` | `on`, `off` | Whether Retroglow paints the mouse with `color`, in place of the lighting mode the mouse runs by itself |
| `color` | `RRGGBB` | The painted color |
| `brightness` | `5` to `100` | Percent of that color |
| `indicator` | `dpi`, `lit`, `off` | What the DPI light under the mouse shows while painted: the step, all four segments, or nothing |
| `helper` | `on`, `off` | Whether the engine starts at login to paint the color again when the mouse is plugged in |

```text
status connected=yes firmware=V1.00.07 mode=breathe step=2 dpi=400,800,1200,1600,2400,3200,5000
status connected=no problem=No permission to open /dev/hidraw2. …
```

What the engine knows of the mouse. Said whenever it changes: when the mouse is plugged in
or unplugged, after anything the window asked, and when the DPI button on the mouse is
pressed (the engine looks about once a second).

| Key | Values | Meaning |
| --- | --- | --- |
| `connected` | `yes`, `no` | Whether a mouse is there and answering |
| `firmware` | one word | The mouse's firmware version. Absent until it has said |
| `mode` | `cycle`, `breathe`, `interactive`, `static`, `off` | The lighting mode the mouse runs by itself. Absent when not known |
| `step` | `1` to `7` | The DPI step in use, counted from 1. Absent when not known |
| `dpi` | seven numbers, comma-separated | The DPI of each step. Absent when not known |
| `problem` | text | What stands in the way, in words for the user. **Always last**: its value runs to the end of the line and may hold spaces and `=`. Absent when nothing does |

A problem is not always the mouse's: a settings file that can't be saved is reported the
same way. A window shows it as it is.

```text
close
```

Another Retroglow window is opening. This window should close; the new one is waiting for
it to. (A new window comes up in front on every desktop, whereas a program can't be relied
on to raise a window it already has.)

A window passes over a line whose first word it doesn't know, and a key it doesn't know, so
an engine can say more in a later version.

### What a window says

```text
apply custom=on color=00FF00 brightness=80 indicator=lit helper=on
```

The settings as the controls now have them. **All five keys, every time**: a key left out
is an error, not a default, so nothing changes that wasn't asked. A window may send this as
often as a slider moves; the engine acts on the latest and saves a moment later.

```text
mode breathe
```

Put the mouse in one of its own lighting modes, saved in the mouse. This also turns
`custom` off: the window should show it so without waiting to be told.

```text
step 3
value 3 1600
```

Use DPI step 3; set step 3 to 1600 DPI. Steps are counted from 1. DPI is from 100 to 16000
and is rounded to the hundred. Both are saved in the mouse, and each save wears the mouse's
storage a little, so a window sends `value` when a number has been settled on, not for every
one on the way there.

A line the engine can't read changes nothing; the engine says why on its standard error.

### What a window does with them

- Shows what was clicked at once, and then whatever the next `status` says.
- Turns off the controls that need a mouse (`mode`, `step`, `value`) while `connected=no`.
  The custom color's controls stay on: they are settings, applied when the mouse is back.
- If the engine ends by itself, shows the last line of its standard error (without the
  `retroglow-engine: ` in front) as the problem, and turns the controls off.

## The login helper

A color Retroglow paints is not stored in the mouse: it lasts until the mouse loses power.
With `helper=on`, the engine runs at login with no window (`retroglow-engine --background`),
paints the color again whenever the mouse is plugged in, and keeps the painted DPI light in
step with the DPI button. It does nothing, and holds nothing open, while `custom` is off or
while a window is open. It ends by itself when the settings stop asking for it.

Who registers it with the system depends on where Retroglow came from:

| | Registers the login item | Starts the helper now |
| --- | --- | --- |
| Linux | The engine: a desktop entry in `~/.config/autostart` | The engine |
| Windows, from the zip | The engine: a value under the user's `Run` registry key | The engine |
| Windows, from the Microsoft Store | The window: a startup task declared in the package | The engine |
| macOS | The window: the system's login-items service (`SMAppService`) | The system, when the window registers it |

The stores require the last two: a Store app may not write a login entry of its own. A
window that registers the login item itself runs the engine with `RETROGLOW_LOGIN=window`
in its environment, and the engine then leaves the registering to it. A Microsoft Store
startup task runs a program with no arguments, so the package carries a copy of the engine
named `retroglow-helper`, and the engine run by that name is the helper.

## One at a time

Only one process may talk to the mouse at a time: an answer read by one would be missed by
the other. Lock files in the settings folder arrange it (`engine/src/locks.rs`):

- The engine serving a window holds `window.lock` for as long as it runs.
- The helper takes `window.lock` shared for each look at the mouse, so it gets it only
  while no window is open, and holds `helper.lock` so there is only one helper.
- A second window's engine finds `window.lock` taken, writes `window.wanted`, and waits up
  to three seconds. The first engine sees the file and says `close`.

## Where things are kept

| System | Settings and lock files |
| --- | --- |
| Linux | `$XDG_CONFIG_HOME/retroglow`, or `~/.config/retroglow` |
| Windows | `%APPDATA%\Retroglow` (inside the package's own storage when installed from the Store) |
| macOS | `~/Library/Group Containers/<app group>`: the folder the sandboxed app and its helper share |

`settings.conf` there is a few `key = value` lines a person can read and edit. The mouse's
own lighting mode and its DPI steps are not in it: the mouse stores those.
