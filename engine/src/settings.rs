//! What Retroglow remembers between runs: whether it paints the mouse a color of its own and
//! which, kept as a few `key = value` lines in a file a person can read and edit.
//!
//! The mouse's own lighting mode and its DPI steps are not here. The mouse stores those, and
//! Retroglow reads them from it.

use std::path::{Path, PathBuf};
use std::{env, fs, io};

use crate::protocol::{Frame, Rgb, indicator_segments};

/// What the DPI indicator on the underside shows while Retroglow paints the mouse.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Indicator {
    /// The DPI step, as the mouse itself shows it: more segments for a higher step.
    DpiStep,
    /// All four segments lit, like the rest of the mouse.
    Lit,
    Off,
}

impl Indicator {
    pub const ALL: [Indicator; 3] = [Indicator::DpiStep, Indicator::Lit, Indicator::Off];

    pub fn key(self) -> &'static str {
        match self {
            Indicator::DpiStep => "dpi",
            Indicator::Lit => "lit",
            Indicator::Off => "off",
        }
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Indicator::DpiStep => "Shows the DPI step",
            Indicator::Lit => "Fully lit",
            Indicator::Off => "Off",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Settings {
    /// Whether Retroglow paints the mouse with [`Settings::color`], rather than leaving it to
    /// the lighting mode the mouse runs by itself.
    pub custom: bool,
    pub color: Rgb,
    /// Percent, from [`Settings::BRIGHTNESS_MIN`] to 100.
    pub brightness: u8,
    pub indicator: Indicator,
    /// Whether a copy of Retroglow starts at login and puts the color back whenever the mouse
    /// is plugged in.
    pub helper: bool,
}

impl Default for Settings {
    fn default() -> Settings {
        Settings { custom: false, color: Rgb::new(0xFF, 0x42, 0x00), brightness: 100, indicator: Indicator::DpiStep, helper: false }
    }
}

impl Settings {
    pub const BRIGHTNESS_MIN: u8 = 5;

    /// What to paint on the mouse for these settings while it is on DPI step `step`
    /// (counted from 0).
    pub fn frame(&self, step: u8) -> Frame {
        let color = self.color.dimmed(self.brightness);
        let lit = match self.indicator {
            Indicator::DpiStep => indicator_segments(step),
            Indicator::Lit => [true; 4],
            Indicator::Off => [false; 4],
        };
        Frame { wheel: color, strip: [color; 5], indicator: lit.map(|lit| if lit { color } else { Rgb::BLACK }) }
    }
}

pub fn format(settings: &Settings) -> String {
    let on = |value: bool| if value { "on" } else { "off" };
    format!(
        "# Retroglow settings. Retroglow rewrites this file when you change something in its window.\n\
         custom = {}\ncolor = {}\nbrightness = {}\nindicator = {}\nhelper = {}\n",
        on(settings.custom),
        settings.color.hex(),
        settings.brightness,
        settings.indicator.key(),
        on(settings.helper),
    )
}

/// Reads what [`format`] writes. A key that's missing keeps its default, and one this version
/// doesn't know is passed over, so a file from another version still loads.
pub fn parse(text: &str) -> Result<Settings, String> {
    let mut settings = Settings::default();
    for line in text.lines().map(str::trim).filter(|line| !line.is_empty() && !line.starts_with('#')) {
        let (key, value) = line.split_once('=').ok_or_else(|| format!("\"{line}\" isn't a \"key = value\" line"))?;
        let (key, value) = (key.trim(), value.trim());
        let bad = || format!("\"{value}\" isn't a value for \"{key}\"");
        let on = |value: &str| match value {
            "on" => Ok(true),
            "off" => Ok(false),
            _ => Err(bad()),
        };
        match key {
            "custom" => settings.custom = on(value)?,
            "helper" => settings.helper = on(value)?,
            "color" => settings.color = Rgb::from_hex(value).ok_or_else(bad)?,
            "brightness" => {
                settings.brightness =
                    value.parse().ok().filter(|percent| (Settings::BRIGHTNESS_MIN..=100).contains(percent)).ok_or_else(bad)?
            }
            "indicator" => settings.indicator = Indicator::ALL.into_iter().find(|indicator| indicator.key() == value).ok_or_else(bad)?,
            _ => {}
        }
    }
    Ok(settings)
}

/// The folder Retroglow keeps its settings and lock files in, per the system's convention.
///
/// On macOS the app is sandboxed, and so is the login helper, each with a container of its
/// own: the folder they share is the app group's, named when the engine is built
/// (`RETROGLOW_APP_GROUP`). A build without one, as a developer's, uses Application Support.
pub fn folder() -> Option<PathBuf> {
    let from = |variable: &str| env::var_os(variable).filter(|value| !value.is_empty()).map(PathBuf::from);
    if cfg!(target_os = "windows") {
        from("APPDATA").map(|roaming| roaming.join("Retroglow"))
    } else if cfg!(target_os = "macos") {
        match option_env!("RETROGLOW_APP_GROUP") {
            Some(group) => home::real().map(|home| home.join("Library/Group Containers").join(group)),
            None => from("HOME").map(|home| home.join("Library/Application Support/Retroglow")),
        }
    } else {
        from("XDG_CONFIG_HOME").or_else(|| from("HOME").map(|home| home.join(".config"))).map(|config| config.join("retroglow"))
    }
}

mod home {
    use std::path::PathBuf;

    /// The user's home folder as the system has it. Inside a sandbox `HOME` is the
    /// sandbox's container, which is not where the group containers are.
    #[cfg(target_os = "macos")]
    pub fn real() -> Option<PathBuf> {
        use std::ffi::{CStr, OsStr};
        use std::os::unix::ffi::OsStrExt;

        // SAFETY: getpwuid returns null or a record that stays valid until the next call to
        // it on this thread, and the path is copied out before then.
        unsafe {
            let record = libc::getpwuid(libc::getuid());
            if record.is_null() || (*record).pw_dir.is_null() {
                return None;
            }
            Some(PathBuf::from(OsStr::from_bytes(CStr::from_ptr((*record).pw_dir).to_bytes())))
        }
    }

    #[cfg(not(target_os = "macos"))]
    pub fn real() -> Option<PathBuf> {
        None
    }
}

/// The settings file's name in [`folder`].
pub const FILE: &str = "settings.conf";

/// The saved settings, or the defaults when nothing has been saved yet.
pub fn load(path: &Path) -> Result<Settings, String> {
    match fs::read_to_string(path) {
        Ok(text) => parse(&text).map_err(|error| format!("{} has a line Retroglow can't read: {error}.", path.display())),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(Settings::default()),
        Err(error) => Err(format!("Could not read {}: {error}", path.display())),
    }
}

/// Saves by writing a new file beside the old one and putting it in its place, so a reader
/// never sees half of one.
pub fn save(path: &Path, settings: &Settings) -> io::Result<()> {
    if let Some(folder) = path.parent() {
        fs::create_dir_all(folder)?;
    }
    let new = path.with_extension("conf.new");
    fs::write(&new, format(settings))?;
    fs::rename(&new, path)
}
