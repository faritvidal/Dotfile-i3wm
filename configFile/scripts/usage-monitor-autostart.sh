#!/bin/sh
# i3 does not process XDG autostart entries. Run Usage Monitor for Claude only
# when its "Start with system" option is on (the app manages this file).
f="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/usage-monitor-for-claude.desktop"
[ -f "$f" ] || exit 0
grep -qi '^Hidden=true' "$f" && exit 0
cmd=$(sed -n 's/^Exec=//p' "$f" | head -n 1)
[ -n "$cmd" ] || exit 0
eval "exec $cmd"
