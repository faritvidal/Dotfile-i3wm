# Dotfiles for i3wm by Farit Vidal

My [i3wm](https://i3wm.org/) setup: config, status bar, lock screen, monitor
profiles for laptop/dock/KVM, and an installer that sets everything up on a
fresh Ubuntu.

![wallpaper](images/wallpaper1.jpg)

## What's included

| Piece | Tool |
|---|---|
| Window manager | i3 |
| Status bar | [bumblebee-status](https://github.com/tobi-wan-kenobi/bumblebee-status) (theme `iceberg`) |
| Launcher | rofi (`Adapta` theme) |
| Lock screen | [betterlockscreen](https://github.com/betterlockscreen/betterlockscreen) + [i3lock-color](https://github.com/Raymo111/i3lock-color), auto-lock after 1 min idle with xautolock |
| Monitors | autorandr profiles + scripts that recover the dock's monitors after a KVM switch |
| Wallpaper | feh |
| Screenshots | flameshot |
| Tray | nm-applet, blueman-applet |

## Requirements

- Ubuntu 20.04 or newer (other apt based distros may work, untested)
- A user with `sudo`

## Installation

```bash
git clone https://github.com/faritvidal/Dotfile-i3wm.git
cd Dotfile-i3wm
./install_i3wm.sh
```

Run it **as your normal user, without `sudo`**: it asks for your password
when it needs it. Running it with `sudo` would install everything into
root's home.

Optional flags:

| Flag | Effect |
|---|---|
| `--no-docker` | skip Docker CE and dockly |
| `--no-themes` | skip Flat Remix GTK/icon themes |
| `--no-monitors` | skip autorandr profiles and dock/KVM recovery |
| `--no-zsh` | keep your current login shell |
| `--no-upgrade` | skip `apt upgrade` |
| `--reboot` | reboot at the end without asking |

Example: `./install_i3wm.sh --no-docker --no-themes`

The installer is safe to run again: existing files are moved aside with a
`.bak-<date>` suffix before being replaced, and steps already done
(bumblebee-status, i3lock-color, betterlockscreen) are skipped.

## Repo layout

| Repo path | Installed to |
|---|---|
| `configFile/config` | `~/.config/i3/config` |
| `configFile/scripts/` | `~/.config/i3/scripts/` |
| `configFile/scripts/dock-kvm-recover.sh` | `/usr/local/sbin/dock-kvm-recover.sh` (root-owned) |
| `configFile/sudoers.d/dock-kvm-recover` | reference only; the installer generates `/etc/sudoers.d/dock-kvm-recover` for your user |
| `autorandr/` | `~/.config/autorandr/` (profiles `docked`, `kvm`, `laptop`, `mobile`) |
| `autorandr/systemd/autorandr.service.d/override.conf` | `/etc/systemd/system/autorandr.service.d/override.conf` |
| `betterlockscreen/betterlockscreenrc` | `~/.config/betterlockscreenrc` |
| `rofi/Adapta.rasi` | `~/.config/rofi/themes/Adapta.rasi` |
| `images/` | `~/Pictures/` (`wallpaper1.jpg` is the background and lock image) |
| `fonts/` | `~/.local/share/fonts/` |
| `scripts/` | legacy `i3exit` / `lock.sh`, no longer used by the config |

## Key bindings

`Mod` is the Super (Windows) key.

| Keys | Action |
|---|---|
| `Mod+Enter` | terminal |
| `Mod+d` | rofi launcher |
| `Mod+r` | resize mode |
| `Mod+Shift+e` | lock screen |
| `Mod+Shift+r` | refresh monitors, then restart i3 |
| `Mod+Shift+c` | reload config |
| `Mod+P` | power menu: `[d]`ark, `[l]`ock, `[a]`utorandr recovery, `[e]`logout, `[s]`uspend, `[h]`ibernate, `[r]`eboot, `[p]`oweroff |

## Monitors (laptop / dock / KVM)

On every i3 start or reload, `autorandr-apply.sh` loads the autorandr
profile matching the connected monitors and `dock-kvm-watch.sh` watches for
KVM switches. When the dock's monitors don't come back after a switch, it
runs `dock-kvm-recover.sh` (USB reset of the dock plus a DRM re-detect). That
needs root, so the installer adds a passwordless `sudo` rule limited to that
one script, installed root-owned in `/usr/local/sbin`.

You can also trigger it by hand with `Mod+Shift+r`, or with `a` in the power menu.

## Adapting it to your machine

Some values come from my hardware and will not match yours:

- **Monitor names** (`eDP-1`, `DP-2-2-1`, `DP-2-2-2-1`, `DP-2`) in
  `~/.config/i3/config`, under `#monitor`. List yours with `xrandr --query`.
- **autorandr profiles**: they match my monitors' EDIDs. Recreate them with
  your monitors connected, for example `autorandr --save docked --force`.
- **Bar modules** (`spotify`, `battery`, ...) in the `bar { status_command ... }`
  block.

If you don't use a dock or KVM, install with `--no-monitors`.
