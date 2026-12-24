//! vinoWatch: CPU, RAM and NPU use of the OpenVINO apps on this machine.

mod cli;
mod detect;
mod driver;
#[cfg(feature = "tray")]
mod icon;
#[cfg(feature = "tray")]
mod instance;
mod npu;
#[cfg(feature = "tray")]
mod png;
#[cfg(feature = "tray")]
mod raster;
mod sample;
#[cfg(feature = "tray")]
mod tray;
#[cfg(feature = "tray")]
mod update;
mod version;

use std::io::{self, Write};
use std::path::Path;
use std::process::ExitCode;
use std::thread::sleep;
use std::time::Duration;

use cli::{Command, Mode};
use sample::Sampler;

fn main() -> ExitCode {
    match cli::parse(std::env::args().skip(1)) {
        Ok(Command::Help) => println!("{}", cli::usage()),
        Ok(Command::Version) => println!("vinowatch {}", version::VERSION),
        #[cfg(feature = "tray")]
        Ok(Command::InstallIcons(dir)) => match icon::install(&dir) {
            Ok(paths) => paths.iter().for_each(|p| println!("{}", p.display())),
            Err(e) => {
                eprintln!(
                    "vinowatch: couldn't write the icons under {}: {e}",
                    dir.display()
                );
                return ExitCode::FAILURE;
            }
        },
        #[cfg(not(feature = "tray"))]
        Ok(Command::InstallIcons(_)) => unreachable!("cli refuses it without the tray"),
        Ok(Command::CheckNpu { python }) => return check_npu(python.as_deref()),
        Ok(Command::Run {
            mode,
            interval,
            warn_below,
        }) => return run(mode, interval, warn_below),
        Err(msg) => {
            eprintln!("vinowatch: {msg}\n\n{}", cli::usage());
            return ExitCode::from(2);
        }
    }
    ExitCode::SUCCESS
}

fn run(mode: Mode, interval: Duration, warn_below: u8) -> ExitCode {
    match mode {
        #[cfg(feature = "tray")]
        Mode::Tray { probe_python } => {
            let _claim = match instance::claim() {
                instance::Claim::Taken => {
                    eprintln!("vinowatch: the tray is already running");
                    return ExitCode::SUCCESS;
                }
                claim => claim,
            };
            tray_main(interval, warn_below, probe_python)
        }
        #[cfg(not(feature = "tray"))]
        Mode::Tray { .. } => unreachable!("cli only picks the tray when it is compiled in"),
        Mode::Console { json, once } => {
            console(json, once, interval, warn_below);
            ExitCode::SUCCESS
        }
    }
}

#[cfg(feature = "tray")]
fn tray_main(
    interval: Duration,
    warn_below: u8,
    probe_python: Option<std::path::PathBuf>,
) -> ExitCode {
    match tray::run(interval, warn_below, probe_python) {
        Ok(()) => ExitCode::SUCCESS,
        Err(msg) => {
            eprintln!("vinowatch: {msg}\nWithout a tray host, run `vinowatch --console`.");
            ExitCode::FAILURE
        }
    }
}

/// `--check-npu`: 0 healthy, 1 stuck, 3 couldn't tell.
fn check_npu(explicit: Option<&Path>) -> ExitCode {
    let running = Sampler::new(sample::NEVER_WARN).poll().pythons;
    let python = driver::pick_python(explicit, &running);
    match driver::probe(&python) {
        driver::Verdict::Healthy => {
            println!("NPU driver OK");
            ExitCode::SUCCESS
        }
        driver::Verdict::Stuck => {
            println!(
                "NPU driver stuck: close apps using the NPU, then reload it with\n  \
                 systemctl start {} (after sudo ~/.local/share/vinowatch/install-npu-reset.sh), or\n  \
                 sudo modprobe -r intel_vpu && sudo modprobe intel_vpu",
                driver::RESET_UNIT
            );
            ExitCode::FAILURE
        }
        driver::Verdict::Unknown(why) => {
            println!("Couldn't tell ({}): {why}", python.display());
            ExitCode::from(3)
        }
    }
}

fn console(json: bool, once: bool, interval: Duration, warn_below: u8) {
    if let Err(e) = console_loop(json, once, interval, warn_below)
        && e.kind() != io::ErrorKind::BrokenPipe
    {
        eprintln!("vinowatch: write failed: {e}");
    }
}

fn console_loop(json: bool, once: bool, interval: Duration, warn_below: u8) -> io::Result<()> {
    if !json {
        writeln!(
            io::stdout().lock(),
            "vinoWatch: monitoring OpenVINO processes every {}s",
            interval.as_secs()
        )?;
    }
    let mut sampler = Sampler::started(warn_below);
    loop {
        sleep(interval);
        let snap = sampler.poll();
        if json {
            writeln!(io::stdout().lock(), "{}", snap.to_json())?;
        } else {
            print_poll(&mut io::stdout().lock(), &snap)?;
        }
        if once {
            return Ok(());
        }
    }
}

fn print_poll(out: &mut impl Write, snap: &sample::Snapshot) -> io::Result<()> {
    writeln!(out, "{}", snap.npu_label())?;
    writeln!(out, "{}", snap.ram_label())?;
    if snap.procs.is_empty() {
        writeln!(out, "  no OpenVINO processes found")?;
    }
    for listed in &snap.procs {
        writeln!(out, "  {}", listed.label())?;
    }
    Ok(())
}
