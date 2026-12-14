//! Entry point of the `papo-desktop` binary. All logic lives in the library.

#![cfg_attr(windows, windows_subsystem = "windows")]

use std::process::ExitCode;

fn main() -> ExitCode {
    match papo_desktop::run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            log::error!("papo-desktop could not start: {error}");
            ExitCode::FAILURE
        }
    }
}
