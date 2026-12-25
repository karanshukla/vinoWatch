//! Command-line arguments.

use std::path::PathBuf;
use std::time::Duration;

use crate::version::VERSION;

/// The help text, headed by the build's version.
pub fn usage() -> String {
    format!("vinoWatch {VERSION}\n{USAGE_BODY}")
}

const USAGE_BODY: &str = "Shows what the OpenVINO apps on this machine (vinoWhisper, vinoSpeak, vinoPop,\n\
     vinoAuthFace, vinoSearch, vinoOpenEffects, or anything else that loads libopenvino) cost in CPU, RAM and NPU.\n\n\
     Usage: vinowatch [COMMAND] [OPTIONS] [SECONDS]\n\n\
     Without a command it shows the tray icon, or in a build without the tray\n\
     (install.sh --no-gui) does what watch does.\n\n\
     Commands:\n  \
       status      Print one report and exit, like --once\n  \
       watch       Keep printing reports, like --console\n  \
       check-npu   Check whether the driver is stuck, like --check-npu\n\n\
     Options:\n  \
       --console   Print to the terminal instead of showing a tray icon\n  \
       --json      Like --console, one JSON object per poll\n  \
       --once      Poll once and exit (implies --console)\n  \
       --warn-below PERCENT\n              Flag low memory when available RAM falls under PERCENT of\n              the total (0 turns it off, default 15)\n  \
       --check-npu Check whether the intel_vpu driver is stuck, then exit: 0 OK,\n              1 stuck, 3 couldn't tell\n  \
       --probe-python PATH\n              The Python (with openvino) that runs that check; by default\n              a running vino app's, else python3\n  \
       --install-icons DIR\n              Write the tray and app icons under DIR/icons/hicolor (DIR is\n              usually ~/.local/share) and exit; install.sh runs this\n  \
       -h, --help  Show this help\n  \
       -V, --version\n              Show the version\n\n\
     SECONDS is the poll interval, 1 to 3600 (default 2).";

#[derive(Debug, PartialEq)]
pub enum Mode {
    Tray {
        /// For the tray's "Check NPU driver".
        probe_python: Option<PathBuf>,
    },
    Console {
        json: bool,
        once: bool,
    },
}

#[derive(Debug, PartialEq)]
pub enum Command {
    Help,
    Version,
    InstallIcons(PathBuf),
    CheckNpu {
        python: Option<PathBuf>,
    },
    Run {
        mode: Mode,
        interval: Duration,
        warn_below: u8,
    },
}

pub const DEFAULT_WARN_BELOW: u8 = 15;
const DEFAULT_INTERVAL: Duration = Duration::from_secs(2);

pub fn parse(args: impl IntoIterator<Item = String>) -> Result<Command, String> {
    let (mut console, mut json, mut once, mut check_npu) = (false, false, false, false);
    let mut probe_python = None;
    let mut interval = None;
    let mut warn_below = DEFAULT_WARN_BELOW;
    let mut args = args.into_iter().peekable();
    match args.peek().map(String::as_str) {
        Some("status") => once = true,
        Some("watch") => console = true,
        Some("check-npu") => check_npu = true,
        _ => {}
    }
    if console || once || check_npu {
        args.next();
    }
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "-h" | "--help" => return Ok(Command::Help),
            "-V" | "--version" => return Ok(Command::Version),
            "--install-icons" => {
                let dir = args.next().ok_or("--install-icons needs a directory")?;
                if !cfg!(feature = "tray") {
                    return Err("this build has no tray, so it has no icons".into());
                }
                return Ok(Command::InstallIcons(dir.into()));
            }
            "--console" => console = true,
            "--json" => json = true,
            "--once" => once = true,
            "--check-npu" => check_npu = true,
            "--probe-python" => {
                let path = args.next().ok_or("--probe-python needs a path")?;
                probe_python = Some(PathBuf::from(path));
            }
            "--warn-below" => {
                let value = args.next().ok_or("--warn-below needs a percentage")?;
                warn_below = match value.parse::<u8>() {
                    Ok(p @ 0..=100) => p,
                    _ => return Err(format!("{value} isn't a percentage from 0 to 100")),
                };
            }
            flag if flag.starts_with('-') => return Err(format!("unknown option {flag}")),
            seconds => {
                if interval.is_some() {
                    return Err(format!("unexpected argument {seconds}"));
                }
                match seconds.parse::<u64>() {
                    Ok(s @ 1..=3600) => interval = Some(Duration::from_secs(s)),
                    _ => {
                        return Err(format!(
                            "{seconds} isn't a number of seconds from 1 to 3600"
                        ));
                    }
                }
            }
        }
    }
    if check_npu {
        return Ok(Command::CheckNpu {
            python: probe_python,
        });
    }
    let mode = if console || json || once || !cfg!(feature = "tray") {
        Mode::Console { json, once }
    } else {
        Mode::Tray { probe_python }
    };
    Ok(Command::Run {
        mode,
        interval: interval.unwrap_or(DEFAULT_INTERVAL),
        warn_below,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn p(args: &[&str]) -> Result<Command, String> {
        parse(args.iter().map(|s| s.to_string()))
    }

    #[cfg(feature = "tray")]
    fn tray_probe_python(args: &[&str]) -> Option<PathBuf> {
        match p(args) {
            Ok(Command::Run {
                mode: Mode::Tray { probe_python },
                ..
            }) => probe_python,
            other => panic!("not a tray run: {other:?}"),
        }
    }

    #[test]
    fn defaults() {
        let Ok(Command::Run { interval, .. }) = p(&[]) else {
            panic!()
        };
        assert_eq!(interval, Duration::from_secs(2));
    }

    #[test]
    fn console_flags() {
        assert_eq!(
            p(&["5", "--json"]),
            Ok(Command::Run {
                mode: Mode::Console {
                    json: true,
                    once: false
                },
                interval: Duration::from_secs(5),
                warn_below: 15,
            })
        );
        assert_eq!(
            p(&["--once"]),
            Ok(Command::Run {
                mode: Mode::Console {
                    json: false,
                    once: true
                },
                interval: Duration::from_secs(2),
                warn_below: 15,
            })
        );
    }

    #[test]
    fn a_command_does_what_its_flag_does() {
        for (command, flag) in [
            (&["status"][..], &["--once"][..]),
            (&["status", "--json", "5"], &["--once", "--json", "5"]),
            (&["watch", "5"], &["--console", "5"]),
            (&["check-npu"], &["--check-npu"]),
        ] {
            assert!(p(flag).is_ok(), "{flag:?}");
            assert_eq!(p(command), p(flag), "{command:?}");
        }
    }

    #[test]
    fn a_command_only_comes_first() {
        for bad in [
            &["5", "status"][..],
            &["--json", "watch"],
            &["status", "watch"],
        ] {
            assert!(p(bad).is_err(), "{bad:?}");
        }
    }

    #[cfg(feature = "tray")]
    #[test]
    fn tray_is_the_default() {
        assert!(matches!(
            p(&["3"]),
            Ok(Command::Run {
                mode: Mode::Tray { .. },
                ..
            })
        ));
    }

    #[test]
    fn warn_below() {
        let Ok(Command::Run { warn_below, .. }) = p(&["--warn-below", "25"]) else {
            panic!()
        };
        assert_eq!(warn_below, 25);
        let Ok(Command::Run { warn_below, .. }) = p(&["--warn-below", "0", "3"]) else {
            panic!()
        };
        assert_eq!(warn_below, 0);
        for bad in [
            &["--warn-below"][..],
            &["--warn-below", "101"],
            &["--warn-below", "x"],
        ] {
            assert!(p(bad).is_err(), "{bad:?}");
        }
    }

    #[test]
    fn rejects_bad_input() {
        for bad in [
            &["0"][..],
            &["abc"],
            &["-1"],
            &["3601"],
            &["--nope"],
            &["2", "3"],
        ] {
            assert!(p(bad).is_err(), "{bad:?}");
        }
    }

    #[test]
    fn the_first_bad_argument_stops_parsing_before_help_is_seen() {
        assert!(p(&["--nope", "--help"]).is_err());
    }

    #[test]
    fn help_and_version_win() {
        assert_eq!(p(&["--help", "--nope"]), Ok(Command::Help));
        assert_eq!(p(&["--version"]), Ok(Command::Version));
        assert_eq!(p(&["-V"]), Ok(Command::Version));
    }

    #[test]
    fn check_npu_takes_the_probe_python() {
        assert_eq!(p(&["--check-npu"]), Ok(Command::CheckNpu { python: None }));
        assert_eq!(
            p(&["--probe-python", "/v/bin/python3", "--check-npu"]),
            Ok(Command::CheckNpu {
                python: Some("/v/bin/python3".into())
            })
        );
        assert!(p(&["--probe-python"]).is_err());
    }

    #[cfg(feature = "tray")]
    #[test]
    fn the_tray_takes_the_probe_python() {
        assert_eq!(
            tray_probe_python(&["--probe-python", "/v/bin/python3"]),
            Some("/v/bin/python3".into())
        );
    }

    #[test]
    fn install_icons_takes_a_directory() {
        assert!(p(&["--install-icons"]).is_err());
        let got = p(&["--install-icons", "/tmp/share"]);
        if cfg!(feature = "tray") {
            assert_eq!(got, Ok(Command::InstallIcons("/tmp/share".into())));
        } else {
            assert!(got.is_err());
        }
    }

    /// The help is a contract with whoever reads `--help` in a script or a
    /// packaging check: a parser swap must print these bytes.
    #[test]
    fn the_usage_text_is_pinned() {
        let expected = format!(
            "vinoWatch {version}
Shows what the OpenVINO apps on this machine (vinoWhisper, vinoSpeak, vinoPop,
vinoAuthFace, vinoSearch, vinoOpenEffects, or anything else that loads libopenvino) cost in CPU, RAM and NPU.

Usage: vinowatch [COMMAND] [OPTIONS] [SECONDS]

Without a command it shows the tray icon, or in a build without the tray
(install.sh --no-gui) does what watch does.

Commands:
  status      Print one report and exit, like --once
  watch       Keep printing reports, like --console
  check-npu   Check whether the driver is stuck, like --check-npu

Options:
  --console   Print to the terminal instead of showing a tray icon
  --json      Like --console, one JSON object per poll
  --once      Poll once and exit (implies --console)
  --warn-below PERCENT
              Flag low memory when available RAM falls under PERCENT of
              the total (0 turns it off, default 15)
  --check-npu Check whether the intel_vpu driver is stuck, then exit: 0 OK,
              1 stuck, 3 couldn't tell
  --probe-python PATH
              The Python (with openvino) that runs that check; by default
              a running vino app's, else python3
  --install-icons DIR
              Write the tray and app icons under DIR/icons/hicolor (DIR is
              usually ~/.local/share) and exit; install.sh runs this
  -h, --help  Show this help
  -V, --version
              Show the version

SECONDS is the poll interval, 1 to 3600 (default 2).",
            version = VERSION
        );
        assert_eq!(usage(), expected);
    }

    #[test]
    fn every_error_says_what_was_wrong() {
        for (args, message) in [
            (&["--nope"][..], "unknown option --nope"),
            (&["-x"], "unknown option -x"),
            (&["-1"], "unknown option -1"),
            (&["-hV"], "unknown option -hV"),
            (&["--"], "unknown option --"),
            (&["--warn-below=25"], "unknown option --warn-below=25"),
            (&["--json=1"], "unknown option --json=1"),
            (&["--warn-below"], "--warn-below needs a percentage"),
            (
                &["--warn-below", "101"],
                "101 isn't a percentage from 0 to 100",
            ),
            (&["--warn-below", "x"], "x isn't a percentage from 0 to 100"),
            (
                &["--warn-below", "-5"],
                "-5 isn't a percentage from 0 to 100",
            ),
            (&["--probe-python"], "--probe-python needs a path"),
            (&["--install-icons"], "--install-icons needs a directory"),
            (&["0"], "0 isn't a number of seconds from 1 to 3600"),
            (&["3601"], "3601 isn't a number of seconds from 1 to 3600"),
            (&["abc"], "abc isn't a number of seconds from 1 to 3600"),
            (&["2", "3"], "unexpected argument 3"),
        ] {
            assert_eq!(p(args), Err(message.to_string()), "{args:?}");
        }
    }

    #[cfg(feature = "tray")]
    #[test]
    fn a_flag_takes_the_next_argument_as_its_value_whatever_it_looks_like() {
        assert_eq!(
            tray_probe_python(&["--probe-python", "--json"]),
            Some("--json".into())
        );
    }

    #[test]
    fn the_last_of_a_repeated_option_wins() {
        let Ok(Command::Run { warn_below, .. }) = p(&["--warn-below", "5", "--warn-below", "9"])
        else {
            panic!()
        };
        assert_eq!(warn_below, 9);
    }
}
