//! Generates the string catalog from `strings/` (see `src/strings.rs`).

use std::path::Path;
use std::{env, io};

fn main() -> io::Result<()> {
    // Deep layout and renderer calls in unoptimized builds exceed the default MSVC stack.
    if env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        println!("cargo:rustc-link-arg-bins=/STACK:16777216");
        println!("cargo:rerun-if-changed=app.manifest");
        println!("cargo:rerun-if-env-changed=PAPO_WINDOWS_RESOURCE");
        if let Ok(resource) = env::var("PAPO_WINDOWS_RESOURCE") {
            println!("cargo:rustc-link-arg-bins={resource}");
        }
        println!("cargo:rustc-link-arg-bins=/MANIFEST:EMBED");
        println!(
            "cargo:rustc-link-arg-bins=/MANIFESTINPUT:{}/app.manifest",
            env!("CARGO_MANIFEST_DIR")
        );
    }
    let manifest_dir =
        env::var_os("CARGO_MANIFEST_DIR").ok_or_else(|| missing("CARGO_MANIFEST_DIR"))?;
    let out_dir = env::var_os("OUT_DIR").ok_or_else(|| missing("OUT_DIR"))?;
    rune_i18n::codegen::generate(
        &Path::new(&manifest_dir).join("strings"),
        Path::new(&out_dir),
    )
}

fn missing(variable: &str) -> io::Error {
    io::Error::new(
        io::ErrorKind::NotFound,
        format!("Cargo did not set {variable}"),
    )
}
