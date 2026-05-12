use std::env;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

fn shared_library_name() -> &'static str {
    if cfg!(target_os = "windows") {
        "http_bridge.dll"
    } else if cfg!(target_os = "macos") {
        "libhttp_bridge.dylib"
    } else {
        "libhttp_bridge.so"
    }
}

fn profile_dir_from_out_dir(out_dir: &Path) -> io::Result<PathBuf> {
    out_dir
        .ancestors()
        .nth(3)
        .map(Path::to_path_buf)
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "invalid OUT_DIR"))
}

#[cfg(unix)]
fn link_library(source: &Path, destination: &Path) -> io::Result<()> {
    std::os::unix::fs::symlink(source, destination)
}

#[cfg(windows)]
fn link_library(source: &Path, destination: &Path) -> io::Result<()> {
    std::os::windows::fs::symlink_file(source, destination)
}

fn main() -> io::Result<()> {
    println!("cargo:rerun-if-changed=build.rs");

    let manifest_dir =
        PathBuf::from(env::var_os("CARGO_MANIFEST_DIR").ok_or_else(|| {
            io::Error::new(io::ErrorKind::NotFound, "CARGO_MANIFEST_DIR is not set")
        })?);
    let source_root = manifest_dir
        .parent()
        .and_then(Path::parent)
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "invalid manifest path"))?;
    let profile = env::var("PROFILE").unwrap_or_else(|_| "debug".to_string());
    let profile_dir = profile_dir_from_out_dir(&PathBuf::from(
        env::var_os("OUT_DIR")
            .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "OUT_DIR is not set"))?,
    ))?;
    let library_name = shared_library_name();
    let source = profile_dir.join(library_name);
    let destination_dir = source_root.join("lib").join(profile);
    let destination = destination_dir.join(library_name);

    fs::create_dir_all(&destination_dir)?;
    match fs::remove_file(&destination) {
        Ok(()) => {}
        Err(error) if error.kind() == io::ErrorKind::NotFound => {}
        Err(error) => return Err(error),
    }
    link_library(&source, &destination)
}
