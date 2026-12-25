#!/bin/sh
# End-to-end tests for install.sh's release download: checksum checks,
# --help, picking a release, the release-archive branch and --uninstall.
#
# Usage: tests/install-e2e.sh path/to/vinowatch
#
# Nothing is downloaded and nothing touches the real home: a fake curl on
# PATH serves files from a local directory (and logs the URLs asked for), a
# fake systemctl fails like a machine with no user session, a fake cargo
# fails instead of building the checkout, and every run gets its own HOME.
set -eu

if [ $# -ne 1 ] || [ ! -x "$1" ]; then
    echo "usage: $0 path/to/vinowatch" >&2
    exit 2
fi
binary=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

case "$(uname -m)" in
    x86_64) arch=x86_64 ;;
    aarch64 | arm64) arch=aarch64 ;;
    *) echo "no release for $(uname -m)" >&2; exit 2 ;;
esac
tarball="vinowatch-$arch-linux.tar.gz"

# A release laid out as release.yml packs it.
mkdir -p "$work/pack/vinowatch" "$work/release" "$work/fakebin"
cp "$binary" "$work/pack/vinowatch/vinowatch"
# Stands in for the build without the tray, and says which one was installed.
printf '#!/bin/sh\necho "no tray"\n' > "$work/pack/vinowatch/vinowatch-cli"
chmod +x "$work/pack/vinowatch/vinowatch-cli"
cp "$repo/vinowatch.service" "$repo/install.sh" "$repo/install-npu-reset.sh" \
    "$repo/vino-npu-reset.service" "$repo/vino-npu-reset.rules" "$work/pack/vinowatch/"
tar -czf "$work/good.tar.gz" -C "$work/pack" vinowatch
(cd "$work" && cp good.tar.gz "$tarball" && sha256sum "$tarball" > good.sums && rm "$tarball")

cat > "$work/fakebin/curl" <<'EOF'
#!/bin/sh
# curl -fsSL -o OUT URL, served from $FAKE_RELEASE.
out=$3 url=$4
echo "$url" >> "$FAKE_RELEASE/urls"
[ -f "$FAKE_RELEASE/$(basename "$url")" ] || exit 22
cp "$FAKE_RELEASE/$(basename "$url")" "$out"
EOF
printf '#!/bin/sh\nexit 1\n' > "$work/fakebin/systemctl"
printf '#!/bin/sh\necho "fake cargo" >&2\nexit 1\n' > "$work/fakebin/cargo"
printf '#!/bin/sh\nexit 0\n' > "$work/fakebin/dbus-send"
chmod +x "$work/fakebin/curl" "$work/fakebin/systemctl" "$work/fakebin/cargo" \
    "$work/fakebin/dbus-send"

failures=0
fail() { echo "FAIL: $*" >&2; failures=$((failures + 1)); }

# serve TARBALL SUMS: what the fake release holds. "-" leaves a file out.
serve() {
    rm -rf "$work/release" && mkdir -p "$work/release"
    [ "$1" = - ] || cp "$1" "$work/release/$tarball"
    [ "$2" = - ] || cp "$2" "$work/release/SHA256SUMS"
}

# run [ENV=VALUE...]: install.sh piped into sh, as the README says, in a new
# home, or in $keep_home. $args holds its options.
keep_home='' args=''
# shellcheck disable=SC2086 # $args is split into options on purpose
run() {
    home=${keep_home:-$(mktemp -d "$work/home.XXXXXX")}
    : > "$work/release/urls"
    set +e
    env -i PATH="$work/fakebin:/usr/bin:/bin" HOME="$home" FAKE_RELEASE="$work/release" \
        "$@" sh -s -- $args < "$repo/install.sh" > "$work/out" 2>&1
    status=$?
    set -e
}

expect_refused() {
    what=$1 message=$2
    [ "$status" -eq 1 ] || fail "$what: exit $status, wanted 1"
    grep -q "$message" "$work/out" || fail "$what: no '$message' in: $(cat "$work/out")"
    [ ! -e "$home/.local/bin/vinowatch" ] || fail "$what: installed anyway"
}

icons="scalable/apps/vinowatch.svg symbolic/apps/vinowatch-symbolic.svg
symbolic/apps/vinowatch-active-symbolic.svg symbolic/apps/vinowatch-low-memory-symbolic.svg"

# A good release installs the binary, the unit, the icons and the launcher entry.
serve "$work/good.tar.gz" "$work/good.sums"
run
[ "$status" -eq 0 ] || fail "good release: exit $status: $(cat "$work/out")"
"$home/.local/bin/vinowatch" --version | grep -q '^vinowatch ' || fail "installed binary doesn't run"
[ -f "$home/.config/systemd/user/vinowatch.service" ] || fail "no unit installed"
# The tray's "Update to vN" runs this copy.
[ -x "$home/.local/bin/vinowatch-upgrade" ] || fail "no vinowatch-upgrade installed"
for icon in $icons; do
    [ -f "$home/.local/share/icons/hicolor/$icon" ] || fail "no $icon"
done
# The root half of "Reset NPU driver", kept so nobody has to unpack the tarball.
[ -x "$home/.local/share/vinowatch/install-npu-reset.sh" ] || fail "no install-npu-reset.sh kept"
for f in vino-npu-reset.service vino-npu-reset.rules; do
    cmp -s "$repo/$f" "$home/.local/share/vinowatch/$f" || fail "$f not kept beside it"
done
grep -qx "https://github.com/karanshukla/vinoWatch/releases/latest/download/$tarball" \
    "$work/release/urls" || fail "latest URL: $(cat "$work/release/urls")"
grep -q "No systemd user session" "$work/out" || fail "no-session message missing"
# The app launcher's entry. With no unit to start, it runs the binary.
launcher="$home/.local/share/applications/vinowatch.desktop"
grep -qx "Exec=\"$home/.local/bin/vinowatch\"" "$launcher" || fail "no launcher entry for the binary"
grep -qx 'Icon=vinowatch' "$launcher" || fail "launcher entry has no icon"
! grep -q '^NoDisplay' "$launcher" || fail "launcher entry is hidden"
if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "$launcher" || fail "launcher entry doesn't validate"
fi

# --uninstall removes every file it installed.
set +e
env -i PATH="$work/fakebin:/usr/bin:/bin" HOME="$home" sh "$repo/install.sh" --uninstall > "$work/out" 2>&1
status=$?
set -e
[ "$status" -eq 0 ] || fail "uninstall: exit $status"
left=$(find "$home" -type f)
[ -z "$left" ] || fail "uninstall left: $left"
[ ! -e "$home/.local/share/vinowatch" ] || fail "uninstall left ~/.local/share/vinowatch"

# An X11 session whose manager never starts graphical-session.target (XFCE,
# MATE, LXQt): started now, and an XDG autostart entry for the next login.
# This systemctl works, except that the target isn't active.
mkdir -p "$work/sdbin"
cat > "$work/sdbin/systemctl" <<'EOF'
#!/bin/sh
echo "$*" >> "$HOME/systemctl.log"
case "$*" in *is-active*) exit 3 ;; esac
exit 0
EOF
chmod +x "$work/sdbin/systemctl"
run PATH="$work/sdbin:$work/fakebin:/usr/bin:/bin" DISPLAY=:0
[ "$status" -eq 0 ] || fail "X11 session: exit $status: $(cat "$work/out")"
entry="$home/.config/autostart/vinowatch.desktop"
grep -qx 'Exec=systemctl --user start vinowatch.service' "$entry" || fail "no autostart entry"
grep -qx 'X-systemd-skip=true' "$entry" || fail "autostart entry not skipped by systemd"
grep -qx -- '--user restart vinowatch.service' "$home/systemctl.log" || fail "X11 session: not started"
# With a user manager the launcher goes through the unit, so a second click
# never starts a second tray.
launcher="$home/.local/share/applications/vinowatch.desktop"
grep -qx 'Exec=systemctl --user restart vinowatch.service' "$launcher" || fail "no launcher entry for the unit"
if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "$launcher" || fail "unit launcher entry doesn't validate"
fi
grep -q "starts at each login" "$work/out" || fail "X11 session message: $(cat "$work/out")"
set +e
env -i PATH="$work/sdbin:$work/fakebin:/usr/bin:/bin" HOME="$home" sh "$repo/install.sh" --uninstall > "$work/out" 2>&1
set -e
rm -f "$home/systemctl.log"
left=$(find "$home" -type f)
[ -z "$left" ] || fail "uninstall left: $left"

# --no-gui installs the command and nothing of the tray, an upgrade with no
# option keeps it that way, --gui adds the tray, and --no-gui takes it away.
is_command_only() {
    [ "$status" -eq 0 ] || fail "$1: exit $status: $(cat "$work/out")"
    [ "$("$home/.local/bin/vinowatch")" = "no tray" ] || fail "$1: not the build without the tray"
    [ -x "$home/.local/bin/vinowatch-upgrade" ] || fail "$1: no vinowatch-upgrade"
    left=$(find "$home" -name '*.desktop' -o -name '*.svg' -o -name vinowatch.service)
    [ -z "$left" ] || fail "$1: tray files: $left"
}
args=--no-gui
run
is_command_only "--no-gui"
keep_home=$home args=
run
is_command_only "upgrade of a --no-gui install"
args=--gui
run
[ "$status" -eq 0 ] || fail "--gui: exit $status: $(cat "$work/out")"
cmp -s "$binary" "$home/.local/bin/vinowatch" || fail "--gui: not the tray build"
[ -f "$home/.config/systemd/user/vinowatch.service" ] || fail "--gui: no unit"
args=
run
[ -f "$home/.config/systemd/user/vinowatch.service" ] || fail "upgrade dropped the tray"
args=--no-gui
run
is_command_only "--no-gui over the tray"
keep_home=
args=--nope
run
[ "$status" -eq 2 ] || fail "--nope: exit $status, wanted 2"
[ -z "$(find "$home" -type f)" ] || fail "--nope: installed anyway"
args=

# A version picks that release, with or without the v.
run VINOWATCH_VERSION=0.3.0
[ "$status" -eq 0 ] || fail "VINOWATCH_VERSION=0.3.0: exit $status"
grep -qx "https://github.com/karanshukla/vinoWatch/releases/download/v0.3.0/$tarball" \
    "$work/release/urls" || fail "version URL: $(cat "$work/release/urls")"

# Anything that isn't tag-shaped never reaches a URL.
run VINOWATCH_VERSION='v1;x'
expect_refused "VINOWATCH_VERSION='v1;x'" "isn't a release tag"
[ ! -s "$work/release/urls" ] || fail "fetched with a bad version"
run VINOWATCH_VERSION='../../x'
expect_refused "VINOWATCH_VERSION=../../x" "isn't a release tag"

# expect_release TAG WHAT: the last run downloaded that release.
expect_release() {
    [ "$status" -eq 0 ] || fail "$2: exit $status: $(cat "$work/out")"
    grep -qx "https://github.com/karanshukla/vinoWatch/releases/download/$1/$tarball" \
        "$work/release/urls" || fail "$2: $(cat "$work/release/urls")"
}
run VINO_UPDATE_TAG=v0.4.0
expect_release v0.4.0 "VINO_UPDATE_TAG"
run VINO_UPDATE_TAG=v0.4.0 VINOWATCH_VERSION=v0.3.0
expect_release v0.4.0 "VINO_UPDATE_TAG over VINOWATCH_VERSION"
args=v0.5.0
run VINO_UPDATE_TAG=v0.4.0 VINOWATCH_VERSION=v0.3.0
expect_release v0.5.0 "an argument over both variables"
args='v1;x'
run
expect_refused "argument v1;x" "isn't a release tag"
[ ! -s "$work/release/urls" ] || fail "fetched with a bad argument"
args=v1/../../x
run
expect_refused "argument v1/../../x" "isn't a release tag"
args=
run VINO_UPDATE_TAG='../../x'
expect_refused "VINO_UPDATE_TAG=../../x" "isn't a release tag"

# run_checkout [ARG...]: ./install.sh in the clone.
run_checkout() {
    home=$(mktemp -d "$work/home.XXXXXX")
    : > "$work/release/urls"
    set +e
    env -i PATH="$work/fakebin:/usr/bin:/bin" HOME="$home" FAKE_RELEASE="$work/release" \
        VINO_UPDATE_TAG=v0.4.0 sh "$repo/install.sh" "$@" > "$work/out" 2>&1
    status=$?
    set -e
}
run_checkout v0.5.0
expect_release v0.5.0 "a version argument in a checkout"
[ -x "$home/.local/bin/vinowatch-upgrade" ] || fail "release from a checkout: no vinowatch-upgrade"
# The variables don't turn a build from source into a download.
run_checkout
grep -q "fake cargo" "$work/out" || fail "checkout: didn't build: $(cat "$work/out")"
[ ! -s "$work/release/urls" ] || fail "checkout: downloaded"

# --help and -h print the options, piped or as a file, and do nothing else.
expect_help() {
    [ "$status" -eq 0 ] || fail "$1: exit $status"
    grep -q '^Usage: vinowatch-upgrade' "$work/out" || fail "$1: $(cat "$work/out")"
    [ ! -s "$work/release/urls" ] || fail "$1: downloaded"
    [ -z "$(find "$home" -type f)" ] || fail "$1: changed something"
}
for args in --help -h "--uninstall --help" "v0.5.0 -h"; do
    run
    expect_help "piped $args"
done
args=
run_checkout --help
expect_help "file --help"

# The installed copy removes the install, itself included.
run
home_installed=$home
set +e
env -i PATH="$work/fakebin:/usr/bin:/bin" HOME="$home_installed" \
    "$home_installed/.local/bin/vinowatch-upgrade" --uninstall > "$work/out" 2>&1
status=$?
set -e
[ "$status" -eq 0 ] || fail "vinowatch-upgrade --uninstall: exit $status: $(cat "$work/out")"
left=$(find "$home_installed" -type f)
[ -z "$left" ] || fail "vinowatch-upgrade --uninstall left: $left"

# A tarball that doesn't match its checksum.
printf 'not the release' > "$work/bad.tar.gz"
serve "$work/bad.tar.gz" "$work/good.sums"
run
expect_refused "corrupt tarball" "doesn't match its SHA256SUMS entry"

# No SHA256SUMS at all.
serve "$work/good.tar.gz" -
run
expect_refused "no SHA256SUMS" "can't be verified"

# Two entries for the tarball, so the check can't tell which one counts.
cat "$work/good.sums" "$work/good.sums" > "$work/dup.sums"
serve "$work/good.tar.gz" "$work/dup.sums"
run
expect_refused "duplicate entry" "expected once"

# An entry for some other file only.
sed "s/$tarball/other.tar.gz/" "$work/good.sums" > "$work/other.sums"
serve "$work/good.tar.gz" "$work/other.sums"
run
expect_refused "no entry" "0 times"

# A download of install.sh itself that was cut short runs nothing: every
# step is in a function, and main is only called on the last line.
serve "$work/good.tar.gz" "$work/good.sums"
lines=$(wc -l < "$repo/install.sh")
for keep in $((lines / 4)) $((lines / 2)) $((lines - 1)); do
    home=$(mktemp -d "$work/home.XXXXXX")
    : > "$work/release/urls"
    head -n "$keep" "$repo/install.sh" |
        env -i PATH="$work/fakebin:/usr/bin:/bin" HOME="$home" FAKE_RELEASE="$work/release" \
            sh -s > "$work/out" 2>&1 || true
    left=$(find "$home" -type f)
    [ -z "$left" ] || fail "cut at line $keep: installed $left"
    [ ! -s "$work/release/urls" ] || fail "cut at line $keep: downloaded anyway"
done

# Run from an unpacked release archive: installs what's next to it.
home=$(mktemp -d "$work/home.XXXXXX")
mkdir -p "$work/unpacked" && tar -xzf "$work/good.tar.gz" -C "$work/unpacked"
set +e
env -i PATH="$work/fakebin:/usr/bin:/bin" HOME="$home" FAKE_RELEASE="$work/release" \
    sh "$work/unpacked/vinowatch/install.sh" > "$work/out" 2>&1
status=$?
set -e
[ "$status" -eq 0 ] || fail "from the archive: exit $status: $(cat "$work/out")"
cmp -s "$binary" "$home/.local/bin/vinowatch" || fail "from the archive: wrong binary"
! grep -q "Downloading" "$work/out" || fail "from the archive: downloaded anyway"

if [ "$failures" -ne 0 ]; then
    echo "$failures failure(s)" >&2
    exit 1
fi
echo "install.sh: all checks passed"
