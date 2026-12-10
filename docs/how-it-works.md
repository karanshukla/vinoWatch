# How it works

## Monitored processes

`vinoWatch` lists a process if:

- It maps a `libopenvino*` library in `/proc/<pid>/maps`.
- Its process name contains `openvino`.
- It is a known binary or script belonging to a `vino*` app.

The third rule captures helper processes that do not load OpenVINO directly (such as trays or settings windows) so they still count toward RAM usage. Helpers are labeled `helper` (`"openvino": false` in `--json`) and do not turn the tray icon green or count as OpenVINO apps in the tooltip.

Matching inspects only the executable filename (or, for Python, the script filename or `-m` module name), ignoring paths and arguments so tools like `pytest` or editors inside a `vino*` checkout are not matched. `vinoPop` is identified by its checkout path in the command line or working directory.

## NPU load

NPU utilization comes from the `ivpu` driver's `npu_busy_time_us` counter, dividing busy time by elapsed wall-clock time between polls. Because the counter is device-wide, there is no per-process NPU percentage; processes holding `/dev/accel/*` open are marked `NPU open`.

## RAM

Per-process RAM is read as PSS from `/proc/<pid>/smaps_rollup` so shared pages split across users and totals add up. If `smaps_rollup` is unreadable, `vinoWatch` falls back to RSS (`ram_kind` in `--json` records which was used).

Available host memory comes from `MemAvailable` in `/proc/meminfo`. For processes inside a cgroup v2 memory limit, `vinoWatch` also checks ancestor `memory.max` against `memory.current` minus inactive file cache (matching `docker stats`). It reports whichever limit has less headroom, labels it `cgroup limit`, and evaluates low-memory warnings against it (`ram_limit` is `"cgroup"` or `"host"` in `--json`). Only cgroup v2 is supported.

## CPU

CPU percentages come from `sysinfo`. Because usage is computed between samples, the first poll establishes a baseline and reports zero CPU.

## Polling overhead

Each process's `/proc/<pid>/maps` is read once and re-read only when its virtual memory size changes (such as when a library is loaded or unloaded).

## What the tray shows

Hovering over the icon shows NPU load, OpenVINO process count, and OpenVINO RAM against available memory. Clicking opens a menu with one row per process.

The icon is a dial inside a rounded tile:

- Green: an OpenVINO process is running or the NPU is busy (helpers alone do not trigger green).
- Amber: available memory is below 15% (`--warn-below`, `0` disables) or the NPU driver is stuck.
- Passive (hidden on KDE Plasma and Waybar): the NPU has been idle for 5 minutes, unless the driver is stuck. Renewed NPU activity brings the icon back.

Menu row meters show overall NPU load, overall RAM usage, and per-process CPU (full bar = one core), RAM (full bar = 20% of system RAM), and whether `/dev/accel/*` is open. Row icons are white while idle, green while active, and amber when a process uses 20% or more of RAM (or is the largest consumer during low memory).

`vinoWatch` never shows unsolicited popups (notifications only appear after clicking **Check NPU driver**) and never stops processes.
