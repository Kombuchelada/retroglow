//! The reports Retroglow sends and the answers it reads, against what the real mouse
//! (firmware V1.00.07) sent and took while its protocol was being worked out. The bytes here
//! are from those captures, not from this program.

use retroglow_engine::protocol::{self, Dpi, Frame, Mode, REPORT_SIZE, Report, Rgb};

fn report(bytes: &[u8]) -> Report {
    let mut report = [0; REPORT_SIZE];
    report[..bytes.len()].copy_from_slice(bytes);
    report
}

/// The answer to `52 40` from a mouse on its second step with the DPI table it came with.
const DPI_ANSWER: [u8; 31] = [
    0x52, 0x40, 0x00, 0x00, 0x01, 0x07, 0x03, 0x07, 0x0B, 0x0F, 0x17, 0x1F, 0x31, 0x03, 0x07, 0x0B, 0x0F, 0x17, 0x1F, 0x31, 0, 0, 0, 0, 0,
    0, 0, 0, 0x04, 0x0A, 0x10,
];

#[test]
fn the_firmware_version_is_read_from_the_mouse_s_answer() {
    let mut answer = [0xFF; REPORT_SIZE];
    answer[..34].copy_from_slice(&[
        0x12, 0x20, 0x00, 0x00, 0x1A, 0x00, 0x00, 0x00, 0x56, 0x00, 0x31, 0x00, 0x2E, 0x00, 0x30, 0x00, 0x30, 0x00, 0x2E, 0x00, 0x30, 0x00,
        0x37, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    ]);
    assert_eq!(protocol::parse_firmware_version(&answer), "V1.00.07");
}

#[test]
fn the_lighting_mode_is_read_from_the_mouse_s_answer() {
    assert_eq!(protocol::parse_mode(&report(&[0x52, 0x28, 0x00, 0x00, 0x01])), Some(Mode::Breathe));
    assert_eq!(protocol::parse_mode(&report(&[0x52, 0x28, 0x00, 0x00, 0x03])), Some(Mode::Static));
    // Not one of the five the mouse has: it refused to be set to it.
    assert_eq!(protocol::parse_mode(&report(&[0x52, 0x28, 0x00, 0x00, 0x05])), None);
}

#[test]
fn each_lighting_mode_is_set_with_the_code_the_mouse_showed_for_it() {
    // The codes the mouse reported as its own button stepped through the modes.
    let codes = [(Mode::ColorCycle, 0x00), (Mode::Breathe, 0x01), (Mode::Interactive, 0x02), (Mode::Static, 0x03), (Mode::Off, 0x04)];
    for (mode, code) in codes {
        assert_eq!(mode.report(), report(&[0x51, 0x28, 0x00, 0x00, code]), "{mode:?}");
    }
}

#[test]
fn a_refusal_is_told_from_an_answer() {
    let refusal = report(&[0xFF, 0xAA, 0x00, 0x00, 0x52, 0x29]);
    assert!(protocol::refused(&refusal));
    assert!(protocol::answers(&report(&[0x52, 0x29]), &refusal), "a refusal answers the report it names");
    assert!(!protocol::answers(&report(&[0x52, 0x28]), &refusal), "and no other");

    let answer = report(&[0x52, 0x28, 0x00, 0x00, 0x01]);
    assert!(!protocol::refused(&answer));
    assert!(protocol::answers(&report(&[0x52, 0x28]), &answer));
    assert!(!protocol::answers(&report(&[0x52, 0x40]), &answer));
}

#[test]
fn the_dpi_steps_are_read_as_hundreds() {
    let dpi = Dpi::parse(&report(&DPI_ANSWER)).expect("the factory table");
    assert_eq!(dpi.step(), 1);
    assert_eq!((0..Dpi::STEPS).map(|step| dpi.value(step)).collect::<Vec<_>>(), [400, 800, 1200, 1600, 2400, 3200, 5000]);
}

#[test]
fn choosing_a_step_sends_the_table_back_with_only_the_step_changed() {
    let mut dpi = Dpi::parse(&report(&DPI_ANSWER)).expect("the factory table");
    dpi.set_step(2);
    // What the mouse took, and moved to its third step for.
    let mut taken = DPI_ANSWER;
    taken[..5].copy_from_slice(&[0x51, 0x40, 0x00, 0x00, 0x02]);
    assert_eq!(dpi.report(), report(&taken));
}

#[test]
fn a_step_s_dpi_is_set_in_both_copies_of_the_table() {
    let mut dpi = Dpi::parse(&report(&DPI_ANSWER)).expect("the factory table");
    dpi.set_value(4, 2000);
    let mut expected = DPI_ANSWER;
    expected[..2].copy_from_slice(&[0x51, 0x40]);
    // 2000 DPI is stored as 0x13, in the fifth place of each copy.
    expected[10] = 0x13;
    expected[17] = 0x13;
    assert_eq!(dpi.report(), report(&expected));
}

#[test]
fn a_dpi_the_sensor_can_t_do_is_brought_within_reach() {
    let mut dpi = Dpi::parse(&report(&DPI_ANSWER)).expect("the factory table");
    dpi.set_value(0, 0);
    dpi.set_value(1, 99_999);
    dpi.set_value(2, 1_249);
    assert_eq!([dpi.value(0), dpi.value(1), dpi.value(2)], [100, 16_000, 1_200]);
}

#[test]
fn an_answer_that_is_no_table_of_seven_steps_is_not_read_as_one() {
    let mut six_steps = DPI_ANSWER;
    six_steps[5] = 0x06;
    assert_eq!(Dpi::parse(&report(&six_steps)), None);
    let mut step_past_the_end = DPI_ANSWER;
    step_past_the_end[4] = 0x07;
    assert_eq!(Dpi::parse(&report(&step_past_the_end)), None);
}

#[test]
fn a_frame_names_each_light_by_where_it_is_on_the_mouse() {
    let frame = Frame {
        wheel: Rgb::new(0x01, 0x02, 0x03),
        strip: [Rgb::new(0x11, 0, 0), Rgb::new(0x12, 0, 0), Rgb::new(0x14, 0, 0), Rgb::new(0x15, 0, 0), Rgb::new(0x16, 0, 0)],
        indicator: [Rgb::new(0, 0x27, 0), Rgb::new(0, 0x28, 0), Rgb::new(0, 0x29, 0), Rgb::new(0, 0x2A, 0)],
    };
    // Ten lights, each as its place and a color: the wheel is 0, the strip 1, 2, 4, 5 and 6
    // (3 lights nothing), and the DPI light's segments 7 to 10.
    #[rustfmt::skip]
    let expected = report(&[
        0xC0, 0x01, 0x0A, 0x00,
        0x00, 0x01, 0x02, 0x03,
        0x01, 0x11, 0x00, 0x00,
        0x02, 0x12, 0x00, 0x00,
        0x04, 0x14, 0x00, 0x00,
        0x05, 0x15, 0x00, 0x00,
        0x06, 0x16, 0x00, 0x00,
        0x07, 0x00, 0x27, 0x00,
        0x08, 0x00, 0x28, 0x00,
        0x09, 0x00, 0x29, 0x00,
        0x0A, 0x00, 0x2A, 0x00,
    ]);
    assert_eq!(frame.report(), expected);
}

#[test]
fn a_color_is_read_from_hex_with_or_without_the_hash() {
    assert_eq!(Rgb::from_hex("#FF4200"), Some(Rgb::new(0xFF, 0x42, 0x00)));
    assert_eq!(Rgb::from_hex("00ff80"), Some(Rgb::new(0x00, 0xFF, 0x80)));
    assert_eq!(Rgb::from_hex("FF42"), None);
    assert_eq!(Rgb::from_hex("GG4200"), None);
    assert_eq!(Rgb::new(0xFF, 0x42, 0x00).hex(), "FF4200");
}
