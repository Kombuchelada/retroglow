//! The program's command line, and serving a window: a session run for the window's program,
//! which says what to do in lines on this program's standard input and reads what happened
//! from its standard output ([`crate::lines`]).

use std::io::{self, BufRead, Write};
use std::path::Path;

use crate::session::Session;
use crate::{helper, lines, settings};

/// What a command line asks for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Invocation {
    /// Serve a window: what `retroglow`, the window's program, runs this for.
    Serve,
    /// Run as the login helper.
    Background,
    Version,
    Help,
}

pub const USAGE: &str = "\
retroglow-engine: the part of Retroglow that talks to the Ducky Secret M Retro mouse.
Retroglow's window runs it; there is rarely a reason to run it by hand.

  retroglow-engine --serve        Serve a window, in lines of text on standard input and
                                  output (see docs/ENGINE.md).
  retroglow-engine --background   Run with no window and keep the mouse's custom color on
                                  it. The window sets this to start at login when asked to.
  retroglow-engine --version      Print the version.
";

/// What the engine is called where it has to be the login helper without being told so: a
/// Microsoft Store startup task runs a program with no arguments.
pub const HELPER_NAME: &str = "retroglow-helper";

/// Reads the arguments after the program's name. `program` is the name it was run by.
pub fn parse(program: Option<&str>, arguments: &[String]) -> Result<Invocation, String> {
    let name = program.map(Path::new).and_then(Path::file_stem).and_then(|stem| stem.to_str());
    match arguments {
        [] if name == Some(HELPER_NAME) => Ok(Invocation::Background),
        [] => Ok(Invocation::Help),
        [one] => match one.as_str() {
            "--background" => Ok(Invocation::Background),
            "--serve" => Ok(Invocation::Serve),
            "--version" | "-V" => Ok(Invocation::Version),
            "--help" | "-h" => Ok(Invocation::Help),
            other => Err(format!("\"{other}\" isn't something retroglow-engine takes.")),
        },
        _ => Err("retroglow-engine takes one argument at most.".to_owned()),
    }
}

/// Does what `invocation` asks.
pub fn run(invocation: Invocation) -> Result<(), String> {
    match invocation {
        Invocation::Background => helper::run(),
        Invocation::Serve => serve(),
        Invocation::Version => say(&format!("retroglow-engine {}", env!("CARGO_PKG_VERSION"))),
        Invocation::Help => say(USAGE.trim_end()),
    }
}

fn say(line: &str) -> Result<(), String> {
    let mut out = io::stdout().lock();
    writeln!(out, "{line}").and_then(|()| out.flush()).map_err(|error| format!("Could not write to standard output: {error}"))
}

/// Runs a session until standard input ends, which is how the window says it has closed.
fn serve() -> Result<(), String> {
    let mut session = Session::start(settings::folder(), |event| {
        // A window that is gone reads nothing, and its end is noticed on standard input.
        let _ = say(&lines::event(&event));
    })?;
    for line in io::stdin().lock().lines() {
        let Ok(line) = line else { break };
        match lines::command(&line) {
            Ok(command) => session.send(command),
            Err(wrong) => eprintln!("retroglow: {wrong}"),
        }
    }
    session.finish();
    Ok(())
}
