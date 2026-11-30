#!/bin/sh
# Apply autorandr with KVM/dock debounce.
# KVM switches often drop/restore MST outputs before EDID is stable; a single
# --change can stick on "mobile". Retries + a soft off→on cycle recover without
# unplugging the dock.
export DISPLAY="${DISPLAY:-:0}"
if [ -z "$XAUTHORITY" ]; then
	if [ -f "${HOME}/.Xauthority" ]; then
		export XAUTHORITY="${HOME}/.Xauthority"
	elif [ -n "${XDG_RUNTIME_DIR}" ] && [ -f "${XDG_RUNTIME_DIR}/gdm/Xauthority" ]; then
		export XAUTHORITY="${XDG_RUNTIME_DIR}/gdm/Xauthority"
	else
		uid="$(id -u)"
		if [ -f "/run/user/${uid}/gdm/Xauthority" ]; then
			export XAUTHORITY="/run/user/${uid}/gdm/Xauthority"
		fi
	fi
fi

AUTORANDR=/usr/bin/autorandr
XRANDR=/usr/bin/xrandr
XSET=/usr/bin/xset

# Fallback when no saved profile matches the detected EDIDs. "horizontal" is
# autorandr's virtual profile that stacks every connected output left to right,
# which is what mutter does by default under GNOME. With only the panel present
# it resolves to eDP alone, so it also covers the undocked case. Using "mobile"
# here left monitors dark whenever the MST tree enumerated differently.
FALLBACK=horizontal

# betterlockscreen --off N leaves DPMS Standby=N; keep idle blanking sane.
$XSET dpms 600 600 600 >/dev/null 2>&1 || true
$XSET dpms force on >/dev/null 2>&1 || true

has_docked_profile() {
	$AUTORANDR --detected 2>/dev/null | grep -qE '^(docked|laptop)$'
}

current_is_docked() {
	$AUTORANDR --current 2>/dev/null | grep -qE '^(docked|laptop)$'
}

apply_change() {
	$AUTORANDR --change --default "$FALLBACK" "$@"
}

# Soft reset: same idea as "autorandr mobile" then replug, without unplugging.
cycle_dock() {
	$AUTORANDR --load mobile --force >/dev/null 2>&1 || true
	sleep 2
	$XSET dpms force on >/dev/null 2>&1 || true
	$XRANDR --auto >/dev/null 2>&1 || true
	sleep 1
	apply_change --force
}

apply_change

(
	for wait in 2 4 7 12; do
		sleep "$wait"
		$XSET dpms force on >/dev/null 2>&1 || true

		if has_docked_profile; then
			if current_is_docked; then
				apply_change --force
			else
				# Externals visible but layout still laptop-only → hard cycle.
				cycle_dock
			fi
		else
			apply_change --force
		fi
	done
) &
