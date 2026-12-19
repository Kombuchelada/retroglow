//! Retroglow's engine: everything Retroglow does with the Ducky Secret M Retro mouse. The
//! windows in `linux/`, `macos/` and `windows/` draw the controls and run this program to act
//! on them.
//!
//! - [`protocol`] builds the reports the mouse takes and reads its answers. Pure, no I/O.
//! - [`transport`] carries reports to the mouse and back, in each system's way.
//! - [`mouse`] is what Retroglow does with the mouse, as sequences of reports.
//! - [`settings`] is what Retroglow remembers between runs, in a file.
//! - [`worker`] keeps the mouse as the settings say: it finds the mouse, paints it, and
//!   follows the DPI button.
//! - [`session`] runs a worker for a window, with the settings file, the login helper and
//!   the lock files ([`locks`]) around it.
//! - [`lines`] is how a window talks to a session: lines of text over this program's
//!   standard input and output. [`engine`] is the command line and the loop that does it.
//! - [`helper`] is the engine with no window, started at login to put a painted color back.

pub mod engine;
pub mod helper;
pub mod lines;
pub mod locks;
pub mod mouse;
pub mod protocol;
pub mod session;
pub mod settings;
pub mod transport;
pub mod worker;
