#!/bin/sh
# Manual "fix the monitors" pass, bound to the i3 restart shortcut. It does what
# the watcher would do on its own, but unconditionally and in a known order, for
# the cases where the automatic path never ran or ended up in a stale state.
#
# Order matters: drop any held HPD force first, so the kernel can re-probe from
# scratch and enumerate MST properly, and only fall back to forcing when the
# dock is present but nothing shows up.

APPLY="/home/jokerlight/.config/i3/scripts/autorandr-apply.sh"
RECOVER="/home/jokerlight/.config/i3/scripts/dock-kvm-recover.sh"
WATCH="/home/jokerlight/.config/i3/scripts/dock-kvm-watch.sh"
LOCKDIR="${XDG_RUNTIME_DIR:-/tmp}/dock-kvm-watch.lock"
LOG="${XDG_RUNTIME_DIR:-/tmp}/dock-kvm-watch.log"

export DISPLAY="${DISPLAY:-:0}"
if [ -z "${XAUTHORITY:-}" ]; then
	if [ -f "${HOME}/.Xauthority" ]; then
		export XAUTHORITY="${HOME}/.Xauthority"
	elif [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -f "${XDG_RUNTIME_DIR}/gdm/Xauthority" ]; then
		export XAUTHORITY="${XDG_RUNTIME_DIR}/gdm/Xauthority"
	fi
fi

log() { echo "$(date '+%F %T') refresh: $*" >>"$LOG"; }

externals() {
	n=0
	for status in /sys/class/drm/card*-*/status; do
		[ -e "$status" ] || continue
		name=${status%/status}
		name=${name##*/}
		case "$name" in
		*-eDP-* | *-LVDS-* | *-DSI-*) continue ;;
		esac
		[ "$(cat "$status" 2>/dev/null)" = connected ] && n=$((n + 1))
	done
	echo "$n"
}

dock_present() {
	lsusb 2>/dev/null | grep -q '17ef:101[12]'
}

notify-send -t 3000 "Monitores" "Reconfigurando..." 2>/dev/null || true

# The watcher is restarted at the end with clean internal state; stopping it
# first keeps it from reacting to the intermediate states below.
pid=$(cat "$LOCKDIR/pid" 2>/dev/null || echo)
[ -n "$pid" ] && kill "$pid" 2>/dev/null
sleep 1

sudo -n "$RECOVER" --unforce >/dev/null 2>&1 || true
sleep 2

# Forcing the connector is deliberately not used here: it satisfies the EDID
# read but the stream never reaches the monitor through this MST dock, so it
# only creates a phantom output. Set to 1 only for diagnostics.
FORCE_HPD_FALLBACK=0

ext=$(externals)
if [ "$ext" -eq 0 ] && dock_present && [ "$FORCE_HPD_FALLBACK" -eq 1 ]; then
	log "sin salidas con dock presente, forzando HPD"
	sudo -n "$RECOVER" --auto-force >/dev/null 2>&1 && sleep 2
	ext=$(externals)
fi

if [ "$ext" -gt 0 ]; then
	log "aplicando perfil con $ext salidas"
	"$APPLY" >/dev/null 2>&1
else
	log "sin salidas externas, volviendo a mobile"
	/usr/bin/autorandr --load mobile --force >/dev/null 2>&1 || true
	if dock_present; then
		notify-send -u critical "Monitores" \
			"Dock presente pero sin señal DP. Levanta y vuelve a asentar el laptop en el dock." 2>/dev/null || true
	fi
fi
/usr/bin/xset dpms force on >/dev/null 2>&1 || true

# Start a fresh watcher here rather than relying on the i3 restart, so the
# shortcut still leaves a working watcher if the restart never happens.
setsid "$WATCH" >/dev/null 2>&1 &
