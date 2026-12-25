# CLAUDE.md

Guidance for Claude Code when working in this repository.

## What this is

`vinowatch`: a Rust tray daemon (and console tool) that lists processes using OpenVINO, with their CPU, RAM and, from the `ivpu` driver, system-wide NPU load. It knows the other vino projects (vinoWhisper, vinoSpeak, vinoPop, vinoAuthFace, vinoSearch) by command line. User docs are the README (pitch, install, usage, limits) and `docs/` (how it works, desktops, distros, the stuck driver); don't duplicate them here, and when behaviour changes update the page that owns it.

## Layout

- `src/detect.rs`: is this process an OpenVINO user, which vino app is it, and `Memory` (a total and what is left of it, for the machine or a cgroup). Takes the `/proc` root as a parameter.
- `src/npu.rs`: the busy-time counter and the percentage between polls.
- `src/sample.rs`: one poll (`Sampler::poll`: refresh, `Inspector::inspect` per process, `listing_order`, `binding_memory`), plus the `--json` shape.
- `src/tray/`: ksni StatusNotifierItem, behind the default `tray` feature. `mod.rs` is the item, its icon state and the poll loop; `menu.rs` builds the menu from that state (`build_menu`, which takes what is installed as an argument so tests read the rows as data); `actions.rs` the state of the driver and update actions (`Job`, `Driver`, `Update`); `jobs.rs` runs them off the tray's thread (`dispatch`); `host.rs` is what differs between tray hosts, and `HostTracker`; `testing.rs` is shared by the tray's tests. `sample::testing::proc_row` is the test builder for a `Proc`.
- `src/icon.rs`, `src/raster.rs`, `src/png.rs`: the icons, drawn from one dial geometry (`DIAL`, `SYMBOLIC`) as tray pixmaps, as the SVGs `--install-icons` writes, and as the PNG meters on each menu row (dbusmenu only takes PNG). `data/` holds the generated SVGs; after changing the geometry or palette run `VINOWATCH_BLESS_ICONS=1 cargo test`.
- `src/driver.rs`: the stuck-`intel_vpu` probe (runs Python, as vinoPop's `npu_canary.py`) and the reload via `vino-npu-reset.service`. Root half: `install-npu-reset.sh`, `vino-npu-reset.service`, `vino-npu-reset.rules`.
- `src/cli.rs`: commands and flags. The usage text and every error message are pinned by its tests.
- `src/version.rs`: `VERSION`, the one constant `--version`, the help, the tray menu and the update check use: `VINOWATCH_VERSION` at build time (release CI sets it from the tag, `package-release.sh` requires it) or `dev`. A stamp that isn't the Cargo.toml version fails to compile.
- `src/update.rs`: the update check and install, through `systemd-run --user`; `found_in` is the pure half.
- `docs/`: user docs the README links to. Measurements that used to sit in comments live there, with their dates. `docs/hand-written.md` is for contributors: what `serde_json`, `png` and `lexopt` cost when tried, and why the argument parser stayed. `png.rs` is a thin wrapper over the `png` crate.

## Commands

```bash
cargo test
cargo clippy --all-targets -- -D warnings
cargo clippy --no-default-features --all-targets -- -D warnings
cargo fmt --check
cargo deny check
```

CI runs those, plus `shellcheck` on every script, `systemd-analyze verify` on both units, a `cargo +1.95 check` against `rust-version` (sysinfo sets that floor; raise both together), and:

- Releases carry two binaries: `vinowatch`, and `vinowatch-cli` built with `--no-default-features`, which `install.sh --no-gui` installs as `vinowatch`.
- `tests/install-e2e.sh`: install.sh's download path against a fake `curl` and `systemctl` on `PATH` and a throwaway `HOME`. Needs a tray build (`cargo build`), or the icon checks fail.
- `tests/polkit-rule.js`: the reset rule against fake polkit requests (`node`).
- `release-build`: `.github/package-release.sh` (shared with `release.yml`), then `tests/release-smoke.sh` runs each tarball's binary, aarch64 under qemu-user.
- `coverage`: `cargo llvm-cov` with a line floor; lcov is an artifact, the summary is on the run page.

## Comments and tests

Comments follow [docs/comment-style.md](docs/comment-style.md): extract, name, then pin a rule with a test pair named after it, cited from the code as ``(pinned by `tests::name`)``. `tests/doc_links.rs` (CI job Doc Links) fails on a citation with no such `#[test]`. What a test can't reach (a tray host's behaviour, a systemd or polkit constraint, a security invariant) stays as one line. Tests take scratch directories from `tempfile`, and fake `/proc`, sysfs and cgroup roots under them.

## Gotchas

- **sysinfo lists every thread as a process.** `Sampler::poll` skips them with `thread_kind()`; without that, each multithreaded app shows up once per thread. `finds_a_process_by_its_mapped_library` guards it.
- **`comm` is truncated to 15 characters and Python apps are `python3`.** Name apps from the command line, never `Process::name()`.
- **The tray runtime needs `enable_all()`.** ksni's zbus needs tokio IO; with only `enable_time()` it panics at startup. No unit test reaches this, so check the tray by running it.
- **The tray waits for a tray host; it doesn't exit without one.** `assume_sni_available(true)` makes a missing `StatusNotifierWatcher` a `watcher_offline` call instead of a spawn error. On sway and Hyprland the unit can start before Waybar, and exiting there used up the unit's restart limit. To check: `dbus-run-session` with no watcher, then start one.
- **CPU and NPU are deltas.** The first poll is a baseline, so both the console and tray call `poll()` once and sleep before the first real one.
- **Add RAM up as PSS, not RSS.** The apps share the mapped OpenVINO libraries, so summed resident sizes overstate the total. `Proc::ram_is_pss` records which one a figure is.
- **`/proc/meminfo` is the whole machine, not the container.** `Sampler::poll` also takes the tightest cgroup v2 limit above each listed process (`detect::cgroup_headroom`) and uses whichever has the smaller share left. Checked live: a 900 MiB `systemd-run --user --scope -p MemoryMax=900M` scope around vinoSpeak flagged low memory before the OOM kill; without this it never did. cgroup v1 is ignored.
- **Low memory is informational.** It changes the tray icon and tooltip only; nothing stops or restarts an app, and nothing pops up. The only notification is the result of a driver check or reset the user clicked.
- **The probe's Python is a venv's, from `argv[0]`.** `/proc/<pid>/exe` resolves to the base interpreter, which can't import openvino. The tray keeps every one it has seen, because a reset needs the apps closed first. `argv[0]` is the process owner's choice, so only our own processes' interpreters are offered (`Uid:` in `status`), and `pick_python` skips any that someone other than us or root could change, including the venv dirs that hold `pyvenv.cfg`.
- **polkit's `subject.local` needs a seat.** A seatless session (ssh, `systemd-run -p PAMName=login`) is never local, so the reset rule refuses it. `subject.active` falls back to the user's display session, which is what lets the tray's user service (in no session) through. To test on the VM: `sudo systemd-run -p PAMName=login -p User=dev -p TTYPath=/dev/tty5 -E XDG_SEAT=seat0 -E XDG_VTNR=5 -E XDG_SESSION_TYPE=wayland sleep 120`, then `sudo chvt 5`.
- **No `ProtectKernelModules=`/`ProtectKernelLogs=` in the user unit.** On systemd 255 they fail every start with 218/CAPABILITIES.
- **No mount-namespace options (`ProtectSystem=`, `ProtectHome=`, `ProtectControlGroups=`, `PrivateTmp=`...) in the user unit.** A user manager sets them up inside a user namespace, and from there other processes' `/proc/<pid>/maps`, `smaps_rollup` and `fd/` are permission denied: detection falls back to the executable name, RAM to RSS, and `NPU open` never shows. Check with `systemd-run --user --pipe -p ProtectHome=read-only readlink /proc/<pid>/fd/<n>`.
- **A project's own programs are listed without OpenVINO** (`detect::program_project`, 2026-10-28): vinoWhisper's tray, settings window and dictation child never map it, and before this vinoWhisper vanished whenever its socket-activated server had idled out. File names only (argv[0], or a Python's script or `-m` module); matching the whole command line or cwd would list `pytest` and editors in a checkout. It only counts pids present under the sampler's proc root, which keeps the fake-root tests from picking up real processes on the machine. These have `Proc::openvino` false and don't make the tray active (#28): a resident vinoWhisper tray would otherwise keep the icon green with nothing running.
- **zbus stays on ksni's major version** (5 for ksni 0.3; #27). zbus 6 alongside ksni's zbus 5 put both in the binary, and `multiple-versions = "warn"` doesn't fail CI. dependabot ignores zbus majors; bump it with ksni.
- **Tray hosts differ (read from their source, 2026-11-02).** Only Plasma, GNOME's extension, XFCE, COSMIC, Budgie and Waybar honour `ItemIsMenu`; LXQt, Cinnamon, MATE and snixembed call `Activate` on left click, which ksni answers with an error while `MENU_ON_ACTIVATE` is set, so left click does nothing there until `activate` does something. swaybar sends `ContextMenu`, which ksni doesn't support. LXQt, MATE and swaybar draw `-symbolic` SVGs without recolouring, so `host_recolours` (by the watcher's `comm`) drops the icon names for them. Most GTK hosts parse the tooltip as markup, hence `markup_escape`. XFCE, LXQt, MATE, Budgie and Cinnamon < 6.8 don't start `graphical-session.target`: install.sh's XDG autostart entry covers them, with `X-systemd-skip=true` so systemd sessions don't run it too.
- **The launcher entry restarts the unit instead of starting it.** install.sh writes `~/.local/share/applications/vinowatch.desktop`; the tray is hidden while idle and starting a running unit does nothing, so `start` would look broken. A fresh tray is in view for `HIDE_AFTER`. With no user manager it runs the binary by full path. `tests/install-e2e.sh` runs `desktop-file-validate` on it when that is installed (CI installs it).
- **The tray can't reach the network itself** (`RestrictAddressFamilies=AF_UNIX`: curl can't even resolve a host). "Check for updates" and "Update to vN" (`src/update.rs`) go through `systemd-run --user`, a Unix socket away, so they run outside the unit. The update runs in its own unit (`vinowatch-update`, logs in `journalctl --user -u`) without `--pipe`: install.sh restarts `vinowatch.service`, which kills the tray, and a piped installer would die with it. Checked on the VM 2026-11-04: curl fails inside an AF_UNIX-only unit and works through the nested `systemd-run`.
- No per-process NPU numbers exist: the `ivpu` driver only has a device counter. `NPU open` (an `/dev/accel/*` fd) is a hint, not a measurement.

## Testing on the linuxlab VM

No NPU there, so the NPU path is only covered by the fake-sysfs tests; never claim it works on hardware. Real OpenVINO is in the `.venv`s of vinoWhisper and vinoSpeak, so a process that does `import openvino; openvino.Core()` exercises the maps detection for real. The tray can be checked in the headless sway/waybar session (`busctl --user` shows the registered item).

## CI and repo rules

- Every Actions `uses:` is pinned to a commit SHA with a version comment.
- A `deny.toml` advisory ignore needs a written reason next to it.
- `release.yml` publishes on `v*` tags and refuses one that doesn't match `Cargo.toml`.
