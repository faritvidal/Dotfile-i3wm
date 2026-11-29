# Dotfile for i3wm by Farit Vidal
My configuration for i3wm

# Installation
```
git clone https://github.com/faritvidal/Dotfile-i3wm.git

cd Dotfile-i3wm

chmod +x install_i3wm.sh
```
# Excute with your user
```
sudo ./install_i3wm.sh
```

# Layout
| Repo path | Installed to |
|---|---|
| `configFile/config` | `~/.config/i3/config` |
| `configFile/scripts/` | `~/.config/i3/scripts/` (autorandr, dock/KVM recovery, monitor refresh, autostart) |
| `configFile/sudoers.d/dock-kvm-recover` | `/etc/sudoers.d/dock-kvm-recover` |
| `autorandr/` | `~/.config/autorandr/` (profiles: docked, kvm, laptop, mobile) |
| `autorandr/systemd/.../override.conf` | `/etc/systemd/system/autorandr.service.d/override.conf` |
| `betterlockscreen/betterlockscreenrc` | `~/.config/betterlockscreenrc` |
| `rofi/Adapta.rasi` | `~/Adapta.rasi` |
| `images/` | `~/Pictures/` (wallpaper1.jpg is the current background) |

Status bar: [bumblebee-status](https://github.com/tobi-wan-kenobi/bumblebee-status), cloned into `~/.config/i3/bumblebee-status`.
Lock screen: `betterlockscreen` + `xautolock` (1 min idle).

> Note: the monitor names in `config` (`eDP-1`, `DP-2-2-1`, ...), the autorandr profiles
> and the sudoers rule (user `jokerlight`) are specific to my machine; adjust them for yours.
