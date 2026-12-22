#!/usr/bin/env bash
# Installs and configures i3wm with the dotfiles in this repo.
# Target: Ubuntu 20.04+ (written on 20.04). Created by Farit Vidal, 2019-06-13.
#
# Run as your normal user (NOT with sudo); it asks for sudo when needed:
#   ./install_i3wm.sh [options]
#
# Options:
#   --no-docker     skip Docker CE (and dockly)
#   --no-themes     skip GTK/icon themes
#   --no-monitors   skip autorandr profiles and dock/KVM recovery
#   --no-zsh        skip zsh, oh-my-zsh, powerlevel10k, Nerd Font and colorls
#   --no-solaar     skip Solaar (Logitech keyboard keys: screenshot, calculator)
#   --no-upgrade    skip "apt upgrade"
#   --reboot        reboot at the end without asking
#   -h, --help      show this help

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"
I3_DIR="$HOME/.config/i3"
RECOVER_BIN=/usr/local/sbin/dock-kvm-recover.sh
# Absolute home path hardcoded in the repo files; rewritten to $HOME on install.
REPO_HOME=/home/jokerlight

WITH_DOCKER=1 WITH_THEMES=1 WITH_MONITORS=1 WITH_ZSH=1 WITH_SOLAAR=1 WITH_UPGRADE=1 REBOOT=ask

usage() { sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit "${1:-0}"; }

for arg in "$@"; do
	case "$arg" in
		--no-docker)   WITH_DOCKER=0 ;;
		--no-themes)   WITH_THEMES=0 ;;
		--no-monitors) WITH_MONITORS=0 ;;
		--no-zsh)      WITH_ZSH=0 ;;
		--no-solaar)   WITH_SOLAAR=0 ;;
		--no-upgrade)  WITH_UPGRADE=0 ;;
		--reboot)      REBOOT=yes ;;
		-h|--help)     usage 0 ;;
		*) echo "Unknown option: $arg" >&2; usage 1 ;;
	esac
done

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*" >&2; }
die()  { printf '\033[1;31m[x] %s\033[0m\n' "$*" >&2; exit 1; }
has()  { command -v "$1" >/dev/null 2>&1; }

# Move an existing file/dir aside before replacing it.
backup() {
	if [ -e "$1" ] && [ ! -L "$1" ]; then
		mv "$1" "$1.bak-$STAMP"
		echo "    backup: $1.bak-$STAMP"
	fi
}

# apt install only the packages that exist in this release, warn about the rest.
apt_install() {
	local pkg ok=() missing=()
	for pkg in "$@"; do
		if apt-cache show "$pkg" >/dev/null 2>&1; then ok+=("$pkg"); else missing+=("$pkg"); fi
	done
	[ ${#missing[@]} -eq 0 ] || warn "Not available, skipped: ${missing[*]}"
	[ ${#ok[@]} -eq 0 ] || sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${ok[@]}"
}

# Replace the repo's hardcoded home path with the current user's.
fix_paths() { sed -i "s#${REPO_HOME}#${HOME}#g" "$@"; }

# ---------------------------------------------------------------------------
# Pre-flight
# ---------------------------------------------------------------------------
[ "$(id -u)" -ne 0 ] || die "Run as your normal user, without sudo: ./install_i3wm.sh"
has apt-get || die "This script needs an apt based distro (Ubuntu/Debian)."
. /etc/os-release
[ "${ID:-}" = ubuntu ] || warn "Designed for Ubuntu; detected ${PRETTY_NAME:-unknown}. Continuing."

sudo -v
# Keep the sudo timestamp alive until the script ends.
while true; do sudo -n true; sleep 60; kill -0 "$$" 2>/dev/null || exit; done 2>/dev/null &

# ---------------------------------------------------------------------------
# Packages
# ---------------------------------------------------------------------------
step "Updating system"
sudo apt-get update
[ "$WITH_UPGRADE" -eq 0 ] || sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y

step "Installing base packages"
apt_install \
	i3 suckless-tools rofi feh arandr x11-xserver-utils xbacklight \
	terminator thunar lxappearance pavucontrol flameshot blueman \
	network-manager-gnome network-manager-openvpn libnotify-bin fonts-terminus xfonts-terminus fontconfig \
	openssh-client git wget curl ca-certificates gnupg zsh \
	htop ncdu neofetch unrar geany

step "Installing status bar dependencies (bumblebee-status)"
apt_install python3 python3-pip python3-psutil python3-netifaces python3-dbus python3-requests

if [ ! -d "$I3_DIR/bumblebee-status/.git" ]; then
	mkdir -p "$I3_DIR"
	git clone --depth 1 https://github.com/tobi-wan-kenobi/bumblebee-status.git "$I3_DIR/bumblebee-status"
else
	git -C "$I3_DIR/bumblebee-status" pull --ff-only || warn "Could not update bumblebee-status"
fi

# ---------------------------------------------------------------------------
# Lock screen: i3lock-color + betterlockscreen + xautolock
# ---------------------------------------------------------------------------
step "Installing lock screen (i3lock-color, betterlockscreen, xautolock)"
apt_install xautolock imagemagick scrot bc
if ! i3lock --version 2>&1 | grep -q 'Raymond Li'; then
	apt_install autoconf gcc make pkg-config libpam0g-dev libcairo2-dev libfontconfig1-dev \
		libxcb-composite0-dev libev-dev libx11-xcb-dev libxcb-xkb-dev libxcb-xinerama0-dev \
		libxcb-randr0-dev libxcb-image0-dev libxcb-util0-dev libxcb-xrm-dev libxkbcommon-dev \
		libxkbcommon-x11-dev libjpeg-dev
	tmp="$(mktemp -d)"
	git clone --depth 1 https://github.com/Raymo111/i3lock-color.git "$tmp/i3lock-color"
	(cd "$tmp/i3lock-color" && ./install-i3lock-color.sh)
	rm -rf "$tmp"
fi
if ! has betterlockscreen; then
	tmp="$(mktemp -d)"
	wget -qO "$tmp/install.sh" https://raw.githubusercontent.com/betterlockscreen/betterlockscreen/main/install.sh
	sudo bash "$tmp/install.sh" system
	rm -rf "$tmp"
fi
backup "$HOME/.config/betterlockscreenrc"
install -Dm644 "$REPO_DIR/betterlockscreen/betterlockscreenrc" "$HOME/.config/betterlockscreenrc"

# ---------------------------------------------------------------------------
# Docker (optional)
# ---------------------------------------------------------------------------
if [ "$WITH_DOCKER" -eq 1 ]; then
	step "Installing Docker CE"
	sudo apt-get remove -y docker docker-engine docker.io containerd runc 2>/dev/null || true
	sudo install -m 0755 -d /etc/apt/keyrings
	curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg
	sudo chmod a+r /etc/apt/keyrings/docker.gpg
	echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
		| sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
	sudo apt-get update
	apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
	sudo usermod -aG docker "$USER"

	step "Installing dockly"
	apt_install npm
	sudo npm install -g dockly || warn "dockly install failed"
fi

# ---------------------------------------------------------------------------
# Themes (optional)
# ---------------------------------------------------------------------------
if [ "$WITH_THEMES" -eq 1 ]; then
	step "Installing Flat Remix themes and icons"
	apt_install software-properties-common
	sudo add-apt-repository -y ppa:daniruiz/flat-remix && sudo apt-get update \
		&& apt_install flat-remix flat-remix-gtk \
		|| warn "Flat Remix PPA not available for this release"
fi

# ---------------------------------------------------------------------------
# Dotfiles
# ---------------------------------------------------------------------------
step "Copying wallpapers"
mkdir -p "$HOME/Pictures"
cp "$REPO_DIR"/images/* "$HOME/Pictures/"

step "Copying fonts"
mkdir -p "$HOME/.local/share/fonts"
cp "$REPO_DIR"/fonts/* "$HOME/.local/share/fonts/"
fc-cache -f >/dev/null

step "Copying rofi theme"
install -Dm644 "$REPO_DIR/rofi/Adapta.rasi" "$HOME/.config/rofi/themes/Adapta.rasi"

step "Copying i3 config and scripts"
mkdir -p "$I3_DIR"
backup "$I3_DIR/config"
backup "$I3_DIR/scripts"
install -m644 "$REPO_DIR/configFile/config" "$I3_DIR/config"
mkdir -p "$I3_DIR/scripts"
install -m755 "$REPO_DIR"/configFile/scripts/*.sh "$I3_DIR/scripts/"
fix_paths "$I3_DIR/config" "$I3_DIR"/scripts/*.sh

# nm-applet shows "Disconnected / Network" every time Docker removes one of its
# bridges; net-notify.sh (started by the i3 config) shows these instead, with
# the interface name and "Docker" when it is one of Docker's.
gsettings set org.gnome.nm-applet disable-disconnected-notifications true \
	|| warn "Could not turn off nm-applet disconnect notifications (no D-Bus session?)"

# ---------------------------------------------------------------------------
# Logitech keys with Solaar (optional)
# ---------------------------------------------------------------------------
# The MX Keys "Screen Capture" key sends Super+Shift+4 (macOS shortcut), which
# i3 uses to move the window to workspace 4. Solaar diverts that key and the
# "Calculator" key and runs the rules in ~/.config/solaar/rules.yaml.
# Ubuntu 20.04's solaar (1.0.1) has no rules, so it comes from the official PPA;
# python3-evdev is needed by its rules engine and the PPA package may miss it.
if [ "$WITH_SOLAAR" -eq 1 ]; then
	step "Installing Solaar (Logitech screenshot and calculator keys)"
	apt_install software-properties-common gnome-calculator
	sudo add-apt-repository -y ppa:solaar-unifying/stable && sudo apt-get update \
		|| warn "Solaar PPA not available; using the distro package (no rules on 20.04)"
	apt_install solaar python3-evdev

	backup "$HOME/.config/solaar/rules.yaml"
	install -Dm644 "$REPO_DIR/solaar/rules.yaml" "$HOME/.config/solaar/rules.yaml"
	echo "    Replug the Logitech receiver (or reboot) so the udev permissions apply."
else
	sed -i '/solaar-start.sh/d' "$I3_DIR/config"
fi

# ---------------------------------------------------------------------------
# Monitors: autorandr + dock/KVM recovery (optional)
# ---------------------------------------------------------------------------
if [ "$WITH_MONITORS" -eq 1 ]; then
	step "Installing autorandr profiles and dock/KVM recovery"
	apt_install autorandr usbutils libnotify-bin

	backup "$HOME/.config/autorandr"
	mkdir -p "$HOME/.config/autorandr"
	cp -r "$REPO_DIR"/autorandr/* "$HOME/.config/autorandr/"

	# autorandr's own udev hook re-applies a layout on every DRM event. On an
	# MST dock behind a KVM those modesets land while the kernel is still
	# enumerating the MST tree and leave the monitors undetected until the
	# laptop is reseated. dock-kvm-watch.sh applies the layout once the tree
	# has settled, so the hook is masked rather than tuned.
	sudo rm -f /etc/systemd/system/autorandr.service.d/override.conf
	sudo systemctl mask autorandr.service
	sudo systemctl daemon-reload

	# The recovery script runs as root without a password, so it must live in a
	# root-owned path: a NOPASSWD rule on a file the user can edit is root access.
	sudo install -o root -g root -m755 "$I3_DIR/scripts/dock-kvm-recover.sh" "$RECOVER_BIN"
	rm -f "$I3_DIR/scripts/dock-kvm-recover.sh"

	tmp="$(mktemp)"
	printf '# Passwordless dock video recovery after a KVM switch (installed by Dotfile-i3wm)\n%s ALL=(root) NOPASSWD: %s\n' \
		"$USER" "$RECOVER_BIN" >"$tmp"
	if sudo visudo -cf "$tmp" >/dev/null; then
		sudo install -o root -g root -m440 "$tmp" /etc/sudoers.d/dock-kvm-recover
	else
		warn "Generated sudoers rule is invalid; skipped"
	fi
	rm -f "$tmp"
else
	# Without the monitor tooling, drop the lines that would call it.
	sed -i -E '/dock-kvm-(watch|recover)\.sh|autorandr-apply\.sh/s/^/#/' "$I3_DIR/config"
fi

step "Caching lock screen image"
betterlockscreen -u "$HOME/Pictures/wallpaper1.jpg" --fx blur || warn "betterlockscreen cache failed"

# ---------------------------------------------------------------------------
# Shell: zsh + oh-my-zsh + powerlevel10k + plugins + colorls (optional)
# ---------------------------------------------------------------------------
# Clone a git repo, or update it if it is already there.
clone_or_pull() {
	if [ -d "$2/.git" ]; then
		git -C "$2" pull --ff-only -q || warn "Could not update $2"
	else
		git clone --depth 1 "$1" "$2"
	fi
}

if [ "$WITH_ZSH" -eq 1 ]; then
	step "Installing oh-my-zsh"
	apt_install zsh ruby-full build-essential
	ZSH_DIR="$HOME/.oh-my-zsh"
	ZSH_CUSTOM="$ZSH_DIR/custom"
	if [ ! -d "$ZSH_DIR" ]; then
		tmp="$(mktemp)"
		curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh -o "$tmp"
		# Unattended: do not start zsh, do not chsh (done below), keep ~/.zshrc.
		RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh "$tmp" --unattended
		rm -f "$tmp"
	fi

	step "Installing powerlevel10k and zsh plugins"
	clone_or_pull https://github.com/romkatv/powerlevel10k.git "$ZSH_CUSTOM/themes/powerlevel10k"
	clone_or_pull https://github.com/zsh-users/zsh-autosuggestions "$ZSH_CUSTOM/plugins/zsh-autosuggestions"
	clone_or_pull https://github.com/zsh-users/zsh-syntax-highlighting "$ZSH_CUSTOM/plugins/zsh-syntax-highlighting"

	step "Installing MesloLGS NF (Nerd Font recommended by powerlevel10k)"
	FONT_DIR="$HOME/.local/share/fonts/MesloLGS-NF"
	mkdir -p "$FONT_DIR"
	for style in Regular Bold Italic "Bold Italic"; do
		f="MesloLGS NF $style.ttf"
		[ -f "$FONT_DIR/$f" ] || wget -qO "$FONT_DIR/$f" \
			"https://github.com/romkatv/powerlevel10k-media/raw/master/${f// /%20}" \
			|| warn "Could not download $f"
	done
	fc-cache -f >/dev/null

	step "Installing colorls"
	has colorls || sudo gem install colorls || warn "colorls install failed"

	step "Copying .zshrc"
	backup "$HOME/.zshrc"
	install -m644 "$REPO_DIR/zsh/.zshrc" "$HOME/.zshrc"

	if [ "$(getent passwd "$USER" | cut -d: -f7)" != "$(command -v zsh)" ]; then
		step "Changing login shell to zsh"
		sudo chsh --shell "$(command -v zsh)" "$USER"
	fi
fi

# ---------------------------------------------------------------------------
step "Done"
echo "Choose 'i3' on the login screen. Backups were saved with suffix .bak-$STAMP."
[ "$WITH_MONITORS" -eq 0 ] || echo "Review monitor names in $I3_DIR/config and the autorandr profiles: they come from the author's machine."
case "$REBOOT" in
	yes) sudo reboot ;;
	ask) read -r -p "Reboot now? [y/N] " ans || ans=n; [[ "$ans" =~ ^[yYsS]$ ]] && sudo reboot || true ;;
esac
