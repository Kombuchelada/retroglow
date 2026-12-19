//! The lock files that keep Retroglow's processes out of each other's way. Only one of them
//! may talk to the mouse at a time: an answer read by one would be missed by the other.
//!
//! - Whatever shows the window holds [`WINDOW`] for as long as it runs.
//! - The login helper takes [`WINDOW`] shared for each look at the mouse, so it gets it only
//!   while no window is open, and a window opening waits for the look to end.
//! - The login helper holds [`HELPER`] for as long as it runs, which keeps it to one.
//!
//! The system lets go of a lock when its process ends, however it ends.

use std::fs::{self, File, OpenOptions, TryLockError};
use std::io;
use std::path::Path;

pub const WINDOW: &str = "window.lock";
pub const HELPER: &str = "helper.lock";
/// Made by a window that wants to open while another has [`WINDOW`]: the other one closes.
pub const WINDOW_WANTED: &str = "window.wanted";

/// Opens the lock file `name` in `folder`, making both if need be. Nothing is locked yet.
pub fn open(folder: &Path, name: &str) -> io::Result<File> {
    fs::create_dir_all(folder)?;
    OpenOptions::new().create(true).truncate(false).write(true).open(folder.join(name))
}

fn taken(tried: Result<(), TryLockError>) -> io::Result<bool> {
    match tried {
        Ok(()) => Ok(true),
        Err(TryLockError::WouldBlock) => Ok(false),
        Err(TryLockError::Error(error)) => Err(error),
    }
}

/// Takes the lock for this process alone. `false` when another process has it in any way.
pub fn try_alone(file: &File) -> io::Result<bool> {
    taken(file.try_lock())
}

/// Takes the lock along with anyone else who takes it shared. `false` when a process has it
/// for itself alone.
pub fn try_shared(file: &File) -> io::Result<bool> {
    taken(file.try_lock_shared())
}

/// Whether some process holds the lock `name` in `folder` for itself alone.
pub fn held(folder: &Path, name: &str) -> bool {
    match OpenOptions::new().read(true).open(folder.join(name)) {
        // Closing the file gives a lock that was got back at once.
        Ok(file) => matches!(try_shared(&file), Ok(false)),
        Err(_) => false,
    }
}
