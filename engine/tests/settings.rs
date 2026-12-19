//! The settings file: what is written, and what is made of a file a person edited or another
//! version wrote.

use retroglow_engine::protocol::Rgb;
use retroglow_engine::settings::{self, Indicator, Settings};

#[test]
fn the_file_is_lines_a_person_can_read_and_edit() {
    let written = settings::format(&Settings {
        custom: true,
        color: Rgb::new(0x00, 0xFF, 0x80),
        brightness: 35,
        indicator: Indicator::Lit,
        helper: true,
    });
    assert_eq!(
        written,
        "# Retroglow settings. Retroglow rewrites this file when you change something in its window.\n\
         custom = on\ncolor = 00FF80\nbrightness = 35\nindicator = lit\nhelper = on\n"
    );
}

#[test]
fn a_file_is_read_however_it_is_spaced_and_whatever_else_is_in_it() {
    let edited = "# mine\n\ncustom=on\n  color = #00ff80  \nindicator = off\nbrightness = 35\nhelper = on\nspeed = 3\n";
    assert_eq!(
        settings::parse(edited),
        Ok(Settings { custom: true, color: Rgb::new(0x00, 0xFF, 0x80), brightness: 35, indicator: Indicator::Off, helper: true }),
        "a key from another version is passed over"
    );
}

#[test]
fn a_setting_the_file_leaves_out_has_its_default() {
    assert_eq!(settings::parse("custom = on\n"), Ok(Settings { custom: true, ..Settings::default() }));
    assert_eq!(
        Settings::default(),
        Settings { custom: false, color: Rgb::new(0xFF, 0x42, 0x00), brightness: 100, indicator: Indicator::DpiStep, helper: false },
        "nothing is painted and nothing starts at login until asked"
    );
}

#[test]
fn a_value_that_can_t_be_meant_is_an_error_that_names_it() {
    for (file, named) in [
        ("brightness = 0\n", "brightness"),
        ("brightness = 101\n", "brightness"),
        ("color = teal\n", "color"),
        ("custom = yes\n", "custom"),
        ("indicator = blinking\n", "indicator"),
        ("custom on\n", "custom on"),
    ] {
        let error = settings::parse(file).expect_err(file);
        assert!(error.contains(named), "{error}");
    }
}

#[test]
fn saving_puts_a_whole_file_in_place_and_nothing_else_beside_it() {
    let folder = std::env::temp_dir().join(format!("retroglow-settings-test-{}", std::process::id()));
    let path = folder.join("nested").join(settings::FILE);
    let saved = Settings { custom: true, ..Settings::default() };
    settings::save(&path, &saved).expect("the folders are made as needed");

    assert_eq!(settings::load(&path), Ok(saved));
    let beside: Vec<_> = std::fs::read_dir(path.parent().unwrap()).unwrap().map(|entry| entry.unwrap().file_name()).collect();
    assert_eq!(beside, [settings::FILE], "the file it was written as is gone");
    std::fs::remove_dir_all(&folder).unwrap();
}

#[test]
fn no_file_yet_means_the_defaults_and_an_unreadable_one_is_said() {
    let folder = std::env::temp_dir().join(format!("retroglow-settings-test-missing-{}", std::process::id()));
    std::fs::create_dir_all(&folder).unwrap();
    let path = folder.join(settings::FILE);
    assert_eq!(settings::load(&path), Ok(Settings::default()));

    std::fs::write(&path, "brightness = bright\n").unwrap();
    let error = settings::load(&path).expect_err("not a brightness");
    assert!(error.contains("settings.conf") && error.contains("bright"), "{error}");
    std::fs::remove_dir_all(&folder).unwrap();
}
