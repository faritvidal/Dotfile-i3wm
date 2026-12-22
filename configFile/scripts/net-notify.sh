#!/usr/bin/env bash
# Network disconnect notifications that name the interface, and label the
# ones that come from Docker.
#
# Why: Docker creates and removes a bridge (br-*) and veth pair for every
# network and container. NetworkManager tracks them, and nm-applet shows a
# plain "Disconnected / Network" notification each time one goes away, while
# the wifi is still up. The installer turns those nm-applet notifications off
# (gsettings org.gnome.nm-applet disable-disconnected-notifications true) and
# this script replaces them:
#   - Docker network removed -> low urgency "Docker: red eliminada"
#     with the network name and its bridge. veth* are ignored.
#   - Real interface (wifi, ethernet) disconnected -> critical notification.

# One instance only: i3 runs it with exec_always on every restart.
pidfile=${XDG_RUNTIME_DIR:-/tmp}/net-notify.pid
if [[ -f $pidfile ]] && old=$(<"$pidfile") && [[ $(ps -o args= -p "$old" 2>/dev/null) == *net-notify.sh* ]]; then
    pkill -P "$old" 2>/dev/null
    kill "$old" 2>/dev/null
fi
echo $$ >"$pidfile"

declare -A docker_names   # br-<id> -> Docker network name

docker_net_name() {
    local iface=$1 id
    [[ $iface == docker0 ]] && { echo bridge; return; }
    [[ $iface == br-* ]] || return
    id=${iface#br-}
    command -v docker >/dev/null || return
    docker network ls --no-trunc --format '{{.ID}} {{.Name}}' 2>/dev/null |
        awk -v id="$id" 'index($1, id) == 1 { print $2; exit }'
}

is_docker_iface() {
    [[ $1 == docker* || $1 == br-* || $1 == veth* ]]
}

nmcli monitor | while IFS= read -r line; do
    iface=${line%%: *}
    state=${line#*: }
    [[ $iface == "$line" ]] && continue

    if is_docker_iface "$iface"; then
        case $state in
            "device created"|connected*|"using connection"*)
                # Save the name now: once removed it can no longer be looked up.
                name=$(docker_net_name "$iface")
                [[ -n $name ]] && docker_names[$iface]=$name
                ;;
            "device removed")
                # veth come and go with every container: only report networks.
                [[ $iface == veth* ]] && continue
                name=${docker_names[$iface]:-$(docker_net_name "$iface")}
                unset "docker_names[$iface]"
                body=$iface
                [[ -n $name ]] && body="$name ($iface)"
                notify-send -a Docker -u low -i network-wired-disconnected \
                    "Docker: red eliminada" "$body"
                ;;
        esac
        continue
    fi

    case $iface in
        lo|p2p-dev-*) continue ;;
    esac

    if [[ $state == disconnected || $state == unavailable ]]; then
        notify-send -a Red -u critical -i network-offline \
            "Desconectado: $iface" "La interfaz $iface se ha desconectado"
    fi
done
