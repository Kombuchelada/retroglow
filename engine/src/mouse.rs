//! What Retroglow does with the mouse, as sequences of commands over a [`Transport`].
//!
//! The mouse has three states. Outside any session it refuses changes. In a config session
//! it takes settings, which last only as long as the session unless they are saved. In paint
//! mode it takes colors for its lights directly, and holds them until the mode is left or the
//! mouse loses power.

use std::fmt;

use crate::protocol::{self, Dpi, Frame, Mode, Report};
use crate::transport::{Transport, TransportError};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum MouseError {
    Transport(TransportError),
    /// The mouse answered, and refused. Holds the first bytes of what it refused.
    Refused([u8; 2]),
    /// The mouse answered with something this program can't read.
    Unreadable(&'static str),
}

impl fmt::Display for MouseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            MouseError::Transport(error) => error.fmt(f),
            MouseError::Refused([command, sub]) => {
                write!(
                    f,
                    "The mouse refused command {command:02X} {sub:02X}. Its firmware may differ from the one Retroglow was written for."
                )
            }
            MouseError::Unreadable(what) => write!(f, "The mouse sent {what} that Retroglow can't read. Its firmware may differ."),
        }
    }
}

impl From<TransportError> for MouseError {
    fn from(error: TransportError) -> MouseError {
        MouseError::Transport(error)
    }
}

pub struct Mouse<T: Transport + ?Sized> {
    transport: Box<T>,
}

impl<T: Transport + ?Sized> Mouse<T> {
    pub fn new(transport: Box<T>) -> Mouse<T> {
        Mouse { transport }
    }

    fn send(&mut self, report: &Report) -> Result<Report, MouseError> {
        let reply = self.transport.exchange(report)?;
        if protocol::refused(&reply) { Err(MouseError::Refused([report[0], report[1]])) } else { Ok(reply) }
    }

    pub fn firmware_version(&mut self) -> Result<String, MouseError> {
        Ok(protocol::parse_firmware_version(&self.send(&protocol::READ_FIRMWARE_VERSION)?))
    }

    /// The lighting mode the mouse runs by itself.
    pub fn mode(&mut self) -> Result<Mode, MouseError> {
        protocol::parse_mode(&self.send(&protocol::READ_MODE)?).ok_or(MouseError::Unreadable("a lighting mode"))
    }

    pub fn dpi(&mut self) -> Result<Dpi, MouseError> {
        Dpi::parse(&self.send(&protocol::READ_DPI)?).ok_or(MouseError::Unreadable("a DPI table"))
    }

    /// Whether the mouse is in paint mode: it takes a paint command for no lights only there.
    pub fn is_painting(&mut self) -> Result<bool, MouseError> {
        match self.send(&protocol::report(&[0xC0, 0x01, 0x00, 0x00])) {
            Ok(_) => Ok(true),
            Err(MouseError::Refused(_)) => Ok(false),
            Err(error) => Err(error),
        }
    }

    /// Selects one of the mouse's own lighting modes and saves it in the mouse. This ends
    /// paint mode.
    pub fn set_mode(&mut self, mode: Mode) -> Result<(), MouseError> {
        self.send(&protocol::CONFIG_SESSION)?;
        self.send(&mode.report())?;
        self.send(&protocol::SAVE)?;
        self.send(&protocol::LEAVE_SESSION)?;
        Ok(())
    }

    /// Shows `frame` on the lights, entering paint mode first if the mouse isn't in it.
    pub fn paint(&mut self, frame: &Frame) -> Result<(), MouseError> {
        match self.send(&frame.report()) {
            Err(MouseError::Refused(_)) => {
                self.send(&protocol::PAINT_MODE)?;
                self.send(&protocol::PAINT_SHOWS_AT_ONCE)?;
                self.send(&frame.report()).map(drop)
            }
            sent => sent.map(drop),
        }
    }

    /// Leaves paint mode: the mouse goes back to the lighting mode it runs by itself.
    pub fn stop_painting(&mut self) -> Result<(), MouseError> {
        self.send(&protocol::LEAVE_SESSION).map(drop)
    }

    /// Sets the DPI steps and the one in use, and saves them in the mouse. Changing settings
    /// ends paint mode, so `repaint` is what to put back on the lights afterwards, if they
    /// were being painted; without it the mouse returns to its own lighting mode.
    pub fn set_dpi(&mut self, dpi: &Dpi, repaint: Option<&Frame>) -> Result<(), MouseError> {
        self.send(&protocol::CONFIG_SESSION)?;
        self.send(&dpi.report())?;
        self.send(&protocol::SAVE)?;
        match repaint {
            Some(frame) => {
                self.send(&protocol::PAINT_MODE)?;
                self.send(&protocol::PAINT_SHOWS_AT_ONCE)?;
                self.send(&frame.report())?;
            }
            None => drop(self.send(&protocol::LEAVE_SESSION)?),
        }
        Ok(())
    }
}
