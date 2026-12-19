//! The lines of text the engine and a window say to each other, over the engine's standard
//! input and output: one message a line, a word for what it is and then `key=value` pairs.
//! The windows read and write the same lines in C++, Swift and C#. `docs/ENGINE.md` describes
//! them, and `docs/engine-lines.txt` holds examples that each language's tests read.
//!
//! The engine says:
//!
//! ```text
//! settings custom=off color=FF4200 brightness=100 indicator=dpi helper=off
//! status connected=yes firmware=V1.00.07 mode=breathe step=2 dpi=400,800,1200,1600,2400,3200,5000
//! status connected=no problem=No permission to open /dev/hidraw2. …
//! close
//! ```
//!
//! and is told:
//!
//! ```text
//! apply custom=on color=00FF00 brightness=80 indicator=lit helper=on
//! mode breathe
//! step 3
//! value 3 1600
//! ```
//!
//! Steps are counted from 1 here, as a person counts them.

use crate::protocol::{Dpi, Mode, Rgb};
use crate::session::Event;
use crate::settings::{Indicator, Settings};
use crate::worker::{Command, Status};

fn on(value: bool) -> &'static str {
    if value { "on" } else { "off" }
}

fn pairs(settings: &Settings) -> String {
    format!(
        "custom={} color={} brightness={} indicator={} helper={}",
        on(settings.custom),
        settings.color.hex(),
        settings.brightness,
        settings.indicator.key(),
        on(settings.helper)
    )
}

/// The line that tells a window of `event`.
pub fn event(event: &Event) -> String {
    match event {
        Event::Settings(settings) => format!("settings {}", pairs(settings)),
        Event::Status(status) => self::status(status),
        Event::Close => "close".to_owned(),
    }
}

fn status(status: &Status) -> String {
    let mut line = format!("status connected={}", if status.connected { "yes" } else { "no" });
    if let Some(firmware) = &status.firmware {
        // One word, whatever the mouse calls its firmware.
        let word: String = firmware.chars().filter(|character| !character.is_whitespace()).collect();
        line.push_str(&format!(" firmware={word}"));
    }
    if let Some(mode) = status.mode {
        line.push_str(&format!(" mode={}", mode.key()));
    }
    if let Some(dpi) = &status.dpi {
        let values: Vec<String> = (0..Dpi::STEPS).map(|step| dpi.value(step).to_string()).collect();
        line.push_str(&format!(" step={} dpi={}", dpi.step() + 1, values.join(",")));
    }
    if let Some(problem) = &status.problem {
        // Last, because it is the one value with spaces in it: it runs to the end of the line.
        let one_line: String = problem.chars().map(|character| if character.is_control() { ' ' } else { character }).collect();
        line.push_str(&format!(" problem={one_line}"));
    }
    line
}

/// Reads a line a window sent. The error says what is wrong with it.
pub fn command(line: &str) -> Result<Command, String> {
    let mut words = line.split_whitespace();
    let step = |word: Option<&str>| {
        word.and_then(|word| word.parse::<u8>().ok())
            .filter(|step| (1..=Dpi::STEPS as u8).contains(step))
            .map(|step| step - 1)
            .ok_or_else(|| format!("\"{line}\" needs a step from 1 to {}", Dpi::STEPS))
    };
    let command = match words.next() {
        Some("apply") => Command::Apply(settings(words.by_ref())?),
        Some("mode") => {
            let key = words.next().unwrap_or_default();
            Command::SetMode(Mode::from_key(key).ok_or_else(|| format!("\"{key}\" isn't a lighting mode"))?)
        }
        Some("step") => Command::SetStep(step(words.next())?),
        Some("value") => {
            let step = step(words.next())?;
            let dpi = words
                .next()
                .and_then(|word| word.parse::<u32>().ok())
                .filter(|dpi| (Dpi::MIN..=Dpi::MAX).contains(dpi))
                .ok_or_else(|| format!("\"{line}\" needs a DPI from {} to {}", Dpi::MIN, Dpi::MAX))?;
            Command::SetStepValue { step, dpi }
        }
        Some(other) => return Err(format!("\"{other}\" isn't something Retroglow's engine can be told")),
        None => return Err("an empty line".to_owned()),
    };
    match words.next() {
        Some(extra) => Err(format!("\"{extra}\" is more than \"{line}\" should hold")),
        None => Ok(command),
    }
}

/// Reads the pairs of an `apply` line. Every setting has to be there: one left out would
/// otherwise be changed to its default without anyone having asked.
fn settings<'a>(pairs: impl Iterator<Item = &'a str>) -> Result<Settings, String> {
    let (mut custom, mut color, mut brightness, mut indicator, mut helper) = (None, None, None, None, None);
    for pair in pairs {
        let (key, value) = pair.split_once('=').ok_or_else(|| format!("\"{pair}\" isn't a key=value pair"))?;
        let bad = || format!("\"{value}\" isn't a value for \"{key}\"");
        let switch = || match value {
            "on" => Ok(true),
            "off" => Ok(false),
            _ => Err(bad()),
        };
        match key {
            "custom" => custom = Some(switch()?),
            "helper" => helper = Some(switch()?),
            "color" => color = Some(Rgb::from_hex(value).ok_or_else(bad)?),
            "brightness" => {
                brightness =
                    Some(value.parse::<u8>().ok().filter(|percent| (Settings::BRIGHTNESS_MIN..=100).contains(percent)).ok_or_else(bad)?)
            }
            "indicator" => indicator = Some(Indicator::ALL.into_iter().find(|indicator| indicator.key() == value).ok_or_else(bad)?),
            _ => return Err(format!("\"{key}\" isn't a setting")),
        }
    }
    let missing = |key: &str| format!("\"apply\" needs {key}=…");
    Ok(Settings {
        custom: custom.ok_or_else(|| missing("custom"))?,
        color: color.ok_or_else(|| missing("color"))?,
        brightness: brightness.ok_or_else(|| missing("brightness"))?,
        indicator: indicator.ok_or_else(|| missing("indicator"))?,
        helper: helper.ok_or_else(|| missing("helper"))?,
    })
}
