# Distros

Release binaries are statically linked with musl and run on Fedora, Ubuntu/Debian, Arch, and openSUSE.

## Requirements

- `curl` or `wget`, `tar`, and `sha256sum` to download and verify releases
- A systemd user session to autostart the tray service
- Rust `1.95` or newer to build from source

`install.sh` writes only inside your home directory. The optional `install-npu-reset.sh` writes to `/etc/systemd/system` and `/etc/polkit-1/rules.d` and calls `/usr/sbin/modprobe`.

## Immutable distros

On Fedora Atomic (Silverblue, Kinoite, Bazzite) and openSUSE Aeon, use the standard `curl | sh` installer—no `rpm-ostree` or `transactional-update` layering is needed, and `sudo ~/.local/share/vinowatch/install-npu-reset.sh` works since `/etc` is writable.

To build from source, compile inside `toolbox` (or `distrobox`) and run `./install.sh` on the host so `systemctl --user` reaches your session:

```sh
toolbox run cargo build --release --locked   # after: toolbox run sudo dnf install cargo
./install.sh
```

On openSUSE Aeon and Kalpa, use `distrobox` with a Tumbleweed image:

```sh
distrobox create -i registry.opensuse.org/opensuse/tumbleweed
distrobox enter -- sudo zypper install cargo
distrobox enter -- cargo build --release --locked
```

On GNOME-based immutable distros without the AppIndicator extension preinstalled, install it per user from [extensions.gnome.org](https://extensions.gnome.org/extension/615/appindicator-support/).

## SteamOS and NixOS

- SteamOS: `/etc` is reset on system updates, so `install-npu-reset.sh` does not persist across updates (Steam Deck has no Intel NPU).
- NixOS: `/etc` is read-only and `/usr/sbin/modprobe` does not exist, so `install-npu-reset.sh` exits with an explanation; declare the unit in `configuration.nix` instead.
