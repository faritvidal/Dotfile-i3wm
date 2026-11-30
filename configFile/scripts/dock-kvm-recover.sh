#!/bin/sh
# After a KVM switch, ThinkPad Dock USB usually stays up but DP/MST does not
# retrain (HPD never fires). USB reset + DRM detect are best-effort only.
# If monitors stay gone, briefly lift/reseat the laptop on the dock — that is
# what dmesg shows as: undocked/docked "hotplug port replicator".
#
# Installed root-owned at /usr/local/sbin (sudoers NOPASSWD must not point at a user-writable file):
#   jokerlight ALL=(root) NOPASSWD: .../dock-kvm-recover.sh

export DISPLAY="${DISPLAY:-:0}"
if [ -z "${XAUTHORITY:-}" ]; then
	if [ -f "${HOME}/.Xauthority" ]; then
		export XAUTHORITY="${HOME}/.Xauthority"
	elif [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -f "${XDG_RUNTIME_DIR}/gdm/Xauthority" ]; then
		export XAUTHORITY="${XDG_RUNTIME_DIR}/gdm/Xauthority"
	elif [ -f "/run/user/$(id -u)/gdm/Xauthority" ]; then
		export XAUTHORITY="/run/user/$(id -u)/gdm/Xauthority"
	fi
fi

log() { echo "dock-kvm-recover: $*" >&2; }

notify() {
	user="${SUDO_USER:-$USER}"
	if [ "$(id -u)" -eq 0 ] && [ -n "$user" ] && [ "$user" != root ]; then
		uid=$(id -u "$user")
		runuser -u "$user" -- env DISPLAY="$DISPLAY" \
			XAUTHORITY="${XAUTHORITY:-/run/user/${uid}/gdm/Xauthority}" \
			DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${uid}/bus" \
			notify-send -u critical "Dock / KVM" "$1" 2>/dev/null || true
	else
		notify-send -u critical "Dock / KVM" "$1" 2>/dev/null || true
	fi
}

external_connected() {
	DISPLAY="$DISPLAY" XAUTHORITY="$XAUTHORITY" xrandr --query 2>/dev/null \
		| grep ' connected' | grep -vcE '^eDP-|^LVDS-|^DSI-' || true
}

force_drm_detect() {
	for status in /sys/class/drm/card*-DP-*/status /sys/class/drm/card*-HDMI-*/status; do
		[ -e "$status" ] || continue
		printf 'detect\n' >"$status" 2>/dev/null || true
	done
}

# Stronger than "detect": force the connector off first so the kernel drops the
# cached link state, then re-probe. The eDP panel is never matched by the globs.
hard_drm_detect() {
	for status in /sys/class/drm/card*-DP-*/status /sys/class/drm/card*-HDMI-*/status; do
		[ -e "$status" ] || continue
		printf 'off\n' >"$status" 2>/dev/null || true
	done
	sleep 1
	force_drm_detect
	sleep 2
}

as_user() {
	user="${SUDO_USER:-$USER}"
	if [ "$(id -u)" -eq 0 ] && [ -n "$user" ] && [ "$user" != root ]; then
		home=$(getent passwd "$user" | cut -d: -f6)
		uid=$(id -u "$user")
		runuser -u "$user" -- env DISPLAY="$DISPLAY" \
			XAUTHORITY="${XAUTHORITY:-/run/user/${uid}/gdm/Xauthority}" \
			HOME="$home" "$@"
	else
		"$@"
	fi
}

watcher_stop() {
	WATCH_LOCK="/run/user/$(id -u "${SUDO_USER:-$USER}")/dock-kvm-watch.lock"
	WATCH_PID=$(cat "$WATCH_LOCK/pid" 2>/dev/null || echo)
	[ -n "$WATCH_PID" ] && kill "$WATCH_PID" 2>/dev/null
	sleep 1
}

watcher_start() {
	[ -n "${WATCH_PID:-}" ] || return 0
	as_user setsid /home/jokerlight/.config/i3/scripts/dock-kvm-watch.sh \
		>/dev/null 2>&1 &
}

# Does the AUX channel answer at all? If DPCD reads work the sink is reachable
# and only detection is broken; if they fail the dock is presenting nothing.
report_dpcd() {
	found=0
	for dpcd in /sys/kernel/debug/dri/*/*"$1"/i915_dpcd; do
		[ -e "$dpcd" ] || continue
		found=1
		out=$(dd if="$dpcd" bs=48 count=1 2>/dev/null | tr -d '\0')
		if [ -z "$out" ]; then
			log "  dpcd $1: vacio (AUX sin respuesta)"
		else
			log "  dpcd $1: $out"
		fi
	done
	[ "$found" -eq 1 ] || log "  dpcd $1: no expuesto en debugfs"
}

# The kernel publishes the mode list it derived for the connector. Empty here
# means no EDID and no fallback modes, so xrandr cannot request a modeset and
# link training never runs.
report_modes() {
	modes=$(tr '\n' ' ' <"/sys/class/drm/card0-${1}/modes" 2>/dev/null)
	log "  modos kernel $1: ${modes:-(ninguno)}"
	log "  edid $1: $(wc -c <"/sys/class/drm/card0-${1}/edid" 2>/dev/null) bytes"
}

# Drive the port even though detect says nothing is there: forcing the connector
# on and asking for a modeset makes i915 run DP link training, which can wake an
# MST hub that never re-asserted HPD after a KVM switch.
dp_connector_count() {
	set -- /sys/class/drm/card0-DP-*
	echo $#
}

force_link_train() {
	port="$1"
	log "forzando enlace en $port"
	report_dpcd "$port"
	printf 'on\n' >"/sys/class/drm/card0-${port}/status" 2>/dev/null || true
	sleep 2
	report_modes "$port"
	mode=$(as_user /usr/bin/xrandr --query 2>/dev/null |
		awk -v p="$port" '$1==p {f=1; next} f && /^ / {print $1; exit}')
	log "  modo que ofrece X: ${mode:-(ninguno)}"
	if [ -n "$mode" ]; then
		as_user /usr/bin/xrandr --output "$port" --mode "$mode" >/dev/null 2>&1 &&
			log "  modeset aceptado" || log "  modeset rechazado"
	fi
	sleep 3
	log "  tras modeset: $(cat "/sys/class/drm/card0-${port}/status" 2>/dev/null)"
	report_dpcd "$port"
	log "  conectores DP en sysfs: $(dp_connector_count)"
	as_user /usr/bin/xrandr --output "$port" --off >/dev/null 2>&1 || true
	printf 'detect\n' >"/sys/class/drm/card0-${port}/status" 2>/dev/null || true
	sleep 1
}

# i915 gates DP detection on the HPD pin, so a dock that never re-asserts HPD
# stays invisible even though AUX still answers. Forcing the connector on
# bypasses that gate: the kernel reads the EDID and drives the port.
if [ "${1:-}" = "--force-on" ]; then
	[ "$(id -u)" -eq 0 ] || exec sudo -n "$0" --force-on
	port="${2:-DP-2}"
	printf 'on\n' >"/sys/class/drm/card0-${port}/status" 2>/dev/null || true
	sleep 2
	log "edid leido en $port:"
	od -An -tx1 -v "/sys/class/drm/card0-${port}/edid" 2>/dev/null | tr -d ' \n'
	echo
	report_modes "$port"
	log "debugfs de $port: $(find /sys/kernel/debug/dri/*/"$port" -maxdepth 1 -type f 2>/dev/null | xargs -r -n1 basename | tr '\n' ' ')"
	exit 0
fi

# Force every dead port on just long enough to see whether a sink answers on
# AUX, and keep forced only the ones that returned an EDID. Exit 0 means at
# least one output was recovered; the port names go to stdout for the caller.
if [ "${1:-}" = "--auto-force" ]; then
	[ "$(id -u)" -eq 0 ] || exec sudo -n "$0" --auto-force
	recovered=""
	for f in /sys/class/drm/card0-DP-[0-9]/status /sys/class/drm/card0-HDMI-A-[0-9]/status; do
		[ -e "$f" ] || continue
		name=$(basename "${f%/status}")
		[ "$(cat "$f")" = connected ] && continue
		printf 'on\n' >"$f" 2>/dev/null || true
		sleep 1
		bytes=$(wc -c <"/sys/class/drm/${name}/edid" 2>/dev/null || echo 0)
		if [ "${bytes:-0}" -gt 0 ]; then
			recovered="$recovered ${name#card0-}"
		else
			printf 'detect\n' >"$f" 2>/dev/null || true
		fi
	done
	if [ -n "$recovered" ]; then
		log "recuperados por forzado:$recovered"
		echo "$recovered"
		exit 0
	fi
	exit 1
fi

# Drop every force so real hotplug detection works again.
if [ "${1:-}" = "--unforce" ]; then
	[ "$(id -u)" -eq 0 ] || exec sudo -n "$0" --unforce
	force_drm_detect
	exit 0
fi

# Kernel side of the story: what did i915 see on the DP port and the dock.
if [ "${1:-}" = "--logs" ]; then
	[ "$(id -u)" -eq 0 ] || exec sudo -n "$0" --logs "$2"
	n="${2:-60}"
	dmesg -T 2>/dev/null | grep -Ei 'i915|drm|mst|dock|replicator|hotplug|hpd|dp_aux|link train' |
		tail -n "$n"
	exit 0
fi

# Watch the kernel while the KVM is switched, with DP/KMS debug turned on so
# HPD pulses and link training attempts become visible. Debug is restored after.
if [ "${1:-}" = "--capture" ]; then
	[ "$(id -u)" -eq 0 ] || exec sudo -n "$0" --capture "$2" "$3"
	secs="${2:-60}"
	out="${3:-/tmp/dock-kvm-capture.txt}"
	dbg="/sys/module/drm/parameters/debug"
	old=$(cat "$dbg" 2>/dev/null || echo 0)
	# DP category only: HPD pulses, AUX and MST sideband. The KMS and CORE
	# categories add tens of thousands of per-frame lines and drown it out.
	printf '0x100\n' >"$dbg" 2>/dev/null || true
	log "capturando ${secs}s en $out (debug drm: $old -> $(cat "$dbg" 2>/dev/null))"
	: >"$out"
	# -W follows only new messages; -w would dump the whole ring buffer first.
	dmesg -T -W >>"$out" 2>/dev/null &
	dmesg_pid=$!
	sleep "$secs"
	kill "$dmesg_pid" 2>/dev/null
	printf '%s\n' "$old" >"$dbg" 2>/dev/null || true
	log "debug drm restaurado a $(cat "$dbg" 2>/dev/null)"
	chown "${SUDO_USER:-root}" "$out" 2>/dev/null || true
	chmod 644 "$out"
	log "captura terminada ($(wc -l <"$out") lineas)"
	exit 0
fi

# Diagnostics only: no autorandr, no notifications.
if [ "${1:-}" = "--probe" ]; then
	[ "$(id -u)" -eq 0 ] || exec sudo -n "$0" --probe
	for f in /sys/class/drm/card*-*/status; do
		log "before: $(basename "${f%/status}") $(cat "$f")"
	done
	hard_drm_detect
	for f in /sys/class/drm/card*-*/status; do
		log "after: $(basename "${f%/status}") $(cat "$f")"
	done
	exit 0
fi

# Deeper diagnostics: force link training on the dock's DP port. The watcher is
# paused so it does not chase the temporary forced-on state.
if [ "${1:-}" = "--deep" ]; then
	[ "$(id -u)" -eq 0 ] || exec sudo -n "$0" --deep
	watcher_stop
	log "debugfs dri: $(find /sys/kernel/debug/dri -maxdepth 2 -name 'DP-*' -o -maxdepth 2 -name 'i915_dpcd' 2>/dev/null | tr '\n' ' ')"
	for f in /sys/class/drm/card0-DP-[0-9]/status; do
		[ -e "$f" ] || continue
		port=$(basename "${f%/status}" | sed 's/^card0-//')
		[ "$(cat "$f")" = connected ] && continue
		force_link_train "$port"
	done
	log "estado final:"
	for f in /sys/class/drm/card*-*/status; do
		log "  $(basename "${f%/status}") $(cat "$f")"
	done
	watcher_start
	exit 0
fi

reset_dock_usb() {
	command -v usbreset >/dev/null 2>&1 || return 0
	lsusb 2>/dev/null | awk '/17ef:101[12]/ {
		bus=$2; dev=$4; gsub(/:/,"",dev);
		printf "%s/%s\n", bus, dev
	}' | while read -r id; do
		usbreset "$id" 2>/dev/null || true
	done
}

apply_autorandr() {
	user="${SUDO_USER:-}"
	if [ -z "$user" ] && [ -n "${PKEXEC_UID:-}" ]; then
		user=$(getent passwd "$PKEXEC_UID" | cut -d: -f1)
	fi
	if [ "$(id -u)" -eq 0 ] && [ -n "$user" ] && [ "$user" != root ]; then
		home=$(getent passwd "$user" | cut -d: -f6)
		uid=$(id -u "$user")
		auth="${XAUTHORITY:-/run/user/${uid}/gdm/Xauthority}"
		runuser -u "$user" -- env DISPLAY="$DISPLAY" XAUTHORITY="$auth" HOME="$home" \
			/usr/bin/autorandr --change --default mobile --force 2>/dev/null || true
	else
		/usr/bin/autorandr --change --default mobile --force 2>/dev/null || true
	fi
}

# Prepare clean laptop-only state (same as your manual "autorandr mobile").
prep_mobile() {
	user="${SUDO_USER:-$USER}"
	if [ "$(id -u)" -eq 0 ] && [ -n "$user" ] && [ "$user" != root ]; then
		home=$(getent passwd "$user" | cut -d: -f6)
		uid=$(id -u "$user")
		auth="${XAUTHORITY:-/run/user/${uid}/gdm/Xauthority}"
		runuser -u "$user" -- env DISPLAY="$DISPLAY" XAUTHORITY="$auth" HOME="$home" \
			/usr/bin/autorandr --load mobile --force 2>/dev/null || true
	else
		/usr/bin/autorandr --load mobile --force 2>/dev/null || true
	fi
}

if [ "$(id -u)" -ne 0 ]; then
	ext=$(external_connected)
	if [ "${ext:-0}" -gt 0 ]; then
		apply_autorandr
		exit 0
	fi
	if sudo -n "$0" "$@" 2>/dev/null; then
		exit $?
	fi
	if [ -t 0 ]; then
		exec sudo "$0" "$@"
	fi
	log "need root"; exit 1
fi

# Step 1: clear stuck layout (your known-good first step).
prep_mobile
force_drm_detect
reset_dock_usb
sleep 2
force_drm_detect

i=0
while [ "$i" -lt 8 ]; do
	ext=$(external_connected)
	log "connected externals=${ext:-0} (try $i)"
	if [ "${ext:-0}" -gt 0 ]; then
		apply_autorandr
		sleep 1
		apply_autorandr
		notify "Monitores recuperados."
		log "done"
		exit 0
	fi
	force_drm_detect
	sleep 1
	i=$((i + 1))
done

# Forcing the ports on satisfies the EDID read over AUX, but on this MST dock
# the stream never reaches the monitors, so it would only report a false
# recovery. Use --auto-force explicitly if you want that state for diagnostics.
notify "Sin señal DP. Levanta y vuelve a asentar el laptop en el dock (1s), luego espera o pulsa Mod4+P → a."
log "done (externals=0) — reseat dock needed"
exit 2
