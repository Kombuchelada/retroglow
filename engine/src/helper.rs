//! The login helper: Retroglow with no window, started when the user logs in. A color that
//! Retroglow paints lasts only until the mouse loses power, so the helper paints it again
//! whenever the mouse is plugged in, and keeps the painted DPI light in step with the DPI
//! button. It does nothing, and holds nothing open, while no painted color is asked for or
//! while a window is open.

use std::fs::File;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;
use std::{env, io, thread};

use crate::locks;
use crate::settings::{self, Settings};
use crate::worker::Worker;

/// How often the helper looks at the mouse and at the settings.
const LOOK_EVERY: Duration = Duration::from_secs(1);

/// The program the login entry starts. An AppImage runs from a folder that is gone when it
/// ends, so there it is the AppImage file itself.
fn program() -> io::Result<PathBuf> {
    match env::var_os("APPIMAGE").filter(|path| cfg!(target_os = "linux") && !path.is_empty()) {
        Some(appimage) => Ok(PathBuf::from(appimage)),
        None => env::current_exe(),
    }
}

/// Runs the helper until the settings no longer ask for one. Returns at once when another
/// helper is already running.
pub fn run() -> Result<(), String> {
    let folder = settings::folder().ok_or("Can't tell where Retroglow's settings are kept: no home folder is set.")?;
    let locking = |error: io::Error| format!("Could not use the lock files in {}: {error}", folder.display());
    let own = locks::open(&folder, locks::HELPER).map_err(locking)?;
    if !locks::try_alone(&own).map_err(locking)? {
        return Ok(());
    }
    let window = locks::open(&folder, locks::WINDOW).map_err(locking)?;
    let path = folder.join(settings::FILE);

    let mut worker = Worker::new(Settings::default());
    let mut seen = None;
    let mut said = None;
    loop {
        let saved = path.metadata().and_then(|file| file.modified()).ok();
        if seen != Some(saved) {
            seen = Some(saved);
            // A file that can't be read changes nothing: the last settings that could stand.
            if let Ok(settings) = settings::load(&path) {
                if !settings.helper {
                    return Ok(());
                }
                worker.set_settings(settings);
            }
        }
        look(&mut worker, &window).map_err(locking)?;
        // Nobody is there to read this but a log, and it is said once, not every second.
        if said != worker.status().problem {
            said.clone_from(&worker.status().problem);
            if let Some(problem) = &said {
                eprintln!("retroglow-engine: {problem}");
            }
        }
        thread::sleep(LOOK_EVERY);
    }
}

/// One look at the mouse, unless a window is open and it is the window's to look at.
fn look(worker: &mut Worker, window: &File) -> io::Result<()> {
    if !locks::try_shared(window)? {
        worker.release();
        return Ok(());
    }
    // With no color to paint there is one thing left to do, once: take off what was painted.
    if worker.settings().custom || worker.status().connected {
        worker.tick();
    }
    if !worker.settings().custom {
        worker.release();
    }
    window.unlock()
}

/// Sets whether the helper starts at login, and starts it now if it should be running and
/// isn't. A running helper that is no longer wanted ends by itself when it sees the settings.
pub fn set(wanted: bool, folder: &Path) -> Result<(), String> {
    let exe = program().map_err(|error| format!("Could not find Retroglow's own program file: {error}"))?;
    if wanted {
        autostart::add(&exe).map_err(|error| format!("Could not set Retroglow to start at login: {error}"))?;
        start(&exe, folder).map_err(|error| format!("Could not start Retroglow's login helper: {error}"))
    } else {
        autostart::remove().map_err(|error| format!("Could not stop Retroglow from starting at login: {error}"))
    }
}

/// Starts the helper if the settings ask for one and none is running, as when it was ended
/// by hand since login.
pub fn start_if_wanted(settings: &Settings, folder: &Path) -> Result<(), String> {
    if !settings.helper {
        return Ok(());
    }
    program().and_then(|exe| start(&exe, folder)).map_err(|error| format!("Could not start Retroglow's login helper: {error}"))
}

fn start(exe: &Path, folder: &Path) -> io::Result<()> {
    if locks::held(folder, locks::HELPER) {
        return Ok(());
    }
    let mut helper = Command::new(exe);
    helper.arg("--background").stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
    // On its own, so it outlasts the window and whatever the window was started from.
    #[cfg(unix)]
    std::os::unix::process::CommandExt::process_group(&mut helper, 0);
    #[cfg(windows)]
    {
        const CREATE_NEW_PROCESS_GROUP: u32 = 0x0000_0200;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        std::os::windows::process::CommandExt::creation_flags(&mut helper, CREATE_NEW_PROCESS_GROUP | CREATE_NO_WINDOW);
    }
    let mut child = helper.spawn()?;
    // Someone has to collect it if it ends first, or it stays in the process table.
    thread::spawn(move || child.wait());
    Ok(())
}

/// The entry that starts the helper at login, in each system's own way.
#[cfg(target_os = "linux")]
pub mod autostart {
    use std::path::{Path, PathBuf};
    use std::{env, fs, io};

    fn path() -> io::Result<PathBuf> {
        let from = |variable: &str| env::var_os(variable).filter(|value| !value.is_empty()).map(PathBuf::from);
        from("XDG_CONFIG_HOME")
            .or_else(|| from("HOME").map(|home| home.join(".config")))
            .map(|config| config.join("autostart/retroglow-helper.desktop"))
            .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "no home folder is set"))
    }

    /// The desktop entry that runs `exe --background`. A path is quoted the way the Desktop
    /// Entry Specification asks, so one with spaces or a `$` in it still runs.
    pub fn entry(exe: &Path) -> String {
        let mut quoted = String::new();
        for character in exe.to_string_lossy().chars() {
            match character {
                // Escaped once for the quoted argument, and the backslash once more for the
                // string it is written in.
                '"' | '`' | '$' => quoted.extend(["\\\\", character.encode_utf8(&mut [0; 4])]),
                '\\' => quoted.push_str("\\\\\\\\"),
                '%' => quoted.push_str("%%"),
                other => quoted.push(other),
            }
        }
        format!(
            "[Desktop Entry]\nType=Application\nName=Retroglow helper\n\
             Comment=Puts the mouse's color back when it is plugged in\n\
             Exec=\"{quoted}\" --background\nIcon=retroglow\nNoDisplay=true\nX-GNOME-Autostart-enabled=true\n"
        )
    }

    pub fn add(exe: &Path) -> io::Result<()> {
        let path = path()?;
        if let Some(folder) = path.parent() {
            fs::create_dir_all(folder)?;
        }
        fs::write(path, entry(exe))
    }

    pub fn remove() -> io::Result<()> {
        match fs::remove_file(path()?) {
            Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error),
            _ => Ok(()),
        }
    }
}

#[cfg(target_os = "macos")]
pub mod autostart {
    use std::path::{Path, PathBuf};
    use std::{env, fs, io};

    pub const LABEL: &str = "io.github.kombuchelada.retroglow.helper";

    fn path() -> io::Result<PathBuf> {
        env::var_os("HOME")
            .filter(|home| !home.is_empty())
            .map(|home| PathBuf::from(home).join(format!("Library/LaunchAgents/{LABEL}.plist")))
            .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "no home folder is set"))
    }

    /// The launch agent that runs `exe --background` at login.
    pub fn entry(exe: &Path) -> String {
        let exe = exe.to_string_lossy().replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;");
        format!(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n\
             <!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n\
             <plist version=\"1.0\">\n<dict>\n\
             \t<key>Label</key>\n\t<string>{LABEL}</string>\n\
             \t<key>ProgramArguments</key>\n\t<array>\n\t\t<string>{exe}</string>\n\t\t<string>--background</string>\n\t</array>\n\
             \t<key>RunAtLoad</key>\n\t<true/>\n\
             \t<key>ProcessType</key>\n\t<string>Background</string>\n\
             </dict>\n</plist>\n"
        )
    }

    pub fn add(exe: &Path) -> io::Result<()> {
        let path = path()?;
        if let Some(folder) = path.parent() {
            fs::create_dir_all(folder)?;
        }
        fs::write(path, entry(exe))
    }

    pub fn remove() -> io::Result<()> {
        match fs::remove_file(path()?) {
            Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error),
            _ => Ok(()),
        }
    }
}

#[cfg(target_os = "windows")]
pub mod autostart {
    use std::io;
    use std::os::windows::process::CommandExt;
    use std::path::Path;
    use std::process::{Command, Stdio};

    const RUN_KEY: &str = r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run";
    const NAME: &str = "Retroglow";
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    /// Runs Windows' own `reg` with `arguments`. `Ok(false)` when it ran and reported failure.
    fn reg(arguments: &[&str]) -> io::Result<bool> {
        let status = Command::new("reg.exe")
            .args(arguments)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .creation_flags(CREATE_NO_WINDOW)
            .status()?;
        Ok(status.success())
    }

    /// What the Run key holds: the command line that runs `exe --background`.
    pub fn entry(exe: &Path) -> String {
        format!("\"{}\" --background", exe.display())
    }

    pub fn add(exe: &Path) -> io::Result<()> {
        if reg(&["add", RUN_KEY, "/v", NAME, "/t", "REG_SZ", "/d", &entry(exe), "/f"])? {
            Ok(())
        } else {
            Err(io::Error::other("the registry entry could not be written"))
        }
    }

    pub fn remove() -> io::Result<()> {
        // It fails when there is no entry to delete, which is as good as deleting it.
        reg(&["delete", RUN_KEY, "/v", NAME, "/f"]).map(drop)
    }
}
