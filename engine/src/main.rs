// No console window on Windows: the engine runs behind Retroglow's window, and the login
// helper behind nothing at all.
#![cfg_attr(windows, windows_subsystem = "windows")]

use std::process::ExitCode;

use retroglow_engine::engine;

fn main() -> ExitCode {
    let mut arguments = std::env::args();
    let program = arguments.next();
    let arguments: Vec<String> = arguments.collect();
    let outcome = match engine::parse(program.as_deref(), &arguments) {
        Ok(invocation) => engine::run(invocation),
        Err(wrong) => Err(format!("{wrong}\n\n{}", engine::USAGE.trim_end())),
    };
    match outcome {
        Ok(()) => ExitCode::SUCCESS,
        Err(problem) => {
            eprintln!("retroglow-engine: {problem}");
            ExitCode::FAILURE
        }
    }
}
