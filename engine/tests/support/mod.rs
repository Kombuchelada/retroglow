//! A stand-in for the mouse that behaves as the real one was seen to, command by command, in
//! the captures behind `docs/PROTOCOL.md`: what it takes in which state, what it refuses,
//! what it keeps when a session ends and what it loses.
#![allow(dead_code)]

use std::sync::{Arc, Mutex, MutexGuard};

use retroglow_engine::protocol::{REPORT_SIZE, Report};
use retroglow_engine::transport::{Transport, TransportError};
use retroglow_engine::worker::Opener;

/// The DPI block of a mouse as it comes from the factory, on its second step: byte 4 on of
/// the real answer to `52 40`.
pub const FACTORY_DPI: [u8; 27] = [
    0x01, 0x07, 0x03, 0x07, 0x0B, 0x0F, 0x17, 0x1F, 0x31, 0x03, 0x07, 0x0B, 0x0F, 0x17, 0x1F, 0x31, 0, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x0A,
    0x10,
];
/// The real answer to `12 20`, from byte 4: "V1.00.07".
const FIRMWARE: [u8; 30] =
    [0x1A, 0, 0, 0, 0x56, 0, 0x31, 0, 0x2E, 0, 0x30, 0, 0x30, 0, 0x2E, 0, 0x30, 0, 0x37, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum State {
    /// Outside any session: running its own lighting mode, refusing changes.
    Idle,
    Config,
    Paint,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Device {
    pub plugged_in: bool,
    /// Whether the system lets this user open it.
    pub permitted: bool,
    /// Whether reports get through to it. One that opens and takes none is what a system
    /// that refuses the transfer looks like.
    pub reachable: bool,
    pub state: State,
    /// What the mouse is doing now, and what it goes back to when a session ends or it
    /// loses power.
    pub mode: u8,
    pub saved_mode: u8,
    pub dpi: [u8; REPORT_SIZE - 4],
    pub saved_dpi: [u8; REPORT_SIZE - 4],
    /// The colors painted on lights 0 to 10, while in paint mode.
    pub lights: [[u8; 3]; 11],
    /// First bytes of commands this mouse refuses though the real one takes them, as a
    /// mouse with other firmware might.
    pub refuses: Vec<[u8; 2]>,
    /// How many times something was saved to the mouse's own storage.
    pub saves: usize,
    /// Every report sent, first bytes only.
    pub log: Vec<[u8; 2]>,
}

impl Device {
    fn new() -> Device {
        let mut dpi = [0; REPORT_SIZE - 4];
        dpi[..FACTORY_DPI.len()].copy_from_slice(&FACTORY_DPI);
        Device {
            plugged_in: true,
            permitted: true,
            reachable: true,
            state: State::Idle,
            mode: 0x01,
            saved_mode: 0x01,
            dpi,
            saved_dpi: dpi,
            lights: [[0; 3]; 11],
            refuses: Vec::new(),
            saves: 0,
            log: Vec::new(),
        }
    }

    /// The mouse losing power and getting it back: it forgets everything not saved.
    pub fn replug(&mut self) {
        self.state = State::Idle;
        self.mode = self.saved_mode;
        self.dpi = self.saved_dpi;
        self.lights = [[0; 3]; 11];
        self.plugged_in = true;
    }

    /// A press of the DPI button: the next step, kept by the mouse itself.
    pub fn press_dpi_button(&mut self) {
        self.dpi[0] = (self.dpi[0] + 1) % self.dpi[1];
        self.saved_dpi[0] = self.dpi[0];
    }

    fn answer(&mut self, report: &Report) -> Report {
        let mut reply = [0; REPORT_SIZE];
        reply[..2].copy_from_slice(&report[..2]);
        let accepted = match (report[0], report[1], self.state) {
            _ if self.refuses.contains(&[report[0], report[1]]) => false,
            (0x12, 0x20, _) => {
                reply[4..4 + FIRMWARE.len()].copy_from_slice(&FIRMWARE);
                reply[4 + FIRMWARE.len()..].fill(0xFF);
                true
            }
            (0x52, 0x28, _) => {
                reply[4] = self.mode;
                true
            }
            (0x52, 0x40, _) => {
                reply[4..].copy_from_slice(&self.dpi);
                true
            }
            (0x41, 0x01, _) => {
                self.state = State::Config;
                true
            }
            (0x41, 0x02, _) => {
                self.state = State::Paint;
                self.lights = [[0; 3]; 11];
                true
            }
            (0x41, 0x00, _) => {
                self.state = State::Idle;
                self.mode = self.saved_mode;
                self.dpi = self.saved_dpi;
                true
            }
            (0x51, 0x28, State::Config) if report[4] <= 0x04 => {
                self.mode = report[4];
                true
            }
            (0x51, 0x40, State::Config) => {
                self.dpi.copy_from_slice(&report[4..]);
                // This write is answered with the whole of what was written.
                reply = *report;
                true
            }
            // Saving outside a session was never tried on the real mouse. This one refuses
            // it, so the engine is held to the order that was seen to work.
            (0x50, 0x55, State::Config) => {
                self.saved_mode = self.mode;
                self.saved_dpi = self.dpi;
                self.saves += 1;
                true
            }
            (0xC0, 0xF0, State::Paint) => true,
            (0xC0, 0x00, State::Paint) => {
                self.lights = [[report[4], report[5], report[6]]; 11];
                true
            }
            (0xC0, 0x01, State::Paint) => {
                for entry in report[4..].as_chunks::<4>().0.iter().take(usize::from(report[2])) {
                    if let Some(light) = self.lights.get_mut(usize::from(entry[0])) {
                        light.copy_from_slice(&entry[1..]);
                    }
                }
                true
            }
            _ => false,
        };
        if !accepted {
            reply = [0; REPORT_SIZE];
            reply[..2].copy_from_slice(&[0xFF, 0xAA]);
            reply[4..7].copy_from_slice(&report[..3]);
        }
        reply
    }
}

/// A [`Device`] that a test and the code under test both hold.
#[derive(Clone)]
pub struct FakeMouse(Arc<Mutex<Device>>);

impl FakeMouse {
    pub fn new() -> FakeMouse {
        FakeMouse(Arc::new(Mutex::new(Device::new())))
    }

    pub fn device(&self) -> MutexGuard<'_, Device> {
        self.0.lock().expect("no test panics while holding the device")
    }

    /// What finds and opens this mouse, in place of the search over USB.
    pub fn opener(&self) -> Opener {
        let mouse = self.clone();
        Box::new(move || {
            let device = mouse.device();
            if !device.plugged_in {
                Err(TransportError::NotFound)
            } else if !device.permitted {
                Err(TransportError::NoPermission("No permission to open the mouse.".to_owned()))
            } else {
                Ok(Box::new(mouse.clone()) as Box<dyn Transport + Send>)
            }
        })
    }
}

impl Transport for FakeMouse {
    fn exchange(&mut self, report: &Report) -> Result<Report, TransportError> {
        let mut device = self.device();
        if !device.plugged_in {
            return Err(TransportError::Io("the mouse was unplugged".to_owned()));
        }
        if !device.reachable {
            return Err(TransportError::Io("the transfer was refused".to_owned()));
        }
        device.log.push([report[0], report[1]]);
        Ok(device.answer(report))
    }
}
