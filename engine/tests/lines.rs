//! The lines the engine and its windows say to each other, against the examples in
//! `docs/engine-lines.txt` that the windows' own tests read too.

use retroglow_engine::lines;
use retroglow_engine::protocol::{Dpi, Mode, REPORT_SIZE, Rgb};
use retroglow_engine::session::Event;
use retroglow_engine::settings::{Indicator, Settings};
use retroglow_engine::worker::{Command, Status};

/// The example called `name`.
fn example(name: &str) -> &'static str {
    let examples = include_str!("../../docs/engine-lines.txt");
    let found = examples.lines().find_map(|line| line.strip_prefix(name).and_then(|rest| rest.strip_prefix(": ")));
    found.unwrap_or_else(|| panic!("docs/engine-lines.txt has no example called {name}"))
}

fn custom() -> Settings {
    Settings { custom: true, color: Rgb::new(0x00, 0xFF, 0x80), brightness: 35, indicator: Indicator::Lit, helper: true }
}

/// The DPI table the mouse comes with, on its second step.
fn factory_dpi() -> Dpi {
    let mut answer = [0; REPORT_SIZE];
    answer[..31].copy_from_slice(&[
        0x52, 0x40, 0x00, 0x00, 0x01, 0x07, 0x03, 0x07, 0x0B, 0x0F, 0x17, 0x1F, 0x31, 0x03, 0x07, 0x0B, 0x0F, 0x17, 0x1F, 0x31, 0, 0, 0, 0,
        0, 0, 0, 0, 0x04, 0x0A, 0x10,
    ]);
    Dpi::parse(&answer).expect("the factory table")
}

#[test]
fn the_engine_says_its_settings() {
    assert_eq!(lines::event(&Event::Settings(Settings::default())), example("settings-default"));
    assert_eq!(lines::event(&Event::Settings(custom())), example("settings-custom"));
}

#[test]
fn the_engine_says_what_it_knows_of_the_mouse() {
    let connected = Status {
        connected: true,
        firmware: Some("V1.00.07".to_owned()),
        mode: Some(Mode::Breathe),
        dpi: Some(factory_dpi()),
        problem: None,
    };
    assert_eq!(lines::event(&Event::Status(connected)), example("status-connected"));
    assert_eq!(lines::event(&Event::Status(Status::default())), example("status-absent"));

    let no_permission = Status { problem: Some("No permission to open /dev/hidraw2. Replug the mouse.".to_owned()), ..Status::default() };
    assert_eq!(lines::event(&Event::Status(no_permission)), example("status-no-permission"));

    let refused = Status {
        connected: true,
        firmware: Some("V1.00.07".to_owned()),
        mode: Some(Mode::Static),
        dpi: None,
        problem: Some("The mouse refused command 52 40.".to_owned()),
    };
    assert_eq!(lines::event(&Event::Status(refused)), example("status-refused"));
}

#[test]
fn a_problem_or_firmware_name_can_t_break_a_line_in_two() {
    let status = Status {
        connected: true,
        firmware: Some("V1 beta\n".to_owned()),
        problem: Some("Could not save:\nthe disk is full".to_owned()),
        ..Status::default()
    };
    assert_eq!(lines::event(&Event::Status(status)), "status connected=yes firmware=V1beta problem=Could not save: the disk is full");
}

#[test]
fn the_engine_says_when_to_close() {
    assert_eq!(lines::event(&Event::Close), example("close"));
}

#[test]
fn a_window_s_lines_are_read() {
    assert_eq!(lines::command(example("apply")), Ok(Command::Apply(custom())));
    let off = Settings { custom: false, color: Rgb::new(0xFF, 0x42, 0x00), brightness: 100, indicator: Indicator::Off, helper: false };
    assert_eq!(lines::command(example("apply-off")), Ok(Command::Apply(off)));
    assert_eq!(lines::command(example("mode-cycle")), Ok(Command::SetMode(Mode::ColorCycle)));
    assert_eq!(lines::command(example("mode-breathe")), Ok(Command::SetMode(Mode::Breathe)));
    assert_eq!(lines::command(example("mode-interactive")), Ok(Command::SetMode(Mode::Interactive)));
    assert_eq!(lines::command(example("mode-static")), Ok(Command::SetMode(Mode::Static)));
    assert_eq!(lines::command(example("mode-off")), Ok(Command::SetMode(Mode::Off)));
    // A person's third step is the mouse's step 2, and their seventh its step 6.
    assert_eq!(lines::command(example("step")), Ok(Command::SetStep(2)));
    assert_eq!(lines::command(example("value")), Ok(Command::SetStepValue { step: 6, dpi: 16_000 }));
}

#[test]
fn a_line_that_would_change_something_unasked_is_refused() {
    let refused = [
        // A setting left out would go back to its default.
        "apply custom=on color=00FF80 brightness=35 indicator=lit",
        "apply custom=on color=00FF80 brightness=35 indicator=lit helper=on speed=3",
        "apply custom=yes color=00FF80 brightness=35 indicator=lit helper=on",
        "apply custom=on color=00FF80 brightness=0 indicator=lit helper=on",
        "mode disco",
        "mode",
        "step 0",
        "step 8",
        "step 3 4",
        "value 3",
        "value 3 50",
        "value 3 16100",
        "value 8 1600",
        "paint FF0000",
        "",
    ];
    for line in refused {
        assert!(lines::command(line).is_err(), "\"{line}\" was taken as {:?}", lines::command(line));
    }
}
