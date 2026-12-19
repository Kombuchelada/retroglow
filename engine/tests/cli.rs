//! The engine's command line, run as the program it is. Nothing here reaches for a mouse.

use std::process::Command;

fn engine(arguments: &[&str]) -> (bool, String, String) {
    let output = Command::new(env!("CARGO_BIN_EXE_retroglow-engine")).args(arguments).output().expect("the engine runs");
    (output.status.success(), String::from_utf8(output.stdout).unwrap(), String::from_utf8(output.stderr).unwrap())
}

#[test]
fn it_says_its_version() {
    assert_eq!(engine(&["--version"]), (true, format!("retroglow-engine {}\n", env!("CARGO_PKG_VERSION")), String::new()));
}

#[test]
fn something_it_doesn_t_take_fails_and_says_what_it_does_take() {
    for arguments in [&["--paint"][..], &["--serve", "--background"]] {
        let (succeeded, said, complained) = engine(arguments);
        assert!(!succeeded, "{arguments:?}");
        assert_eq!(said, "", "nothing a window could take for a line");
        assert!(complained.contains("--serve") && complained.contains("--background"), "{complained}");
    }
}

#[test]
fn run_by_the_helper_s_name_with_no_arguments_it_is_the_helper() {
    use retroglow_engine::engine::{self, Invocation};

    // As a Microsoft Store startup task runs it, which can pass no arguments.
    let helper = if cfg!(windows) { r"C:\Program Files\WindowsApps\Retroglow\retroglow-helper.exe" } else { "/usr/bin/retroglow-helper" };
    assert_eq!(engine::parse(Some(helper), &[]), Ok(Invocation::Background));
    // By its own name, no arguments is someone finding out what it is.
    assert_eq!(engine::parse(Some("/usr/bin/retroglow-engine"), &[]), Ok(Invocation::Help));
    assert_eq!(engine::parse(None, &[]), Ok(Invocation::Help));
}
