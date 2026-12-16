#!/usr/bin/env bash
# Create a NetworkManager profile for an Android tablet's USB tethering
# interface that NEVER becomes the default route.
#
# Without it, NetworkManager gives the USB link a better route metric than
# Wi-Fi, so all of the laptop's internet traffic goes through the tablet
# (or nowhere, if the tablet has no internet).
#
# The profile is bound to the interface's MAC address, so it does not affect
# other wired connections (Ethernet cables, phone tethering).
#
# Usage: setup-usb-tether.sh [--dry-run] [INTERFACE]
#   CON_NAME="My tablet" setup-usb-tether.sh   # custom profile name
set -euo pipefail

CON_NAME="${CON_NAME:-Android tablet USB}"
DRY_RUN=0
IFACE=""

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) echo "Unknown option: $arg" >&2; exit 2 ;;
        *) IFACE="$arg" ;;
    esac
done

run() {
    if [ "$DRY_RUN" -eq 1 ]; then
        printf '[dry-run]'; printf ' %q' "$@"; printf '\n'
    else
        "$@"
    fi
}

# USB network drivers used by Android tethering.
is_tether_iface() {
    local dev="/sys/class/net/$1/device"
    [ -e "$dev/driver" ] || return 1
    case "$(basename "$(readlink -f "$dev/driver")")" in
        rndis_host|cdc_ncm|cdc_ether|cdc_eem) return 0 ;;
        *) return 1 ;;
    esac
}

describe_iface() {
    local usb
    usb="$(readlink -f "/sys/class/net/$1/device")/.."
    printf '%s (%s %s, USB id %s)' "$1" \
        "$(cat "$usb/manufacturer" 2>/dev/null || echo '?')" \
        "$(cat "$usb/product" 2>/dev/null || echo '?')" \
        "$(cat "$usb/idVendor" 2>/dev/null || echo '?')"
}

command -v nmcli >/dev/null || { echo "nmcli not found: NetworkManager is required." >&2; exit 1; }

if [ -z "$IFACE" ]; then
    candidates=()
    for path in /sys/class/net/*; do
        name="$(basename "$path")"
        is_tether_iface "$name" && candidates+=("$name")
    done
    case "${#candidates[@]}" in
        0)
            echo "No USB tethering interface found." >&2
            echo "Plug in the tablet and enable: Settings > Connections > Mobile Hotspot and Tethering > USB tethering." >&2
            exit 1 ;;
        1) IFACE="${candidates[0]}" ;;
        *)
            echo "Several USB network interfaces found; pass one as an argument:" >&2
            for c in "${candidates[@]}"; do echo "  $(describe_iface "$c")" >&2; done
            exit 1 ;;
    esac
fi

[ -e "/sys/class/net/$IFACE" ] || { echo "Interface $IFACE does not exist." >&2; exit 1; }
is_tether_iface "$IFACE" || echo "Warning: $IFACE does not use a USB tethering driver; continuing anyway." >&2

MAC="$(cat "/sys/class/net/$IFACE/address")"
echo "Interface: $(describe_iface "$IFACE")"
echo "MAC:       $MAC"
echo "Profile:   $CON_NAME"

SETTINGS=(
    ethernet.mac-address "$MAC"
    ipv4.method auto ipv4.never-default yes
    ipv6.method auto ipv6.never-default yes
    connection.autoconnect-priority 10
)

if nmcli -t -f NAME connection show | grep -Fxq "$CON_NAME"; then
    run nmcli connection modify "$CON_NAME" "${SETTINGS[@]}"
else
    run nmcli connection add type ethernet con-name "$CON_NAME" "${SETTINGS[@]}"
fi
run nmcli connection up "$CON_NAME" ifname "$IFACE"

[ "$DRY_RUN" -eq 1 ] && exit 0

TABLET_IP="$(nmcli -g DHCP4.OPTION device show "$IFACE" | tr '|' '\n' \
    | sed -n 's/^ *dhcp_server_identifier = \([0-9.]*\).*/\1/p' | head -n1)"
LAPTOP_IP="$(ip -4 -br addr show dev "$IFACE" | awk '{print $3}' | cut -d/ -f1)"

echo
echo "Laptop IP on the cable: ${LAPTOP_IP:-unknown}"
echo "Tablet IP:              ${TABLET_IP:-unknown}"
echo "Default route:          $(ip route show default | head -n1)"
echo
echo "Note: some tablets use a new random MAC each time tethering starts."
echo "If the default route goes through $IFACE again after reconnecting, run this script again."
