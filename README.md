<p align="center"><img src="data/vinowatch.svg" width="96" height="96" alt="vinoWatch logo"></p>

<h1 align="center">vinoWatch</h1>

<p align="center">See what's using your Intel NPU, from the system tray.</p>

<p align="center"><img src="docs/assets/demo.svg" width="800" alt="Clicking the vinoWatch tray icon opens a menu with the NPU load, the memory OpenVINO is using, and a line each for vinoWhisper and vinoSpeak with their CPU, RAM and NPU use, changing every few seconds."></p>

vinoWatch shows how busy your NPU is, which OpenVINO apps are running, and how much CPU and memory each one takes. It never pops up on its own and never stops a process.

## What it does

- Shows NPU load, memory use and every OpenVINO process in one tray menu.
- Turns green while something is running, and amber when memory drops below 15% or the NPU driver gets stuck. It hides after the NPU has been idle for 5 minutes.
- Checks for a [stuck NPU driver](docs/npu-driver.md) and reloads it without a reboot.
- Prints the same numbers in a terminal, or as JSON.

It knows these apps by name. Anything else that loads `libopenvino` shows up under its process name.

| App | Detected as |
|---|---|
| [vinoWhisper](https://github.com/karanshukla/vinoWhisper) | `vinowhisper-server`, `-caption`, `-dictate`, `-replay` |
| [vinoSpeak](https://github.com/karanshukla/vinoSpeak) | `vinospeak` |
| [vinoPop](https://github.com/karanshukla/vinoPop) | `vinopop` launcher, or `main.py` in a vinoPop checkout |
| [vinoAuthFace](https://github.com/karanshukla/vinoAuthFace) | `vinoauthface`, `vinoauthface-auth` |
| [vinoSearch](https://github.com/karanshukla/vinoSearch) | `vinosearch` |
| [vinoOpenEffects](https://github.com/karanshukla/vinoOpenEffects) | `vinoopeneffects`, `vinoopeneffects-daemon` |

## Install

```sh
curl -fsSL https://github.com/karanshukla/vinoWatch/releases/latest/download/install.sh | sh
```

No root needed. It installs to `~/.local/bin` and starts with your session. For the terminal command without the tray, end it in `sh -s -- --no-gui`.

| To | Do |
|---|---|
| Upgrade | **Check for updates** in the tray menu, or `vinowatch-upgrade` (add `vN.N.N` for that release). The menu can also remind you once a day or install updates by itself, both off by default |
| Build from source | `./install.sh` in a clone |
| Add or drop the tray later | `vinowatch-upgrade --gui` or `vinowatch-upgrade --no-gui` |
| Uninstall | `vinowatch-upgrade --uninstall` (`./install.sh --uninstall` after building from source) |

Reloading a stuck driver needs root, so it has its own one-time setup: `sudo ~/.local/share/vinowatch/install-npu-reset.sh`. If you ran it, run it again with `--uninstall` before you uninstall vinoWatch.

## Requirements

- For the tray, a systemd user session. `curl` or `wget`, `tar` and `sha256sum` for the installer.
- For the tray icon, a desktop with a system tray. [Some need an extra step](docs/desktops.md).

## Usage

Click the tray icon, or use the terminal:

```text
$ vinowatch status 1
vinoWatch: monitoring OpenVINO processes every 1s
NPU 37%
OpenVINO apps hold 1.4 GiB of 7.6 GiB RAM, 4.9 GiB available
  vinoWhisper (python) pid 4242: CPU 12.5%, RAM 812 MiB, NPU open
  vinoSpeak (python) pid 4311: CPU 0.0%, RAM 640 MiB
```

```sh
vinowatch watch [SECONDS]        # keep printing (default every 2 seconds)
vinowatch status --json          # one JSON object (watch --json: one per poll)
vinowatch watch --warn-below 25  # warn when available memory drops below 25%
vinowatch check-npu              # is the driver stuck? (exit 0 no, 1 yes, 3 unknown)
```

To build it without the tray, use `cargo build --release --no-default-features`.

## Limits

- **It only sees your own processes.** Linux hides the details of other users'.
- **It can miss short-lived processes** that start and finish between two polls. A lower interval helps.
- **NPU load is for the whole device.** The driver doesn't report it per app. GPU use and power aren't shown.
- **The driver reset hasn't been tested on a stuck driver.** I tested it against a simulated one.

## Docs

[How it works](docs/how-it-works.md) · [Desktops](docs/desktops.md) · [Distros](docs/distros.md) · [Stuck NPU driver](docs/npu-driver.md) · [Hand-written code](docs/hand-written.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## License

MIT. Part of [vinoPilot](https://vinopilot.ca): Copilot+ PC features for Linux, running locally on an Intel NPU.
