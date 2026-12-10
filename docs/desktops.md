# Desktops

`vinoWatch` uses StatusNotifierItem, which requires a compatible tray host on your desktop or panel.

## Tray host support

| Desktop | Tray host | Left click | Hides when idle |
|---|---|---|---|
| KDE Plasma | Built in | Opens menu | Yes |
| GNOME | [AppIndicator extension](https://extensions.gnome.org/extension/615/appindicator-support/) (default on Ubuntu); no tooltip | Opens menu (after double-click delay) | Yes |
| COSMIC | Built in; no tooltip | Opens menu | No |
| XFCE | Status Tray plugin (in default panel) | Opens menu | Yes |
| Cinnamon | Built in (`xapp-sn-watcher`) | Right click for menu | Yes |
| MATE | Notification Area applet | Right click for menu | Yes |
| LXQt | Status Notifier plugin; title-only tooltip | Right click for menu | No |
| Budgie | Built in | Opens menu | No |
| sway, Hyprland | Waybar `tray` module | Opens menu | Yes |

KDE Plasma and sway/Waybar are tested directly; other rows reflect each tray host's implementation. On hosts that draw symbolic icons without recoloring them (LXQt, MATE, `swaybar`), `vinoWatch` sends light pixmaps instead.

## Session startup and app launcher

The systemd user unit starts with `graphical-session.target`. For desktops that do not activate it, `install.sh` also adds `~/.config/autostart/vinowatch.desktop`. If `vinoWatch` starts before your panel is ready, it waits for a tray host rather than exiting.

`install.sh` also installs `~/.local/share/applications/vinowatch.desktop`, which restarts the service so an idle-hidden icon becomes visible again.

## sway and Hyprland

Both compositors only activate `graphical-session.target` under a session wrapper like [uwsm](https://github.com/Vladimir-csp/uwsm) or `sway-systemd`. Otherwise, start the service from your compositor config:

```text
exec systemctl --user start vinowatch.service             # sway
exec-once = systemctl --user start vinowatch.service      # Hyprland
```

If you launch your compositor with `dbus-run-session`, its session bus differs from systemd's; run `exec vinowatch` directly instead.

`swaybar`'s built-in tray displays the icon without menus or tooltips, so Waybar is recommended on sway.

## X11 panels

Legacy XEmbed panels (`i3bar`, `tint2`, `polybar`) require [snixembed](https://git.sr.ht/~steef/snixembed). Through `snixembed`, right-click opens the menu and the icon neither hides nor turns amber.

## Notifications

Desktop notifications from **Check NPU driver** require a notification daemon (`mako`, `dunst`, `swaync`, etc.). Without one, the result still appears in the tray menu and tooltip.
