#!/bin/sh
# Display hotplug handler for i3, modelled on what mutter does under GNOME:
# listen to DRM udev events, re-evaluate the connectors, apply a layout. i3 has
# no display-configuration component of its own, so this provides that layer.
#
# A slow poll is kept as a safety net: a KVM switch can restore video without
# emitting any hotplug event, and a resume can be missed entirely.

APPLY="/home/jokerlight/.config/i3/scripts/autorandr-apply.sh"
LOCKDIR="${XDG_RUNTIME_DIR:-/tmp}/dock-kvm-watch.lock"
LOG="${XDG_RUNTIME_DIR:-/tmp}/dock-kvm-watch.log"
POLL=10
SETTLE=2
# Above this gap between ticks the machine was suspended, so re-apply blindly.
RESUME_GAP=$((POLL * 3))

RECOVER="/usr/local/sbin/dock-kvm-recover.sh"
FORCED_FLAG=""
# Forcing a dead connector on makes the kernel read the EDID over AUX and X
# believe a monitor is there, but on this dock the stream never reaches the
# panel: MST routing needs the real HPD path, so forcing only produces a
# phantom output that steals workspaces. Kept for diagnostics, off by default.
FORCE_HPD_FALLBACK=0
# Forcing a port costs one AUX read, but do not retry it on every tick.
FORCE_RETRY=30
last_force=0
# How long video must stay missing before forcing, so a dock being reseated has
# time to enumerate its MST tree on its own.
FORCE_HOLDOFF=20
zero_since=0

log() { echo "$(date '+%F %T') $*" >>"$LOG"; }

kill_tree() {
	for child in $(pgrep -P "$1" 2>/dev/null); do
		kill_tree "$child"
	done
	kill "$1" 2>/dev/null || true
}

# A TERM/INT trap must exit explicitly, otherwise sh resumes the loop and the
# watcher becomes unkillable without SIGKILL. Producers are killed by tree
# because `udevadm monitor` is a grandchild behind a pipe.
cleanup() {
	for child in $(pgrep -P $$ 2>/dev/null); do
		kill_tree "$child"
	done
	rm -rf "$LOCKDIR"
}

claim_lock() {
	echo $$ >"$LOCKDIR/pid"
	trap 'cleanup' EXIT
	trap 'cleanup; exit 0' INT TERM HUP
}

if mkdir "$LOCKDIR" 2>/dev/null; then
	claim_lock
else
	old=$(cat "$LOCKDIR/pid" 2>/dev/null || echo)
	if [ -n "$old" ] && kill -0 "$old" 2>/dev/null; then
		exit 0
	fi
	rm -rf "$LOCKDIR"
	mkdir "$LOCKDIR" 2>/dev/null || exit 0
	claim_lock
fi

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

# Read cached kernel connector state. `xrandr --query` re-probes DP/MST EDIDs and
# grabs the X server for ~1s, which stutters video/audio when polled in a loop.
externals_list() {
	for status in /sys/class/drm/card*-*/status; do
		[ -e "$status" ] || continue
		name=${status%/status}
		name=${name##*/}
		case "$name" in
		*-eDP-* | *-LVDS-* | *-DSI-*) continue ;;
		esac
		[ "$(cat "$status" 2>/dev/null)" = connected ] && printf '%s ' "${name#card0-}"
	done
}

external_connected() {
	set -- $(externals_list)
	echo $#
}

# X keeps the dead outputs enabled after a KVM switch, so workspaces stay on
# monitors that no longer exist until the layout is forced back to eDP only.
apply_mobile() {
	/usr/bin/autorandr --load mobile --force >/dev/null 2>&1 || true
	/usr/bin/xset dpms force on >/dev/null 2>&1 || true
}

dock_present() {
	lsusb 2>/dev/null | grep -q '17ef:101[12]'
}

# i915 refuses to probe a DP port whose HPD pin is low, which is exactly the
# state the KVM leaves behind: the monitor still answers on AUX but the kernel
# never looks. Forcing the connector on bypasses that gate and recovers video
# without reseating the dock. MST cannot be enumerated this way, so only the
# hub's first monitor comes back.
try_force() {
	[ "$FORCE_HPD_FALLBACK" -eq 1 ] || return 1
	now=$(date +%s)
	[ $((now - last_force)) -lt "$FORCE_RETRY" ] && return 1
	last_force=$now
	dock_present || return 1

	ports=$(sudo -n "$RECOVER" --auto-force 2>/dev/null) || return 1
	FORCED_FLAG="$ports"
	log "forzado tras HPD ausente:$ports"
	return 0
}

unforce() {
	[ -n "$FORCED_FLAG" ] || return 0
	log "liberando forzado ($FORCED_FLAG): $1"
	FORCED_FLAG=""
	sudo -n "$RECOVER" --unforce >/dev/null 2>&1 || true
}

# Any connector other than the ones we forced means real hotplug is working
# again, typically because the dock was reseated. Our SST force would then keep
# the MST tree from being configured, so it has to go.
real_hotplug_count() {
	n=0
	for name in $1; do
		case " $FORCED_FLAG " in
		*" $name "*) ;;
		*) n=$((n + 1)) ;;
		esac
	done
	echo "$n"
}

# $1: "force" re-applies without a transition (used after resume).
evaluate() {
	mode="${1:-}"
	list=$(externals_list)
	set -- $list
	ext=$#

	if [ "$mode" = force ]; then
		log "force (externals=$ext)"
		if [ "$ext" -gt 0 ]; then
			if [ "$KVM_AWAY" -eq 1 ]; then
				kvm_back
				kvm_return_cycle
			fi
			"$APPLY" >/dev/null 2>&1
		elif dock_present; then
			kvm_away
		else
			apply_mobile
		fi
		was_ext=0
		[ "$ext" -gt 0 ] && was_ext=1
		return 0
	fi

	if [ -n "$FORCED_FLAG" ]; then
		# A held force keeps the connector reading "connected" no matter
		# what, so undocking can only be seen through the dock's USB.
		if ! dock_present; then
			unforce "dock ausente"
		elif [ "$(real_hotplug_count "$list")" -gt 0 ]; then
			unforce "hotplug real recuperado"
			sleep "$SETTLE"
			list=$(externals_list)
			set -- $list
			log "reaplicando con $# salidas reales"
			[ $# -gt 0 ] && "$APPLY" >/dev/null 2>&1
			was_ext=0
			[ $# -gt 0 ] && was_ext=1
			return 0
		fi
		list=$(externals_list)
		set -- $list
		ext=$#
	fi

	# Nothing detected while docked means the HPD line is dead rather than the
	# monitors being absent, and forcing the port can still recover them. Wait
	# out a holdoff first: a dock being reseated needs a few seconds to
	# enumerate its MST tree, and forcing during that window produces a
	# phantom SST output that leaves the real monitors unconfigured.
	if [ "$ext" -eq 0 ] && dock_present; then
		[ "$zero_since" -eq 0 ] && zero_since=$(date +%s)
		if [ $(($(date +%s) - zero_since)) -ge "$FORCE_HOLDOFF" ]; then
			try_force && ext=$(external_connected)
		fi
	else
		zero_since=0
	fi

	# MST ports appear and vanish one by one; let the topology settle so a
	# half-enumerated tree does not trigger the wrong profile.
	if [ "$ext" -gt 0 ] && [ "$was_ext" -eq 0 ]; then
		sleep "$SETTLE"
		ext=$(external_connected)
		if [ "${ext:-0}" -gt 0 ]; then
			if [ "$KVM_AWAY" -eq 1 ]; then
				kvm_back
				kvm_return_cycle
			else
				log "externals appeared ($ext) -> autorandr"
			fi
			"$APPLY" >/dev/null 2>&1
			was_ext=1
		fi
	elif [ "$ext" -eq 0 ] && [ "$was_ext" -eq 1 ]; then
		sleep "$SETTLE"
		ext=$(external_connected)
		if [ "${ext:-0}" -eq 0 ]; then
			if dock_present; then
				kvm_away
			else
				log "externals gone, dock ausente -> mobile"
				kvm_back
				apply_mobile
			fi
			was_ext=0
		fi
	fi
}

# KVM switched to another PC: the dock (USB 17ef:1011/1012) is still here but
# the MST monitors vanished. Turning their outputs off now makes i915 tear down
# MST payloads on a sink that is gone ("Failed to get ACT after 3000ms"), which
# corrupts the MST topology manager; on return it then fails with "Sending link
# address failed with -5" and only a reseat recovers. So leave the layout alone
# and keep DPMS from blanking (which also tears the streams down) until the
# monitors return. Keyboard and mouse go with the KVM, so nobody uses this
# laptop in the meantime.
KVM_AWAY=0
kvm_away() {
	[ "$KVM_AWAY" -eq 1 ] && return 0
	KVM_AWAY=1
	log "externals gone, dock presente -> KVM fuera: sin tocar layout, DPMS off"
	/usr/bin/xset -dpms >/dev/null 2>&1 || true
	workspaces_to_laptop
}

# Same visible result as the old "mobile" (every workspace on the panel) but
# done in i3 only: the X outputs stay enabled, so no MST teardown happens. On
# return the mobile -> docked cycle puts each workspace back on its monitor via
# the "workspace N output ..." assignments in the i3 config.
LAPTOP_OUTPUT=eDP-1
workspaces_to_laptop() {
	cmds=$(i3-msg -t get_workspaces 2>/dev/null | python3 -c '
import json, sys
out = sys.argv[1]
ws = json.load(sys.stdin)
focused = next((w["name"] for w in ws if w["focused"]), None)
cmds = []
for w in ws:
    if w["output"] != out:
        n = w["name"].replace("\"", "\\\"")
        cmds.append("workspace --no-auto-back-and-forth \"%s\"; move workspace to output %s" % (n, out))
if cmds and focused:
    cmds.append("workspace --no-auto-back-and-forth \"%s\"" % focused.replace("\"", "\\\""))
print("; ".join(cmds))
' "$LAPTOP_OUTPUT" 2>/dev/null)
	[ -n "$cmds" ] || return 0
	i3-msg "$cmds" >/dev/null 2>&1 || true
	log "workspaces movidos a $LAPTOP_OUTPUT"
}

kvm_back() {
	[ "$KVM_AWAY" -eq 1 ] || return 0
	KVM_AWAY=0
	log "KVM de vuelta: DPMS on"
	/usr/bin/xset +dpms >/dev/null 2>&1 || true
	/usr/bin/xset dpms 600 600 600 >/dev/null 2>&1 || true
}

# Back from the KVM the kernel rebuilds the MST tree with fresh connectors, but
# X still holds the old layout, so autorandr sees "docked" as already applied
# and never modesets: monitors detected, no picture. Wait until the MST probe
# settles (its AUX NAKs last ~8s), then drop to eDP-only and re-apply, which is
# exactly the manual "autorandr mobile" + docked that recovers it. Doing it now,
# with the sinks present, tears the streams down cleanly (no ACT timeout).
KVM_RETURN_SETTLE=8
kvm_return_cycle() {
	log "KVM de vuelta: esperando ${KVM_RETURN_SETTLE}s y ciclando mobile -> docked"
	sleep "$KVM_RETURN_SETTLE"
	/usr/bin/autorandr --load mobile --force >/dev/null 2>&1 || true
	sleep 2
}

was_ext=0
[ "$(external_connected)" -gt 0 ] && was_ext=1
log "started (pid $$, externals=$(external_connected))"

# Both producers feed one stream: udev events give GNOME-like latency, ticks
# cover the hotplug-less cases. Each writes into the consumer's pipe, so both
# die of SIGPIPE if the consumer ever goes away.
{
	udevadm monitor --udev --subsystem-match=drm 2>/dev/null |
		while IFS= read -r line; do
			case "$line" in
			*change*drm*) echo event ;;
			esac
		done &

	while true; do
		sleep "$POLL"
		echo tick
	done
} | {
	last=$(date +%s)
	while IFS= read -r msg; do
		now=$(date +%s)
		if [ "$msg" = tick ] && [ $((now - last)) -gt "$RESUME_GAP" ]; then
			evaluate force
		else
			evaluate
		fi
		last=$now
	done
} &

# Blocking on the pipeline in the foreground would defer the TERM trap until the
# pipeline ended, i.e. never, leaving a watcher that only SIGKILL can stop.
# `wait` is interruptible, so signals are handled promptly.
wait $!
