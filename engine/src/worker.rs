//! Keeps the mouse as the settings say: finds it when it is plugged in, paints it when
//! Retroglow has a color for it, and follows the DPI button. A session runs one of these
//! for a window and tells it what to change; the login helper runs one with nothing telling
//! it anything.

use crate::mouse::{Mouse, MouseError};
use crate::protocol::{Dpi, Frame, Mode};
use crate::settings::Settings;
use crate::transport::{self, Transport, TransportError};

/// What the window asks of the worker.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Command {
    /// The settings changed: make the mouse match them.
    Apply(Settings),
    /// Select one of the mouse's own lighting modes, saved in the mouse.
    SetMode(Mode),
    /// Put the mouse on one of its DPI steps (counted from 0), saved in the mouse.
    SetStep(u8),
    /// Change the DPI of one step (counted from 0), saved in the mouse.
    SetStepValue { step: u8, dpi: u32 },
}

/// What the worker knows of the mouse, for the window to show.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Status {
    pub connected: bool,
    pub firmware: Option<String>,
    /// The lighting mode the mouse runs by itself when Retroglow isn't painting it.
    pub mode: Option<Mode>,
    pub dpi: Option<Dpi>,
    /// What stands between the settings and the mouse, when something does.
    pub problem: Option<String>,
}

type AnyMouse = Mouse<dyn Transport + Send>;
/// Finds the mouse and opens it.
pub type Opener = Box<dyn FnMut() -> Result<Box<dyn Transport + Send>, TransportError> + Send>;

pub struct Worker {
    settings: Settings,
    mouse: Option<AnyMouse>,
    status: Status,
    /// What was last painted on this mouse, to paint again only when it changes.
    painted: Option<Frame>,
    open: Opener,
}

impl Worker {
    pub fn new(settings: Settings) -> Worker {
        Worker::with_opener(settings, Box::new(transport::open))
    }

    /// A worker that finds its mouse through `open`, for running it against a mouse that
    /// isn't a USB device.
    pub fn with_opener(settings: Settings, open: Opener) -> Worker {
        Worker { settings, mouse: None, status: Status::default(), painted: None, open }
    }

    pub fn status(&self) -> &Status {
        &self.status
    }

    pub fn settings(&self) -> &Settings {
        &self.settings
    }

    /// Lets go of the mouse, for another copy of Retroglow to hold it.
    pub fn release(&mut self) {
        self.mouse = None;
        self.painted = None;
        self.status = Status::default();
    }

    /// Looks at the mouse and brings it in line with the settings. Called about once a
    /// second: it is how a mouse being plugged in or unplugged is noticed, and how a press of
    /// the DPI button reaches the painted indicator.
    pub fn tick(&mut self) {
        if self.mouse.is_none() {
            self.connect();
        }
        if self.mouse.is_some() {
            let outcome = self.keep_up();
            self.settle(outcome);
        }
    }

    /// Takes new settings without acting on them: the next [`Worker::tick`] does.
    pub fn set_settings(&mut self, settings: Settings) {
        self.settings = settings;
    }

    pub fn handle(&mut self, command: Command) {
        match command {
            Command::Apply(settings) => self.settings = settings,
            // One of the mouse's own modes takes the place of a painted color.
            Command::SetMode(_) => self.settings.custom = false,
            Command::SetStep(_) | Command::SetStepValue { .. } => {}
        }
        // Asked before the first look, as by a window quicker than the mouse is to open.
        if self.mouse.is_none() {
            self.connect();
        }
        if self.mouse.is_some() {
            let outcome = self.carry_out(command);
            self.settle(outcome);
        }
    }

    fn connect(&mut self) {
        match (self.open)() {
            Ok(transport) => {
                self.mouse = Some(Mouse::new(transport));
                self.painted = None;
                self.status = Status { connected: true, ..Status::default() };
            }
            Err(TransportError::NotFound) => self.status = Status::default(),
            Err(error) => self.status = Status { problem: Some(error.to_string()), ..Status::default() },
        }
    }

    /// Reads what the mouse has, and paints it if that's wanted and isn't on it already.
    fn keep_up(&mut self) -> Result<(), MouseError> {
        let Some(mouse) = &mut self.mouse else { return Ok(()) };
        // The first look at a mouse just found.
        let new = self.status.firmware.is_none();
        if new {
            self.status.firmware = Some(mouse.firmware_version()?);
        }
        self.status.mode = Some(mouse.mode()?);
        let dpi = mouse.dpi()?;
        self.status.dpi = Some(dpi);
        if self.settings.custom {
            let frame = self.settings.frame(dpi.step());
            // A mouse that lost power, or was sent to one of its own modes with its buttons,
            // is no longer in paint mode whatever was painted before.
            if self.painted != Some(frame) || !mouse.is_painting()? {
                mouse.paint(&frame)?;
                self.painted = Some(frame);
            }
        } else if self.painted.take().is_some() || (new && mouse.is_painting()?) {
            // Painted by this worker a moment ago, or by a copy of Retroglow before it.
            mouse.stop_painting()?;
        }
        Ok(())
    }

    fn carry_out(&mut self, command: Command) -> Result<(), MouseError> {
        let Some(mouse) = &mut self.mouse else { return Ok(()) };
        match command {
            Command::Apply(_) => return self.keep_up(),
            Command::SetMode(mode) => {
                mouse.set_mode(mode)?;
                self.painted = None;
                self.status.mode = Some(mode);
            }
            Command::SetStep(_) | Command::SetStepValue { .. } => {
                // Changed in the table as the mouse has it now, not as it was last seen.
                let mut dpi = mouse.dpi()?;
                match command {
                    Command::SetStep(step) => dpi.set_step(step),
                    Command::SetStepValue { step, dpi: value } => dpi.set_value(usize::from(step).min(Dpi::STEPS - 1), value),
                    Command::Apply(_) | Command::SetMode(_) => {}
                }
                let frame = self.settings.custom.then(|| self.settings.frame(dpi.step()));
                mouse.set_dpi(&dpi, frame.as_ref())?;
                self.painted = frame;
                self.status.dpi = Some(dpi);
            }
        }
        Ok(())
    }

    /// Takes in how talking to the mouse went. A mouse that can't be reached is let go of, to
    /// be looked for again; one that answers and refuses stays, with the refusal shown.
    fn settle(&mut self, outcome: Result<(), MouseError>) {
        match outcome {
            Ok(()) => self.status.problem = None,
            Err(error @ MouseError::Transport(_)) => {
                self.release();
                // Unplugged, nearly always, which another look shows and needs no explaining.
                // A mouse still there to be opened is one that can't be talked to, which does.
                self.connect();
                if self.mouse.is_some() {
                    self.release();
                    self.status.problem = Some(error.to_string());
                }
            }
            Err(error) => self.status.problem = Some(error.to_string()),
        }
    }
}
