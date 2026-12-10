# vinoWatch

Linux system tray and CLI monitor for OpenVINO apps: CPU, RAM, and Intel `ivpu` NPU load.

## Recognized applications

| App | Detected as |
|---|---|
| [vinoWhisper](https://github.com/karanshukla/vinoWhisper) | `vinowhisper-server`, `-caption`, `-dictate`, `-replay` |
| [vinoSpeak](https://github.com/karanshukla/vinoSpeak) | `vinospeak` |
| [vinoPop](https://github.com/karanshukla/vinoPop) | `vinopop` launcher, or `main.py` in a vinoPop checkout |
| [vinoAuthFace](https://github.com/karanshukla/vinoAuthFace) | `vinoauthface`, `vinoauthface-auth` |
| [vinoSearch](https://github.com/karanshukla/vinoSearch) | `vinosearch` |

Any other process that maps `libopenvino*` is also monitored by process name.

## System tray

The tray tooltip and menu display NPU load, OpenVINO process count, RAM usage against available memory, and per-process CPU, RAM, and NPU status.

- Icon is green when an OpenVINO process is running or the NPU is busy.
- Icon turns amber when available RAM drops below 15% (`--warn-below`) or the NPU driver is stuck.
- Icon hides after 5 minutes of NPU idle.

When an NPU is present, the menu includes **Check NPU driver** and **Reset NPU driver** (see [Stuck NPU driver](docs/npu-driver.md)). `vinoWatch` never shows unsolicited popups or stops processes. See [What the tray shows](docs/how-it-works.md#what-the-tray-shows) for meter details.

## Install

```sh
curl -fsSL https://github.com/karanshukla/vinoWatch/releases/latest/download/install.sh | sh
```

The installer verifies `SHA256SUMS` and installs `vinowatch` to `~/.local/bin`, icons to `~/.local/share/icons/hicolor`, reset scripts to `~/.local/share/vinowatch`, and an enabled systemd user service.

Requires `curl` or `wget`, `tar`, `sha256sum`, a systemd user session, and a StatusNotifierItem tray host (see [Desktops](docs/desktops.md)).

Running `./install.sh` from a Git checkout builds from source. Run `./install.sh --uninstall` to remove `vinoWatch` (run `install-npu-reset.sh --uninstall` first if you enabled driver resets).

To upgrade, click **Check for updates** in the tray menu or run `VINOWATCH_VERSION=vN vinowatch-upgrade`.

## Console mode

```sh
vinowatch --console [SECONDS]    # print every SECONDS (default 2)
vinowatch --once                 # run one poll, then exit
vinowatch --json                 # emit one JSON object per poll
vinowatch --warn-below 25        # warn when available memory falls below 25%
vinowatch --check-npu            # probe the NPU driver (exit 0 OK, 1 stuck, 3 unknown)
```

Example output:

```text
$ vinowatch --once 1
vinoWatch: monitoring OpenVINO processes every 1s
NPU 37%
OpenVINO apps hold 1.4 GiB of 7.6 GiB RAM, 4.9 GiB available
  vinoWhisper (python) pid 4242: CPU 12.5%, RAM 812 MiB, NPU open
  vinoSpeak (python) pid 4311: CPU 0.0%, RAM 640 MiB
```

To build without the tray and D-Bus dependencies:

```sh
cargo build --release --no-default-features
```

## Stuck NPU driver

Heavy NPU workloads can leave the `intel_vpu` driver in a stuck state where `vinoPop` and `vinoAuthFace` crash. Use **Check NPU driver** in the tray menu to probe for it and **Reset NPU driver** to reload the driver without rebooting.

Driver resets require a one-time root setup:

```sh
sudo ~/.local/share/vinowatch/install-npu-reset.sh
```

See [Stuck NPU driver](docs/npu-driver.md) for details.

## Limitations

- Processes owned by other users are omitted because their `/proc/<pid>/maps` files are unreadable.
- Short-lived processes that exit within one poll interval may be missed; lower the interval to catch them.
- GPU and power metrics are not collected. The NPU counter reports device-wide `ivpu` load rather than per-process usage.
- NPU monitoring and driver reset paths were tested against simulated sysfs and without a live stuck NPU driver.

## Documentation

- [How it works](docs/how-it-works.md) — process detection, metrics, and tray icon states
- [Desktops](docs/desktops.md) — tray host support, sway/Hyprland startup, X11 panels, and notifications
- [Distros](docs/distros.md) — requirements, immutable distros, SteamOS, and NixOS
- [Stuck NPU driver](docs/npu-driver.md) — driver probe, reset service, and polkit setup
- [Hand-written code](docs/hand-written.md) — crate vs. hand-written trade-offs
- [CONTRIBUTING.md](CONTRIBUTING.md) — development setup, tests, adding an app, and releases
- [SECURITY.md](SECURITY.md) — security model and vulnerability reporting

## License

MIT.
