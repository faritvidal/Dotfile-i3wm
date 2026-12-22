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
| Logitech keys | [Solaar](https://github.com/pwr-Solaar/Solaar): MX Keys screenshot key opens flameshot, calculator key opens gnome-calculator |
| Tray | nm-applet, blueman-applet |
| Network notifications | `net-notify.sh`: names the interface on disconnect and labels Docker's networks, instead of nm-applet's generic "Disconnected" |
| Shell | zsh + [oh-my-zsh](https://github.com/ohmyzsh/ohmyzsh), theme [powerlevel10k](https://github.com/romkatv/powerlevel10k), plugins [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions) and [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting), `ls` with [colorls](https://github.com/athityakumar/colorls) |
| Terminal font | MesloLGS NF (Nerd Font, needed by powerlevel10k and colorls) |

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
| `--no-zsh` | skip zsh, oh-my-zsh, powerlevel10k, Nerd Font and colorls, and keep your current shell |
| `--no-solaar` | skip Solaar and the Logitech key rules |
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
| `betterlockscreen/betterlockscreenrc` | `~/.config/betterlockscreenrc` |
| `solaar/rules.yaml` | `~/.config/solaar/rules.yaml` |
| `rofi/Adapta.rasi` | `~/.config/rofi/themes/Adapta.rasi` |
| `images/` | `~/Pictures/` (`wallpaper1.jpg` is the background and lock image) |
| `fonts/` | `~/.local/share/fonts/` |
| `zsh/.zshrc` | `~/.zshrc` |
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

## Logitech MX Keys: screenshot and calculator keys

Logitech Options+ does not exist for Linux, so [Solaar](https://github.com/pwr-Solaar/Solaar)
takes its place.

The MX Keys screenshot key (next to the calculator key) does not send `Print`:
the keyboard sends **Super+Shift+4**, the macOS screenshot shortcut, which i3
uses to move the window to workspace 4. Solaar *diverts* the key, so the
keyboard reports it to Solaar instead, and `solaar/rules.yaml` runs:

| Key | Runs |
|---|---|
| Screen Capture | `flameshot gui` |
| Calculator | `gnome-calculator` |

`Super+Shift+4` typed by hand still moves the window to workspace 4.

i3 starts Solaar through `~/.config/i3/scripts/solaar-start.sh`. On start
Solaar re-applies `~/.config/solaar/config.yaml` to the keyboard, and a key
saved there as `Regular` undoes the diversion. The script marks both keys as
diverted (ids `10` and `266` in `divert-keys`) before starting Solaar.

The installer adds the `ppa:solaar-unifying/stable` PPA, because Ubuntu 20.04
ships Solaar 1.0.1, which has no rules, and installs `python3-evdev`, which
its rules engine needs (without it `solaar` fails with
`No module named 'evdev'`). After installing, replug the Logitech receiver or
reboot so the udev permissions apply.

Solaar must be running for the keys to work: if you close it, the screenshot
key sends Super+Shift+4 again.

## Network notifications (Docker)

Docker creates a bridge (`br-*`) and a `veth` pair for every network and
container, and removes them when they stop. NetworkManager tracks those
interfaces, so nm-applet showed a plain **Disconnected / Network**
notification every time Docker removed one, while the wifi was still up.

The installer turns those nm-applet notifications off:

```sh
gsettings set org.gnome.nm-applet disable-disconnected-notifications true
```

and i3 starts `~/.config/i3/scripts/net-notify.sh` instead. It reads
`nmcli monitor` and shows:

| Event | Notification |
|---|---|
| Docker removes a network (`br-*`, `docker0`) | low urgency, **Docker: red eliminada**, with the network name and bridge (`mi-red (br-05e6ff161ad5)`) |
| Docker removes a `veth` (container stopped) | nothing |
| Wifi or ethernet disconnects | critical, **Desconectado: wlp3s0** |

nm-applet's connect notifications and tray icon stay as they were. Only one
copy of the script runs: on `Mod+Shift+r` the new one stops the previous one.

To go back to nm-applet's notifications, remove the `net-notify.sh` line from
`~/.config/i3/config` and run
`gsettings set org.gnome.nm-applet disable-disconnected-notifications false`.
To stop seeing Docker's networks at all, tell NetworkManager to leave them
unmanaged (`unmanaged-devices=interface-name:docker*;interface-name:br-*;interface-name:veth*`
in `/etc/NetworkManager/conf.d/`).

## Monitors (laptop / dock / KVM)

On every i3 start or reload, `autorandr-apply.sh` loads the autorandr
profile matching the connected monitors and `dock-kvm-watch.sh` watches for
KVM switches:

- **Switching away** (monitors gone, dock still present): the X layout is left
  alone and DPMS is paused, and every workspace is moved to the laptop panel
  in i3 only. Turning the MST outputs off with their monitors already gone
  corrupts i915's MST state (`Failed to get ACT`), and only reseating the
  laptop recovered it.
- **Switching back**: it waits for the MST tree to settle, then cycles
  `mobile` → `docked` so X modesets the new connectors and i3 puts each
  workspace back on its monitor.

autorandr's own udev hook (`autorandr.service`) is masked by the installer:
it re-applied a layout on every DRM event, in the middle of MST enumeration.

`dock-kvm-recover.sh` (USB reset of the dock plus a DRM re-detect) stays as a
manual tool. It needs root, so the installer adds a passwordless `sudo` rule
limited to that one script, installed root-owned in `/usr/local/sbin`.

You can also trigger it by hand with `Mod+Shift+r`, or with `a` in the power menu.

## Adapting it to your machine

Some values come from my hardware and will not match yours:

- **Monitor names** (`eDP-1`, `DP-2-2-1`, `DP-2-2-2-1`, `DP-2`) in
  `~/.config/i3/config`, under `#monitor`. List yours with `xrandr --query`.
- **autorandr profiles**: they match my monitors' EDIDs. Recreate them with
  your monitors connected, for example `autorandr --save docked --force`.
- **Terminal font**: set your terminal to `MesloLGS NF`, or the
  powerlevel10k prompt and colorls icons show as empty boxes. In Terminator:
  right click > Preferences > Profiles > uncheck "Use the system fixed width
  font" and choose `MesloLGS NF Regular`.
- **Private shell settings** (NAS mounts, aliases with IPs...) go in
  `~/.zshrc.local`, which `.zshrc` loads if it exists and is not in this repo.
- **Bar modules** (`spotify`, `battery`, ...) in the `bar { status_command ... }`
  block.

If you don't use a dock or KVM, install with `--no-monitors`.
