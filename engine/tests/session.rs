//! A session as a window has it: what it reports, what it leaves in the settings file, and
//! how two of them on one folder sort out which has the window. The mouse is the stand-in
//! from `support`; the folder is a new one for each test.

mod support;

use std::path::PathBuf;
use std::sync::mpsc::{self, Receiver};
use std::time::{Duration, Instant};
use std::{fs, thread};

use retroglow_engine::protocol::{Mode, Rgb};
use retroglow_engine::session::{Event, Session};
use retroglow_engine::settings::{self, Indicator, Settings};
use retroglow_engine::worker::Command;
use support::{FakeMouse, State};

/// Long enough for a session's thread to get to anything it is going to do.
const SOON: Duration = Duration::from_secs(5);

struct Folder(PathBuf);

impl Folder {
    fn new(test: &str) -> Folder {
        let path = std::env::temp_dir().join(format!("retroglow-session-test-{}-{test}", std::process::id()));
        let _ = fs::remove_dir_all(&path);
        Folder(path)
    }

    fn settings_file(&self) -> PathBuf {
        self.0.join(settings::FILE)
    }
}

impl Drop for Folder {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn start(folder: &Folder, mouse: &FakeMouse) -> (Session, Receiver<Event>) {
    let (sender, events) = mpsc::channel();
    let session = Session::start_with(Some(folder.0.clone()), mouse.opener(), move |event| drop(sender.send(event)))
        .expect("nothing else has the window");
    (session, events)
}

fn green() -> Settings {
    Settings { custom: true, color: Rgb::new(0x00, 0xFF, 0x00), brightness: 80, indicator: Indicator::Lit, helper: false }
}

#[test]
fn a_window_is_told_the_settings_first_and_then_of_the_mouse() {
    let (folder, mouse) = (Folder::new("told"), FakeMouse::new());
    let (_session, events) = start(&folder, &mouse);

    assert_eq!(events.recv_timeout(SOON), Ok(Event::Settings(Settings::default())));
    let Ok(Event::Status(status)) = events.recv_timeout(SOON) else { panic!("the mouse is reported next") };
    assert!(status.connected);
    assert_eq!(status.firmware.as_deref(), Some("V1.00.07"));
    assert_eq!(status.mode, Some(Mode::Breathe));
    assert_eq!(status.dpi.map(|dpi| (dpi.step(), dpi.value(6))), Some((1, 5000)));
    assert_eq!(status.problem, None);
}

#[test]
fn what_a_window_asked_last_is_on_the_mouse_and_in_the_file_when_the_session_ends() {
    let (folder, mouse) = (Folder::new("saved"), FakeMouse::new());
    let (mut session, _events) = start(&folder, &mouse);
    // As a color being dragged sends them: many, quicker than the file is saved. The first
    // is saved at once, so the rest fall inside the wait before the next save.
    session.send(Command::Apply(Settings { brightness: 20, ..green() }));
    let saved_once = Instant::now();
    while !folder.settings_file().exists() {
        assert!(saved_once.elapsed() < SOON, "the first change is saved without waiting");
        thread::sleep(Duration::from_millis(1));
    }
    for brightness in [40, 60] {
        session.send(Command::Apply(Settings { brightness, ..green() }));
    }
    session.send(Command::Apply(green()));
    session.finish();

    assert_eq!(
        fs::read_to_string(folder.settings_file()).expect("saved"),
        "# Retroglow settings. Retroglow rewrites this file when you change something in its window.\n\
         custom = on\ncolor = 00FF00\nbrightness = 80\nindicator = lit\nhelper = off\n"
    );
    let device = mouse.device();
    assert_eq!(device.state, State::Paint, "the color stays on the mouse after the window closes");
    assert_eq!(device.lights[0], [0x00, 0xCC, 0x00], "green at 80%");
    drop(device);

    // The next window starts from what was saved.
    let (_session, events) = start(&folder, &mouse);
    assert_eq!(events.recv_timeout(SOON), Ok(Event::Settings(green())));
}

#[test]
fn choosing_one_of_the_mouse_s_modes_is_remembered_as_no_custom_color() {
    let (folder, mouse) = (Folder::new("mode"), FakeMouse::new());
    fs::create_dir_all(&folder.0).unwrap();
    fs::write(folder.settings_file(), settings::format(&green())).unwrap();
    let (mut session, _events) = start(&folder, &mouse);
    session.send(Command::SetMode(Mode::Off));
    session.finish();

    assert_eq!(settings::load(&folder.settings_file()), Ok(Settings { custom: false, ..green() }));
    assert_eq!(mouse.device().saved_mode, 0x04);
    assert_eq!(mouse.device().state, State::Idle, "or the next start would paint over the mode");
}

#[test]
fn a_settings_file_that_can_t_be_read_is_said_and_left_alone_until_something_changes() {
    let (folder, mouse) = (Folder::new("unreadable"), FakeMouse::new());
    fs::create_dir_all(&folder.0).unwrap();
    fs::write(folder.settings_file(), "brightness = bright\n").unwrap();
    let (mut session, events) = start(&folder, &mouse);

    assert_eq!(events.recv_timeout(SOON), Ok(Event::Settings(Settings::default())));
    let Ok(Event::Status(status)) = events.recv_timeout(SOON) else { panic!("a status follows") };
    let problem = status.problem.expect("the file is why the settings are the defaults");
    assert!(problem.contains("settings.conf") && problem.contains("bright"), "{problem}");
    assert!(status.connected, "and the mouse is still shown");

    session.finish();
    assert_eq!(fs::read_to_string(folder.settings_file()).unwrap(), "brightness = bright\n", "closing the window didn't overwrite it");
}

#[test]
fn a_second_window_has_the_first_close_and_takes_its_place() {
    let (folder, mouse) = (Folder::new("second"), FakeMouse::new());
    let (mut first, first_events) = start(&folder, &mouse);

    let opening = {
        let (path, mouse) = (folder.0.clone(), mouse.clone());
        thread::spawn(move || {
            let (sender, events) = mpsc::channel();
            let session = Session::start_with(Some(path), mouse.opener(), move |event| drop(sender.send(event)));
            (session, events)
        })
    };
    let told_to_close = std::iter::from_fn(|| first_events.recv_timeout(SOON).ok()).any(|event| event == Event::Close);
    assert!(told_to_close, "the first window is told to make way");
    assert!(!opening.is_finished(), "and the second waits for it to");
    first.finish();

    let (second, second_events) = opening.join().unwrap();
    assert!(second.is_ok(), "{:?}", second.err());
    // It has the mouse to itself, and isn't told to close by what it asked for itself.
    let news: Vec<Event> = std::iter::from_fn(|| second_events.recv_timeout(Duration::from_millis(600)).ok()).collect();
    assert!(matches!(news.as_slice(), [Event::Settings(_), Event::Status(status)] if status.connected), "{news:?}");
}

#[test]
fn a_window_that_won_t_close_is_not_waited_for_forever() {
    let (folder, mouse) = (Folder::new("stuck"), FakeMouse::new());
    // A first window that never acts on being told to close.
    let (_first, _first_events) = start(&folder, &mouse);

    let second = Session::start_with(Some(folder.0.clone()), mouse.opener(), |_| {});
    let error = second.err().expect("the window is taken");
    assert!(error.contains("already open"), "{error}");
}
