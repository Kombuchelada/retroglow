//! Getting reports to the mouse and its answers back. On Linux that is the mouse's hidraw
//! node, opened with nothing but libc; on Windows and macOS it is hidapi.

use std::fmt;
use std::time::Duration;

use crate::protocol::Report;

/// How long the mouse gets to answer. It answers within a few milliseconds, save for
/// [`crate::protocol::SAVE`], which takes about 55.
pub const REPLY_TIMEOUT: Duration = Duration::from_millis(500);

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TransportError {
    /// No Ducky Secret M Retro is plugged in.
    NotFound,
    /// The mouse is there, and this user may not open it. Holds what to do about that.
    NoPermission(String),
    /// The mouse went away, or the system refused the transfer.
    Io(String),
    /// The mouse took the report and said nothing back in time.
    NoReply,
}

impl fmt::Display for TransportError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            TransportError::NotFound => write!(f, "No Ducky Secret M Retro is connected."),
            TransportError::NoPermission(what_to_do) => write!(f, "{what_to_do}"),
            TransportError::Io(error) => write!(f, "Could not talk to the mouse: {error}"),
            TransportError::NoReply => write!(f, "The mouse did not answer."),
        }
    }
}

/// Something that takes one report and hands back the mouse's answer to it.
pub trait Transport {
    fn exchange(&mut self, report: &Report) -> Result<Report, TransportError>;
}

/// Opens the mouse's command interface.
pub fn open() -> Result<Box<dyn Transport + Send>, TransportError> {
    platform::open().map(|device| Box::new(device) as Box<dyn Transport + Send>)
}

/// Whether a mouse is plugged in, without opening it.
pub fn present() -> bool {
    platform::present()
}

#[cfg(target_os = "linux")]
mod platform {
    use std::fs::{self, File, OpenOptions};
    use std::io::{self, Read, Write};
    use std::os::fd::AsRawFd;
    use std::os::unix::fs::OpenOptionsExt;
    use std::path::PathBuf;
    use std::time::Instant;

    use super::{REPLY_TIMEOUT, Transport, TransportError};
    use crate::protocol::{PRODUCT_ID, REPORT_SIZE, Report, VENDOR_ID, answers};

    pub struct Hidraw {
        node: File,
    }

    /// Whether a hidraw device is the mouse's command interface, from its `uevent` and its
    /// report descriptor. The mouse has three interfaces under one ID; the command one is
    /// the one whose descriptor opens with the vendor-defined usage page FF00.
    pub fn is_command_interface(uevent: &str, descriptor: &[u8]) -> bool {
        let id = format!("HID_ID=0003:{VENDOR_ID:08X}:{PRODUCT_ID:08X}");
        uevent.lines().any(|line| line.eq_ignore_ascii_case(&id)) && descriptor.starts_with(&[0x06, 0x00, 0xFF])
    }

    fn find() -> Option<PathBuf> {
        let mut nodes: Vec<_> = fs::read_dir("/sys/class/hidraw").ok()?.flatten().collect();
        nodes.sort_by_key(|entry| entry.file_name());
        nodes.into_iter().find_map(|entry| {
            let device = entry.path().join("device");
            let uevent = fs::read_to_string(device.join("uevent")).ok()?;
            let descriptor = fs::read(device.join("report_descriptor")).ok()?;
            is_command_interface(&uevent, &descriptor).then(|| PathBuf::from("/dev").join(entry.file_name()))
        })
    }

    pub fn present() -> bool {
        find().is_some()
    }

    pub fn open() -> Result<Hidraw, TransportError> {
        let path = find().ok_or(TransportError::NotFound)?;
        match OpenOptions::new().read(true).write(true).custom_flags(libc::O_NONBLOCK).open(&path) {
            Ok(node) => Ok(Hidraw { node }),
            Err(error) if error.kind() == io::ErrorKind::PermissionDenied => Err(TransportError::NoPermission(format!(
                "No permission to open {}. Retroglow's packages install a udev rule that grants it; \
                 if you built Retroglow yourself, install packaging/linux/70-retroglow.rules, then replug the mouse.",
                path.display()
            ))),
            // The node was there a moment ago: the mouse was just unplugged.
            Err(error) if error.kind() == io::ErrorKind::NotFound => Err(TransportError::NotFound),
            Err(error) => Err(TransportError::Io(format!("{}: {error}", path.display()))),
        }
    }

    impl Hidraw {
        /// Waits up to `timeout_ms` for the mouse to have something to read.
        fn readable(&self, timeout_ms: i32) -> io::Result<bool> {
            let mut poll = libc::pollfd { fd: self.node.as_raw_fd(), events: libc::POLLIN, revents: 0 };
            // SAFETY: `poll` is one valid pollfd for the duration of the call.
            match unsafe { libc::poll(&mut poll, 1, timeout_ms) } {
                -1 => Err(io::Error::last_os_error()),
                _ if poll.revents & (libc::POLLERR | libc::POLLHUP | libc::POLLNVAL) != 0 => {
                    Err(io::Error::new(io::ErrorKind::NotConnected, "the mouse was unplugged"))
                }
                ready => Ok(ready > 0),
            }
        }
    }

    impl Transport for Hidraw {
        fn exchange(&mut self, report: &Report) -> Result<Report, TransportError> {
            let io = |error: io::Error| TransportError::Io(error.to_string());
            let mut reply = [0; REPORT_SIZE];
            // Whatever is waiting answers something sent earlier, by this program or another.
            while self.readable(0).map_err(io)? {
                self.node.read(&mut reply).map_err(io)?;
            }
            // The interface has no report IDs, which hidraw is told with a leading zero.
            let mut out = [0; REPORT_SIZE + 1];
            out[1..].copy_from_slice(report);
            self.node.write_all(&out).map_err(io)?;

            let deadline = Instant::now() + REPLY_TIMEOUT;
            loop {
                let left = deadline.saturating_duration_since(Instant::now());
                if left.is_zero() || !self.readable(left.as_millis() as i32).map_err(io)? {
                    return Err(TransportError::NoReply);
                }
                if self.node.read(&mut reply).map_err(io)? == REPORT_SIZE && answers(report, &reply) {
                    return Ok(reply);
                }
            }
        }
    }
}

#[cfg(not(target_os = "linux"))]
mod platform {
    use std::sync::{Mutex, PoisonError};
    use std::time::Instant;

    use hidapi::{DeviceInfo, HidApi, HidDevice, HidError};

    use super::{REPLY_TIMEOUT, Transport, TransportError};
    use crate::protocol::{PRODUCT_ID, REPORT_SIZE, Report, USAGE_PAGE, VENDOR_ID, answers};

    pub struct Hid {
        device: HidDevice,
    }

    /// hidapi's context. Making one lists every HID device on the machine, so one is made,
    /// kept, and from then on asked about this mouse alone.
    static API: Mutex<Option<HidApi>> = Mutex::new(None);

    /// Whether an entry in hidapi's list is the mouse's command interface: the one of the
    /// mouse's three with the vendor-defined usage page FF00. The page by itself says
    /// nothing, many devices have it: a MacBook's own keyboard and trackpad, for one.
    pub fn is_command_interface(vendor_id: u16, product_id: u16, usage_page: u16) -> bool {
        vendor_id == VENDOR_ID && product_id == PRODUCT_ID && usage_page == USAGE_PAGE
    }

    fn io(error: HidError) -> TransportError {
        TransportError::Io(error.to_string())
    }

    /// Looks for the mouse's command interface and hands what it finds to `then`, along
    /// with the context that can open it.
    fn look<T>(then: impl FnOnce(&HidApi, Option<&DeviceInfo>) -> T) -> Result<T, TransportError> {
        let mut kept = API.lock().unwrap_or_else(PoisonError::into_inner);
        let api = match kept.take() {
            Some(api) => api,
            None => {
                let api = HidApi::new().map_err(io)?;
                // macOS would otherwise take the interface for this program alone.
                #[cfg(target_os = "macos")]
                api.set_open_exclusive(false);
                api
            }
        };
        let api = kept.insert(api);
        api.reset_devices().map_err(io)?;
        api.add_devices(VENDOR_ID, PRODUCT_ID).map_err(io)?;
        let found = api.device_list().find(|device| is_command_interface(device.vendor_id(), device.product_id(), device.usage_page()));
        Ok(then(api, found))
    }

    pub fn present() -> bool {
        look(|_, found| found.is_some()).unwrap_or(false)
    }

    pub fn open() -> Result<Hid, TransportError> {
        let device = look(|api, found| found.map(|info| info.open_device(api)))?.ok_or(TransportError::NotFound)?.map_err(io)?;
        Ok(Hid { device })
    }

    impl Transport for Hid {
        fn exchange(&mut self, report: &Report) -> Result<Report, TransportError> {
            let mut reply = [0; REPORT_SIZE];
            // Whatever is waiting answers something sent earlier, by this program or another.
            while self.device.read_timeout(&mut reply, 0).map_err(io)? > 0 {}
            // The interface has no report IDs, which hidapi is told with a leading zero.
            let mut out = [0; REPORT_SIZE + 1];
            out[1..].copy_from_slice(report);
            self.device.write(&out).map_err(io)?;

            let deadline = Instant::now() + REPLY_TIMEOUT;
            loop {
                let left = deadline.saturating_duration_since(Instant::now());
                if left.is_zero() {
                    return Err(TransportError::NoReply);
                }
                let read = self.device.read_timeout(&mut reply, left.as_millis() as i32).map_err(io)?;
                if read == REPORT_SIZE && answers(report, &reply) {
                    return Ok(reply);
                }
            }
        }
    }
}

pub use platform::is_command_interface;
