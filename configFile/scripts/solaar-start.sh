#!/usr/bin/env bash
# Starts Solaar hidden, with the Logitech MX Keys "Screen Capture" and
# "Calculator" keys diverted, so the rules in ~/.config/solaar/rules.yaml
# run flameshot and the calculator.
#
# Why: on start Solaar re-applies ~/.config/solaar/config.yaml to the
# keyboard. If a key is saved there as 0 (Regular) the diversion is undone,
# and the Screen Capture key goes back to sending Super+Shift+4 (macOS
# screenshot shortcut), which i3 uses to move the window to workspace 4.
#
# Key ids (Solaar "divert-keys"): 10 = Calculator, 266 = Screen Capture.
# Values: 0 = Regular, 1 = Diverted.

set -u

CONF="$HOME/.config/solaar/config.yaml"
KEYS="10 266"

command -v solaar >/dev/null 2>&1 || exit 0

# Mark the keys as diverted on every "divert-keys:" line (one per device).
divert_keys() {
	local k
	for k in $KEYS; do
		sed -i -E "/divert-keys:/ s/([{ ])${k}: 0([,}])/\1${k}: 1\2/" "$CONF"
	done
}

pkill -x solaar 2>/dev/null && sleep 1

# First run: Solaar has not written config.yaml yet. Start it once so it
# saves the connected devices, then stop it to edit the file.
if [ ! -f "$CONF" ]; then
	solaar --window=hide >/dev/null 2>&1 &
	for _ in $(seq 30); do
		[ -f "$CONF" ] && grep -q 'divert-keys:' "$CONF" && break
		sleep 1
	done
	kill $! 2>/dev/null
	sleep 1
fi

[ -f "$CONF" ] && divert_keys

exec solaar --window=hide >/dev/null 2>&1
