#!/bin/sh
# Install vinoWatch for the current user: the binary, a systemd user unit
# that starts the tray with the graphical session, and an app launcher entry.
#
#   --no-gui     only the `vinowatch` command: no tray, unit or launcher entry
#   --gui        add the tray to an install that left it out
#   --uninstall  remove vinoWatch again
#   -h, --help   list the options and change nothing
#   vN.N.N       install that release, even from a checkout
#
# With neither --gui nor --no-gui, an upgrade keeps what is installed and a new
# install gets the tray.
#
# From a checkout it builds from source. Anywhere else, e.g. piped from curl,
# it downloads the latest release, or the one named by, in this order, a vN.N.N
# argument, VINO_UPDATE_TAG or VINOWATCH_VERSION:
#   curl -fsSL https://github.com/karanshukla/vinoWatch/releases/latest/download/install.sh | sh
# with options after `sh -s --`, e.g. `| sh -s -- --no-gui`.
# It also installs itself as vinowatch-upgrade, which the tray's "Update to
# vN" runs (`vinowatch-upgrade vN` does the same by hand).
# On Fedora Atomic and other image-based distros, build in a toolbox and run
# this on the host: it reuses target/release/vinowatch when cargo isn't here.
set -eu

repo="karanshukla/vinoWatch"
bin="$HOME/.local/bin/vinowatch"
upgrade="$HOME/.local/bin/vinowatch-upgrade"
unit_dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
autostart="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/vinowatch.desktop"
data_dir="${XDG_DATA_HOME:-$HOME/.local/share}"
launcher="$data_dir/applications/vinowatch.desktop"
hicolor="$data_dir/icons/hicolor"
# The root half of "Reset NPU driver", kept from the release so it can be
# set up later without unpacking the tarball by hand.
npu_reset="$data_dir/vinowatch"

# Printed from here, not read out of $0, which is the shell when piped.
usage() {
    cat <<'EOF'
Usage: vinowatch-upgrade [--gui | --no-gui] [vN.N.N]
       vinowatch-upgrade --uninstall

The same options work on install.sh. Piped from curl, put them after `sh -s --`.

  --gui        add the tray to an install that left it out
  --no-gui     only the vinowatch command: no tray, unit or launcher entry
  --uninstall  remove vinoWatch
  -h, --help   show this and change nothing
  vN.N.N       install that release, even from a checkout

With neither --gui nor --no-gui, an upgrade keeps what is installed and a new
install gets the tray. Without vN.N.N, a download takes the release named by
VINO_UPDATE_TAG or VINOWATCH_VERSION, or else the latest.
EOF
}

# Everything runs from main, called on the last line, so a download cut
# short can't run half of this script.
main() {
    gui='' uninstall=0 tag_arg=''
    for arg in "$@"; do
        case "$arg" in
            --gui) gui=1 ;;
            --no-gui) gui=0 ;;
            --uninstall) uninstall=1 ;;
            -h | --help) usage; exit 0 ;;
            v[0-9]*) tag_arg=$arg ;;
            *) echo "Unknown option $arg. Try --help." >&2; exit 2 ;;
        esac
    done

    if [ "$uninstall" = 1 ]; then
        remove_tray
        rm -f "$bin" "$upgrade" \
            "$npu_reset/install-npu-reset.sh" "$npu_reset/vino-npu-reset.service" \
            "$npu_reset/vino-npu-reset.rules"
        rmdir "$npu_reset" 2>/dev/null || true
        echo "Removed vinoWatch."
        # The root half lives in /etc, out of this script's reach.
        if [ -f /etc/systemd/system/vino-npu-reset.service ]; then
            echo "The NPU reset unit is still installed. To remove it:"
            echo "  sudo rm -f /etc/systemd/system/vino-npu-reset.service /etc/polkit-1/rules.d/50-vino-npu-reset.rules"
            echo "  sudo systemctl daemon-reload"
        fi
        exit 0
    fi

    if [ -z "$gui" ]; then
        gui=1
        if [ -e "$bin" ] && [ ! -e "$unit_dir/vinowatch.service" ]; then gui=0; fi
    fi

    here=
    [ -n "$tag_arg" ] || find_source
    [ -n "$here" ] || download_release
    build_or_reuse
    install_files
    if [ "$gui" = 1 ]; then
        install_tray_files
        start_with_the_session
    else
        remove_tray
        echo "Installed $bin, without the tray. Try: vinowatch status"
        case ":$PATH:" in
            *":$HOME/.local/bin:"*) ;;
            *) echo "$HOME/.local/bin is not on your PATH; add it to run vinowatch by name." ;;
        esac
    fi
}

# Everything only the tray uses.
remove_tray() {
    systemctl --user disable --now vinowatch.service 2>/dev/null || true
    rm -f "$unit_dir/vinowatch.service" "$autostart" "$launcher" \
        "$hicolor/scalable/apps/vinowatch.svg" \
        "$hicolor/symbolic/apps/vinowatch-symbolic.svg" \
        "$hicolor/symbolic/apps/vinowatch-active-symbolic.svg" \
        "$hicolor/symbolic/apps/vinowatch-low-memory-symbolic.svg"
    systemctl --user daemon-reload 2>/dev/null || true
}

# Sets $here to the checkout or unpacked release this script sits in, or
# leaves it empty.
find_source() {
    # Piped into sh, $0 is the shell rather than this file, and dirname "$0" is
    # whatever directory curl ran in. Only trust the files next to this script
    # when it really is one: a checkout, or an unpacked release archive.
    here=
    if [ -f "$0" ] && [ "$(basename "$0")" = install.sh ]; then
        dir=$(cd "$(dirname "$0")" && pwd)
        if grep -qx 'name = "vinowatch"' "$dir/Cargo.toml" 2>/dev/null ||
            { [ -f "$dir/vinowatch" ] && [ -f "$dir/vinowatch.service" ]; }; then
            here=$dir
        fi
    fi
}

# Downloads and verifies the release, and points $here at it.
download_release() {
    case "$(uname -m)" in
        x86_64) arch=x86_64 ;;
        aarch64 | arm64) arch=aarch64 ;;
        *) echo "No prebuilt binary for $(uname -m). Build from a checkout instead." >&2; exit 1 ;;
    esac
    version=${tag_arg:-${VINO_UPDATE_TAG:-${VINOWATCH_VERSION:-latest}}}
    case "$version" in
        *[!A-Za-z0-9.+-]*) echo "$version isn't a release tag like v0.1.0." >&2; exit 1 ;;
        [0-9]*) version="v$version" ;;
    esac
    if [ "$version" = latest ]; then
        url="https://github.com/$repo/releases/latest/download"
    else
        url="https://github.com/$repo/releases/download/$version"
    fi
    # Debian and openSUSE minimal installs can have wget without curl.
    if command -v curl >/dev/null 2>&1; then
        fetch() { curl -fsSL -o "$1" "$2"; }
    elif command -v wget >/dev/null 2>&1; then
        fetch() { wget -q -O "$1" "$2"; }
    else
        echo "Neither curl nor wget is installed, so the release can't be downloaded." >&2
        exit 1
    fi
    tarball="vinowatch-$arch-linux.tar.gz"
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    echo "Downloading vinowatch $version for $arch..."
    fetch "$tmp/$tarball" "$url/$tarball"
    if ! fetch "$tmp/SHA256SUMS" "$url/SHA256SUMS"; then
        echo "Couldn't download SHA256SUMS for vinowatch $version, so the download can't be verified." >&2
        echo "Pick another release by its tag (e.g. v0.1.0), or build from a checkout with ./install.sh." >&2
        exit 1
    fi
    count=$(awk -v f="$tarball" '$2 == f { n++ } END { print n + 0 }' "$tmp/SHA256SUMS")
    if [ "$count" -ne 1 ]; then
        echo "SHA256SUMS lists $tarball $count times, expected once." >&2
        exit 1
    fi
    if ! (cd "$tmp" && awk -v f="$tarball" '$2 == f' SHA256SUMS | sha256sum -c --strict --quiet -); then
        echo "$tarball doesn't match its SHA256SUMS entry. Not installing it." >&2
        exit 1
    fi
    tar -xzf "$tmp/$tarball" -C "$tmp"
    here="$tmp/vinowatch"
}

# Sets $built to the binary to install.
build_or_reuse() {
    # Release archives ship the binary. A checkout has Cargo.toml instead.
    if [ -f "$here/Cargo.toml" ]; then
        built="$here/target/release/vinowatch"
        if command -v cargo >/dev/null 2>&1; then
            if [ "$gui" = 1 ]; then
                cargo build --release --locked --manifest-path "$here/Cargo.toml"
            else
                cargo build --release --locked --no-default-features --manifest-path "$here/Cargo.toml"
            fi
        elif [ -x "$built" ]; then
            # An image-based host (Silverblue, Kinoite, Bazzite, Aeon) keeps
            # toolchains in a toolbox; installing still has to happen out here,
            # where systemctl --user reaches the session's user manager.
            echo "No cargo here; installing the build already in target/release."
        else
            echo "No cargo here to build vinowatch with. Either:" >&2
            echo "  - install the latest release instead (no toolchain needed):" >&2
            echo "      curl -fsSL https://github.com/$repo/releases/latest/download/install.sh | sh" >&2
            echo "  - or build in a toolbox/distrobox, then rerun this on the host:" >&2
            echo "      toolbox run cargo build --release --locked && ./install.sh" >&2
            exit 1
        fi
    elif [ "$gui" = 1 ]; then
        built="$here/vinowatch"
    else
        # Built without the tray, so plain `vinowatch` prints to the terminal.
        built="$here/vinowatch-cli"
        if [ ! -f "$built" ]; then
            echo "That release has no build without the tray. Pick a newer one, or pass --gui." >&2
            exit 1
        fi
    fi
}

install_files() {
    # install(1) replaces the file in place, including an old symlink, and a
    # running tray keeps its old inode until the restart below.
    install -Dm755 "$built" "$bin"
    # This script again, as the tray's "Update to vN": run from ~/.local/bin, it
    # takes the download path above. Only from a release: a build from a
    # checkout keeps itself, and the tray links to the release page instead. An
    # older copy would put the release back over it.
    if [ -f "$here/Cargo.toml" ]; then
        rm -f "$upgrade"
    else
        install -Dm755 "$here/install.sh" "$upgrade"
    fi
    # install-npu-reset.sh needs its unit and rule beside it. All three come from
    # the checkout or the tarball checked against SHA256SUMS above; 0.1.0 had
    # none of them.
    if [ -f "$here/install-npu-reset.sh" ] && [ -f "$here/vino-npu-reset.service" ] &&
        [ -f "$here/vino-npu-reset.rules" ]; then
        install -Dm755 "$here/install-npu-reset.sh" "$npu_reset/install-npu-reset.sh"
        install -Dm644 "$here/vino-npu-reset.service" "$npu_reset/vino-npu-reset.service"
        install -Dm644 "$here/vino-npu-reset.rules" "$npu_reset/vino-npu-reset.rules"
    fi
}

install_tray_files() {
    install -Dm644 "$here/vinowatch.service" "$unit_dir/vinowatch.service"
    # The tray draws its own icons too, so a build without this flag (an older
    # release, or --no-default-features) still shows one.
    if ! "$bin" --install-icons "$data_dir" >/dev/null 2>&1; then
        echo "This vinowatch can't install its icons; the tray will draw its own."
    fi
    # Plasma keeps icons it has looked up in memory, so an updated icon wouldn't
    # show until the next login. This is the signal an icon theme change sends.
    dbus-send --session --type=signal /KIconLoader org.kde.KIconLoader.iconChanged int32:0 \
        2>/dev/null || true
}

# launcher_entry EXEC: the app launcher's entry, as the other vino apps have.
launcher_entry() {
    mkdir -p "$(dirname "$launcher")"
    cat >"$launcher" <<EOF
[Desktop Entry]
Type=Application
Name=vinoWatch
GenericName=OpenVINO Monitor
Comment=Monitor CPU, RAM, and NPU usage of OpenVINO apps in the system tray
Exec=$1
Icon=vinowatch
Terminal=false
Categories=System;Monitor;
Keywords=openvino;npu;cpu;ram;memory;monitor;tray;vino;
StartupNotify=false
EOF
}

start_with_the_session() {
    if systemctl --user daemon-reload 2>/dev/null; then
        systemctl --user enable vinowatch.service
        # Restart, not start: an idle tray is hidden, and starting a running unit
        # does nothing, so the launcher would look broken. A fresh tray stays in
        # view for its first idle minutes.
        launcher_entry "systemctl --user restart vinowatch.service"
        # XFCE, LXQt, MATE, Budgie and Cinnamon before 6.8 never start
        # graphical-session.target, so the unit's WantedBy doesn't fire there; their
        # session managers run XDG autostart entries instead. X-systemd-skip keeps
        # systemd's autostart generator (GNOME, Plasma, COSMIC, uwsm) off it, as
        # the target starts the unit there. Starting a running unit does nothing.
        mkdir -p "$(dirname "$autostart")"
        cat >"$autostart" <<'EOF'
[Desktop Entry]
Type=Application
Name=vinoWatch
Comment=Monitor CPU, RAM, and NPU usage of OpenVINO apps in the system tray
Exec=systemctl --user start vinowatch.service
Icon=vinowatch
NoDisplay=true
X-systemd-skip=true
EOF
        # Only start it when a graphical session is up; otherwise it starts at the next login.
        if systemctl --user is-active --quiet graphical-session.target; then
            systemctl --user restart vinowatch.service
            echo "Installed. The tray starts with your graphical session."
        elif [ -n "${WAYLAND_DISPLAY:-}" ]; then
            # A Wayland session that never starts graphical-session.target: sway or
            # Hyprland launched without uwsm or sway-systemd. The unit's WantedBy
            # never fires there, so start it now and say how to make it stick.
            systemctl --user restart vinowatch.service
            echo "Installed and started. Your session doesn't start graphical-session.target,"
            echo "so add this to your compositor's config to start the tray at each login:"
            case "${XDG_CURRENT_DESKTOP:-}" in
                *Hyprland*) echo "  exec-once = systemctl --user start vinowatch.service" ;;
                *sway*) echo "  exec systemctl --user start vinowatch.service" ;;
                *) echo "  systemctl --user start vinowatch.service" ;;
            esac
        elif [ -n "${DISPLAY:-}" ]; then
            # An X11 session without the target: XFCE, MATE, LXQt and the like.
            # The autostart entry covers the next login.
            systemctl --user restart vinowatch.service
            echo "Installed and started. It starts at each login from $autostart."
        else
            echo "Installed. The tray starts with your graphical session."
        fi
    else
        # ~/.local/bin isn't on every session's PATH, hence the full path.
        launcher_entry "\"$bin\""
        echo "Installed $bin. No systemd user session here, so run vinowatch yourself,"
        echo "from a terminal or the app launcher."
    fi
}

main "$@"
