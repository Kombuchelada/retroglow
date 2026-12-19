//! What the worker leaves the mouse as, checked on a stand-in that behaves as the real mouse
//! was seen to (`support`).

mod support;

use retroglow_engine::protocol::{Mode, Rgb};
use retroglow_engine::settings::{Indicator, Settings};
use retroglow_engine::worker::{Command, Worker};
use support::{FACTORY_DPI, FakeMouse, State};

const GREEN: [u8; 3] = [0x00, 0xFF, 0x00];
const DARK: [u8; 3] = [0x00, 0x00, 0x00];

/// Settings that paint the mouse green, with the DPI light showing the step.
fn green() -> Settings {
    Settings { custom: true, color: Rgb::new(0x00, 0xFF, 0x00), brightness: 100, indicator: Indicator::DpiStep, helper: false }
}

fn worker(mouse: &FakeMouse, settings: Settings) -> Worker {
    Worker::with_opener(settings, mouse.opener())
}

#[test]
fn a_custom_color_is_painted_on_every_light_with_the_dpi_light_showing_the_step() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, green());
    worker.tick();

    let device = mouse.device();
    assert_eq!(device.state, State::Paint);
    // The wheel and the strip (light 3 is not a light), then the DPI light: the mouse is on
    // its second step, which the mouse itself shows as two segments of four.
    assert_eq!(device.lights, [GREEN, GREEN, GREEN, DARK, GREEN, GREEN, GREEN, GREEN, GREEN, DARK, DARK]);
    assert_eq!(device.saves, 0, "painting stores nothing in the mouse");
}

#[test]
fn brightness_dims_the_painted_color() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, Settings { brightness: 50, indicator: Indicator::Off, ..green() });
    worker.tick();

    let dim = [0x00, 0x7F, 0x00];
    assert_eq!(mouse.device().lights, [dim, dim, dim, DARK, dim, dim, dim, DARK, DARK, DARK, DARK]);
}

#[test]
fn the_color_is_painted_again_after_the_mouse_loses_power() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, green());
    worker.tick();

    // Power lost and back between two looks: the same mouse, answering, but dark.
    mouse.device().replug();
    worker.tick();

    let device = mouse.device();
    assert_eq!(device.state, State::Paint);
    assert_eq!(device.lights[0], GREEN);
}

#[test]
fn the_color_is_painted_on_a_mouse_plugged_in_later() {
    let mouse = FakeMouse::new();
    mouse.device().plugged_in = false;
    let mut worker = worker(&mouse, green());
    worker.tick();
    assert!(!worker.status().connected);
    assert_eq!(worker.status().problem, None, "no mouse is not a problem to report");

    mouse.device().replug();
    worker.tick();
    assert!(worker.status().connected);
    assert_eq!(mouse.device().lights[0], GREEN);

    mouse.device().plugged_in = false;
    worker.tick();
    assert!(!worker.status().connected, "unplugging is noticed");
    assert_eq!(worker.status().problem, None, "and is not a problem to report either");
}

#[test]
fn the_painted_dpi_light_follows_the_dpi_button() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, green());
    worker.tick();

    mouse.device().press_dpi_button();
    worker.tick();

    assert_eq!(worker.status().dpi.map(|dpi| dpi.step()), Some(2));
    assert_eq!(mouse.device().lights[7..], [GREEN, GREEN, GREEN, DARK], "three segments for the third step");
}

#[test]
fn nothing_is_sent_to_paint_what_is_already_painted() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, green());
    worker.tick();
    mouse.device().log.clear();
    worker.tick();

    let paints = mouse.device().log.iter().filter(|report| report[0] == 0xC0 && report[1] == 0x01).count();
    assert_eq!(paints, 1, "one empty paint command to ask whether the mouse still paints, and no frame");
}

#[test]
fn choosing_a_lighting_mode_saves_it_in_the_mouse_and_ends_the_painting() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, green());
    worker.tick();
    worker.handle(Command::SetMode(Mode::Static));

    let device = mouse.device();
    assert_eq!(device.saved_mode, 0x03);
    assert_eq!(device.state, State::Idle, "left running the mode by itself");
    assert!(!worker.settings().custom, "a mode of the mouse's own takes the painted color's place");
    assert_eq!(worker.status().mode, Some(Mode::Static));
    drop(device);

    // And it stays so: the next look doesn't paint over it.
    worker.tick();
    assert_eq!(mouse.device().state, State::Idle);
}

#[test]
fn turning_the_custom_color_off_gives_the_lights_back_to_the_mouse() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, green());
    worker.tick();
    worker.handle(Command::Apply(Settings { custom: false, ..green() }));

    let device = mouse.device();
    assert_eq!(device.state, State::Idle);
    assert_eq!(device.mode, 0x01, "back on the mode it had saved");
    assert_eq!(device.saves, 0);
}

#[test]
fn a_mouse_left_painted_by_an_earlier_run_is_given_its_lights_back() {
    let mouse = FakeMouse::new();
    worker(&mouse, green()).tick();
    assert_eq!(mouse.device().state, State::Paint);

    // Another run, whose settings ask for no painted color.
    let mut later = worker(&mouse, Settings::default());
    later.tick();
    assert_eq!(mouse.device().state, State::Idle);
}

#[test]
fn choosing_a_dpi_step_saves_it_and_leaves_the_rest_of_the_table_alone() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, Settings::default());
    worker.tick();
    worker.handle(Command::SetStep(4));

    let device = mouse.device();
    let mut expected = FACTORY_DPI;
    expected[0] = 0x04;
    assert_eq!(device.saved_dpi[..FACTORY_DPI.len()], expected);
    assert_eq!(device.state, State::Idle);
    assert_eq!(worker.status().dpi.map(|dpi| dpi.step()), Some(4));
}

#[test]
fn changing_a_step_s_dpi_saves_it_in_the_table_the_mouse_has_now() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, Settings::default());
    worker.tick();
    // The DPI button, pressed since the worker last looked.
    mouse.device().press_dpi_button();
    worker.handle(Command::SetStepValue { step: 6, dpi: 6400 });

    let device = mouse.device();
    let mut expected = FACTORY_DPI;
    expected[0] = 0x02;
    // 6400 DPI is stored as 0x3F, in the seventh place of each copy.
    expected[8] = 0x3F;
    expected[15] = 0x3F;
    assert_eq!(device.saved_dpi[..FACTORY_DPI.len()], expected, "the step the button chose is kept");
    assert_eq!(device.saves, 1);
}

#[test]
fn a_dpi_change_while_painted_leaves_the_mouse_painted() {
    let mouse = FakeMouse::new();
    let mut worker = worker(&mouse, green());
    worker.tick();
    worker.handle(Command::SetStep(0));

    let device = mouse.device();
    assert_eq!(device.saved_dpi[0], 0x00);
    assert_eq!(device.state, State::Paint);
    assert_eq!(device.lights[7..], [GREEN, DARK, DARK, DARK], "and the DPI light shows the new step");
    assert_eq!(device.lights[0], GREEN);
}

#[test]
fn a_mouse_this_user_may_not_open_is_reported_with_what_to_do() {
    let mouse = FakeMouse::new();
    mouse.device().permitted = false;
    let mut worker = worker(&mouse, green());
    worker.tick();

    assert!(!worker.status().connected);
    assert_eq!(worker.status().problem.as_deref(), Some("No permission to open the mouse."));

    // Permission given, as by a udev rule: found at the next look, and the problem gone.
    mouse.device().permitted = true;
    worker.tick();
    assert!(worker.status().connected);
    assert_eq!(worker.status().problem, None);
}

#[test]
fn a_mouse_that_opens_and_takes_no_reports_is_reported_for_as_long_as_that_lasts() {
    let mouse = FakeMouse::new();
    mouse.device().reachable = false;
    let mut worker = worker(&mouse, green());
    for look in 1..=2 {
        worker.tick();
        assert!(!worker.status().connected, "look {look}");
        assert_eq!(worker.status().problem.as_deref(), Some("Could not talk to the mouse: the transfer was refused"), "look {look}");
    }

    mouse.device().reachable = true;
    worker.tick();
    assert!(worker.status().connected);
    assert_eq!(worker.status().problem, None);
    assert_eq!(mouse.device().lights[0], GREEN);
}

#[test]
fn a_mouse_that_refuses_a_command_stays_connected_with_the_refusal_shown() {
    let mouse = FakeMouse::new();
    // A firmware that doesn't have the DPI table where V1.00.07 has it.
    mouse.device().refuses.push([0x52, 0x40]);
    let mut worker = worker(&mouse, Settings::default());
    worker.tick();

    assert!(worker.status().connected);
    assert_eq!(worker.status().firmware.as_deref(), Some("V1.00.07"));
    let problem = worker.status().problem.clone().expect("the refusal is shown");
    assert!(problem.contains("52 40"), "{problem}");
    assert_eq!(mouse.device().saves, 0);
}
