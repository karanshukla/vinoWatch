# Stuck NPU driver

After heavy NPU workloads, the `intel_vpu` kernel driver can enter a stuck state where creating a second OpenVINO `Core` on the NPU segfaults in `libze_loader`, crashing `vinoPop` and `vinoAuthFace`. Reloading the driver clears it without rebooting.

## Checking the driver

When an NPU is present, the tray menu includes **Check NPU driver**. It runs an on-demand probe (never on a timer) and reports the result via desktop notification, menu, and tooltip. If stuck, the tray icon turns amber and stays visible.

The probe compiles and runs a tiny test model on the NPU, creates a second OpenVINO `Core`, and runs it again; a segfault means the driver is stuck. It selects a Python interpreter with `openvino` in this order:

1. `--probe-python PATH`
2. A running `vino*` app's virtual environment interpreter
3. `python3` from `PATH`

From a terminal, run `vinowatch --check-npu`:

| Exit code | Meaning |
|---|---|
| `0` | Driver OK |
| `1` | Driver stuck |
| `3` | Unknown (e.g. no usable OpenVINO Python found) |

## Resetting the driver

**Reset NPU driver** reloads `intel_vpu` (`modprobe -r intel_vpu && modprobe intel_vpu`) via a root systemd oneshot service, then re-runs the probe.

Enable resets with a one-time root setup:

```sh
sudo ~/.local/share/vinowatch/install-npu-reset.sh
sudo ~/.local/share/vinowatch/install-npu-reset.sh --uninstall
```

This installs `vino-npu-reset.service` and a polkit rule letting the active local user start only that unit without a password.

Because `modprobe -r` cannot unload `intel_vpu` while any process holds `/dev/accel` open, the menu item lists active NPU apps and stays disabled until you close them. If another user's process holds `/dev/accel`, `vinoWatch` cannot inspect it and the reset fails.

Note: neither the probe nor the reset has been run against a live stuck NPU driver; the polkit rule and module reload were verified without NPU hardware.
