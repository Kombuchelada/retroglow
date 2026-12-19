//! The mouse's lighting and DPI commands as bytes: what to send, and how to read what comes
//! back. Nothing here touches USB. `docs/PROTOCOL.md` is the description these follow.
//!
//! Every command is one 64-byte report, command in byte 0 and sub-command in byte 1, and the
//! mouse answers each with one report: the command echoed, or `FF AA` when it refuses.

pub const VENDOR_ID: u16 = 0x3233;
pub const PRODUCT_ID: u16 = 0x000B;
/// The vendor-defined usage page of the interface that takes these commands.
pub const USAGE_PAGE: u16 = 0xFF00;
pub const REPORT_SIZE: usize = 64;

pub type Report = [u8; REPORT_SIZE];

/// A report that starts with `bytes` and is zero from there on.
pub const fn report(bytes: &[u8]) -> Report {
    let mut report = [0; REPORT_SIZE];
    let mut index = 0;
    while index < bytes.len() {
        report[index] = bytes[index];
        index += 1;
    }
    report
}

/// Opens a config session. The mouse refuses changes to its settings outside one.
pub const CONFIG_SESSION: Report = report(&[0x41, 0x01]);
/// Opens paint mode: the lights go dark and take colors directly.
pub const PAINT_MODE: Report = report(&[0x41, 0x02]);
/// Leaves either. The mouse goes back to what it has saved, dropping unsaved changes.
pub const LEAVE_SESSION: Report = report(&[0x41, 0x00]);
/// Saves the settings as they stand, so they outlast the session and a power cut.
pub const SAVE: Report = report(&[0x50, 0x55]);
/// In paint mode, makes every later paint command show at once.
pub const PAINT_SHOWS_AT_ONCE: Report = report(&[0xC0, 0xF0, 0x00, 0x00, 0x01]);
pub const READ_FIRMWARE_VERSION: Report = report(&[0x12, 0x20]);
pub const READ_MODE: Report = report(&[0x52, 0x28]);
pub const READ_DPI: Report = report(&[0x52, 0x40]);

/// Whether `reply` is the mouse refusing a command.
pub fn refused(reply: &Report) -> bool {
    reply[0] == 0xFF && reply[1] == 0xAA
}

/// Whether `reply` answers `sent`: an echo of its command, or a refusal that names it.
pub fn answers(sent: &Report, reply: &Report) -> bool {
    reply[..2] == sent[..2] || (refused(reply) && reply[4..6] == sent[..2])
}

/// A lighting effect the mouse runs by itself and remembers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    ColorCycle,
    Breathe,
    Interactive,
    Static,
    Off,
}

impl Mode {
    /// In the order the mouse's own shortcut (DPI button + middle click) steps through them.
    pub const ALL: [Mode; 5] = [Mode::ColorCycle, Mode::Breathe, Mode::Interactive, Mode::Static, Mode::Off];

    pub fn code(self) -> u8 {
        match self {
            Mode::ColorCycle => 0,
            Mode::Breathe => 1,
            Mode::Interactive => 2,
            Mode::Static => 3,
            Mode::Off => 4,
        }
    }

    pub fn from_code(code: u8) -> Option<Mode> {
        Mode::ALL.into_iter().find(|mode| mode.code() == code)
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Mode::ColorCycle => "Color cycle",
            Mode::Breathe => "Breathe",
            Mode::Interactive => "On click",
            Mode::Static => "Steady",
            Mode::Off => "Off",
        }
    }

    /// The name the settings file uses.
    pub fn key(self) -> &'static str {
        match self {
            Mode::ColorCycle => "cycle",
            Mode::Breathe => "breathe",
            Mode::Interactive => "interactive",
            Mode::Static => "static",
            Mode::Off => "off",
        }
    }

    pub fn from_key(key: &str) -> Option<Mode> {
        Mode::ALL.into_iter().find(|mode| mode.key() == key)
    }

    /// The report that selects this mode. It takes a config session, and lasts only as long as
    /// the session unless [`SAVE`] follows.
    pub fn report(self) -> Report {
        report(&[0x51, 0x28, 0x00, 0x00, self.code()])
    }
}

/// Reads the answer to [`READ_MODE`].
pub fn parse_mode(reply: &Report) -> Option<Mode> {
    Mode::from_code(reply[4])
}

/// Reads the answer to [`READ_FIRMWARE_VERSION`]: UTF-16, low byte first, from byte 8.
pub fn parse_firmware_version(reply: &Report) -> String {
    let units = reply[8..].as_chunks::<2>().0.iter().map(|&pair| u16::from_le_bytes(pair)).take_while(|&unit| unit != 0 && unit != 0xFFFF);
    char::decode_utf16(units).map(|unit| unit.unwrap_or(char::REPLACEMENT_CHARACTER)).collect()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Rgb {
    pub red: u8,
    pub green: u8,
    pub blue: u8,
}

impl Rgb {
    pub const BLACK: Rgb = Rgb::new(0, 0, 0);

    pub const fn new(red: u8, green: u8, blue: u8) -> Rgb {
        Rgb { red, green, blue }
    }

    /// Reads `RRGGBB`, with or without a `#` in front.
    pub fn from_hex(text: &str) -> Option<Rgb> {
        let digits = text.trim().trim_start_matches('#');
        if digits.len() != 6 || !digits.bytes().all(|byte| byte.is_ascii_hexdigit()) {
            return None;
        }
        let channel = |at: usize| u8::from_str_radix(&digits[at..at + 2], 16).ok();
        Some(Rgb::new(channel(0)?, channel(2)?, channel(4)?))
    }

    pub fn hex(self) -> String {
        format!("{:02X}{:02X}{:02X}", self.red, self.green, self.blue)
    }

    /// This color at `percent` of its brightness.
    pub fn dimmed(self, percent: u8) -> Rgb {
        let scale = |channel: u8| (u16::from(channel) * u16::from(percent.min(100)) / 100) as u8;
        Rgb::new(scale(self.red), scale(self.green), scale(self.blue))
    }
}

/// Where the scroll wheel's light is in paint commands.
pub const WHEEL_LIGHT: u8 = 0;
/// The lights of the strip that wraps around the back of the mouse, from the end on the
/// thumb-button side to the front end of the other side.
pub const STRIP_LIGHTS: [u8; 5] = [1, 2, 4, 5, 6];
/// The four segments of the DPI indicator on the underside, in the order the mouse fills them.
pub const INDICATOR_LIGHTS: [u8; 4] = [7, 8, 9, 10];

/// A color for every light on the mouse.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Frame {
    pub wheel: Rgb,
    pub strip: [Rgb; 5],
    pub indicator: [Rgb; 4],
}

impl Frame {
    /// The paint command that shows this frame. The mouse refuses it outside paint mode.
    pub fn report(&self) -> Report {
        let lights = std::iter::once((WHEEL_LIGHT, self.wheel))
            .chain(STRIP_LIGHTS.into_iter().zip(self.strip))
            .chain(INDICATOR_LIGHTS.into_iter().zip(self.indicator));
        let mut report = report(&[0xC0, 0x01, (1 + STRIP_LIGHTS.len() + INDICATOR_LIGHTS.len()) as u8, 0x00]);
        for (slot, (light, color)) in lights.enumerate() {
            report[4 + slot * 4..8 + slot * 4].copy_from_slice(&[light, color.red, color.green, color.blue]);
        }
        report
    }
}

/// Which indicator segments the mouse itself lights for a DPI step (counted from 0): one more
/// for each of the first four steps, then one fewer from the same end for each step after.
pub fn indicator_segments(step: u8) -> [bool; 4] {
    let step = usize::from(step);
    std::array::from_fn(|segment| if step < 4 { segment <= step } else { segment > step - 4 })
}

/// The mouse's DPI steps and which one is in use: the block [`READ_DPI`] answers with.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Dpi {
    /// The block as the mouse sent it, from byte 4 of its reply. The parts not understood
    /// are sent back unchanged.
    block: [u8; REPORT_SIZE - 4],
}

impl Dpi {
    /// How many steps the DPI button goes through.
    pub const STEPS: usize = 7;
    /// The highest DPI the mouse's manual lists. Not measured: so far only the table the
    /// mouse came with has been written back to it.
    pub const MAX: u32 = 16_000;
    pub const MIN: u32 = 100;
    /// What one unit of a step's value is worth.
    pub const UNIT: u32 = 100;

    /// Reads the answer to [`READ_DPI`]. `None` when it isn't a table of seven steps.
    pub fn parse(reply: &Report) -> Option<Dpi> {
        let block: [u8; REPORT_SIZE - 4] = reply[4..].try_into().ok()?;
        (usize::from(block[1]) == Dpi::STEPS && usize::from(block[0]) < Dpi::STEPS).then_some(Dpi { block })
    }

    /// The step in use, counted from 0.
    pub fn step(&self) -> u8 {
        self.block[0]
    }

    pub fn set_step(&mut self, step: u8) {
        self.block[0] = step.min(Dpi::STEPS as u8 - 1);
    }

    /// The DPI of a step, taking the mouse to store one less than the DPI in hundreds. That
    /// fits the lower steps it came with (03 for 400, 07 for 800) and is not yet measured.
    pub fn value(&self, step: usize) -> u32 {
        (u32::from(self.block[2 + step]) + 1) * Dpi::UNIT
    }

    /// Sets a step's DPI, rounded to the hundred and kept within [`Dpi::MIN`] and [`Dpi::MAX`]. The
    /// mouse holds the table twice, and both copies are set.
    pub fn set_value(&mut self, step: usize, dpi: u32) {
        let stored = ((dpi.clamp(Dpi::MIN, Dpi::MAX) + Dpi::UNIT / 2) / Dpi::UNIT - 1) as u8;
        self.block[2 + step] = stored;
        self.block[2 + Dpi::STEPS + step] = stored;
    }

    /// The report that sets the whole block. It takes a config session, and [`SAVE`] to last.
    pub fn report(&self) -> Report {
        let mut report = report(&[0x51, 0x40]);
        report[4..].copy_from_slice(&self.block);
        report
    }
}
