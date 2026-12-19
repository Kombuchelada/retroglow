//! Everything a window needs done for it, on a thread of its own: a [`Worker`] kept ticking,
//! the settings loaded and saved, the login helper started and stopped, and this window made
//! the only one. The window's program speaks to it in lines of text ([`crate::lines`]).

use std::fs::File;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};
use std::{fs, io};

use crate::settings::{self, Settings};
use crate::worker::{Command, Opener, Status, Worker};
use crate::{helper, locks, transport};

/// How often the mouse is looked at: for being plugged in or unplugged, and for a press of
/// its DPI button.
const TICK: Duration = Duration::from_secs(1);
/// How often the session looks for another window wanting to open.
const LOOK: Duration = Duration::from_millis(250);
/// A color being dragged changes many times a second. The file is saved this often at most.
const SAVE_EVERY: Duration = Duration::from_millis(100);
/// How long a window that is open gets to close and make way for this one.
const MAKE_WAY: Duration = Duration::from_secs(3);

/// What a session tells its window.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Event {
    /// The saved settings, once, before anything else.
    Settings(Settings),
    /// What is known of the mouse changed. A problem of the session's own, such as a
    /// settings file that can't be saved, is in it in place of the mouse's.
    Status(Status),
    /// Another window is opening: this one should close.
    Close,
}

pub struct Session {
    commands: Option<Sender<Command>>,
    thread: Option<JoinHandle<()>>,
}

impl Session {
    /// Starts a session that keeps its files in `folder` and reports through `tell`, which
    /// is called from the session's thread, save for the first [`Event::Settings`]. A window
    /// that is already open is told to close, and waited for.
    pub fn start(folder: Option<PathBuf>, tell: impl FnMut(Event) + Send + 'static) -> Result<Session, String> {
        Session::start_with(folder, Box::new(transport::open), tell)
    }

    /// [`Session::start`] for a mouse found through `open` instead of over USB.
    pub fn start_with(folder: Option<PathBuf>, open: Opener, mut tell: impl FnMut(Event) + Send + 'static) -> Result<Session, String> {
        let lock = folder.as_deref().map(become_the_window).transpose()?;
        let path = folder.as_ref().map(|folder| folder.join(settings::FILE));
        let (settings, file_problem) = match path.as_deref().map(settings::load) {
            Some(Ok(settings)) => (settings, None),
            Some(Err(unreadable)) => (Settings::default(), Some(unreadable)),
            None => (Settings::default(), Some("Retroglow can't tell where to keep its settings, so they won't be saved.".to_owned())),
        };
        let helper_problem = folder.as_deref().and_then(|folder| helper::start_if_wanted(&settings, folder).err());
        tell(Event::Settings(settings));

        let (commands, receiver) = mpsc::channel();
        let worker = Worker::with_opener(settings, open);
        let thread = thread::spawn(move || {
            let mut running = Running {
                worker,
                folder,
                path,
                unsaved: false,
                last_save: None,
                file_problem,
                helper_problem,
                told: None,
                asked_to_close: false,
                tell: Box::new(tell),
                _lock: lock,
            };
            running.run(&receiver);
        });
        Ok(Session { commands: Some(commands), thread: Some(thread) })
    }

    pub fn send(&self, command: Command) {
        if let Some(commands) = &self.commands {
            // The thread being gone means the session is over: nothing left to tell.
            let _ = commands.send(command);
        }
    }

    /// Ends the session: what was asked is carried out, unsaved settings are saved, and the
    /// mouse is let go of. Dropping the session does the same.
    pub fn finish(&mut self) {
        self.commands = None;
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        self.finish();
    }
}

/// Makes this process the one with the window. A window that's already open is asked to
/// close: a new window comes up in front on every desktop, whereas a program can't be relied
/// on to raise one it already has.
fn become_the_window(folder: &Path) -> Result<File, String> {
    let locking = |error: io::Error| format!("Could not use the lock files in {}: {error}", folder.display());
    let lock = locks::open(folder, locks::WINDOW).map_err(locking)?;
    let wanted = folder.join(locks::WINDOW_WANTED);
    let deadline = Instant::now() + MAKE_WAY;
    loop {
        if locks::try_alone(&lock).map_err(locking)? {
            // Not this window's to act on, whether it was written just now or left behind.
            let _ = fs::remove_file(&wanted);
            return Ok(lock);
        }
        if Instant::now() >= deadline {
            return Err("A Retroglow window is already open and didn't close to make way for this one.".to_owned());
        }
        fs::write(&wanted, []).map_err(locking)?;
        thread::sleep(Duration::from_millis(20));
    }
}

/// The session's thread.
struct Running {
    worker: Worker,
    folder: Option<PathBuf>,
    path: Option<PathBuf>,
    /// Whether the settings have changed since they were last saved.
    unsaved: bool,
    last_save: Option<Instant>,
    file_problem: Option<String>,
    helper_problem: Option<String>,
    /// The status the window was last told.
    told: Option<Status>,
    asked_to_close: bool,
    tell: Box<dyn FnMut(Event) + Send>,
    _lock: Option<File>,
}

impl Running {
    fn run(&mut self, commands: &Receiver<Command>) {
        let mut next_tick = Instant::now();
        loop {
            let mut wait = next_tick.saturating_duration_since(Instant::now()).min(LOOK);
            if let Some(due) = self.save_due() {
                wait = wait.min(due);
            }
            match commands.recv_timeout(wait) {
                Ok(first) => {
                    let asked: Vec<Command> = std::iter::once(first).chain(commands.try_iter()).collect();
                    // Of the settings sent while this thread was busy, only the last matter.
                    let last_settings = asked.iter().rposition(|command| matches!(command, Command::Apply(_)));
                    for (place, command) in asked.into_iter().enumerate() {
                        if !matches!(command, Command::Apply(_)) || Some(place) == last_settings {
                            self.take(command);
                        }
                    }
                }
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => break,
            }
            if Instant::now() >= next_tick {
                self.worker.tick();
                next_tick = Instant::now() + TICK;
            }
            if self.save_due().is_some_and(|due| due.is_zero()) {
                self.save();
            }
            let wanted_elsewhere = self.folder.as_ref().is_some_and(|folder| folder.join(locks::WINDOW_WANTED).exists());
            if wanted_elsewhere && !self.asked_to_close {
                self.asked_to_close = true;
                (self.tell)(Event::Close);
            }
            self.report();
        }
        if self.unsaved {
            self.save();
        }
    }

    fn take(&mut self, command: Command) {
        let before = *self.worker.settings();
        self.worker.handle(command);
        let now = *self.worker.settings();
        self.unsaved |= now != before;
        if now.helper != before.helper && self.folder.is_some() {
            // The helper reads the file as it starts, and ends if the file doesn't ask for it.
            self.save();
            self.helper_problem = self.folder.as_deref().and_then(|folder| helper::set(now.helper, folder).err());
        }
    }

    /// How long until unsaved settings are due to be saved. `None` when there are none.
    fn save_due(&self) -> Option<Duration> {
        self.unsaved.then(|| self.last_save.and_then(|at| SAVE_EVERY.checked_sub(at.elapsed())).unwrap_or(Duration::ZERO))
    }

    fn save(&mut self) {
        self.unsaved = false;
        self.last_save = Some(Instant::now());
        if let Some(path) = &self.path {
            self.file_problem = settings::save(path, self.worker.settings())
                .err()
                .map(|error| format!("Could not save the settings to {}: {error}", path.display()));
        }
    }

    /// Tells the window what is known of the mouse, if that isn't what it was last told.
    fn report(&mut self) {
        let mut status = self.worker.status().clone();
        if let Some(problem) = self.file_problem.as_ref().or(self.helper_problem.as_ref()) {
            status.problem = Some(problem.clone());
        }
        if self.told.as_ref() != Some(&status) {
            self.told = Some(status.clone());
            (self.tell)(Event::Status(status));
        }
    }
}
