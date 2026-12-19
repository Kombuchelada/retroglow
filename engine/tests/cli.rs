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
