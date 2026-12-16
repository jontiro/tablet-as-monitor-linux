#!/usr/bin/env bash
# Make an Android tablet's USB tethering network usable as a local link only:
# it must NEVER become the laptop's default route.
#
# Without this, NetworkManager gives the USB link a better route metric than
# Wi-Fi, so all of the laptop's internet traffic goes through the tablet
# (or nowhere, if the tablet has no internet).
#
# Android (Samsung at least) uses a new random MAC address every time
# tethering starts, so the interface is identified by the tablet's USB serial
# number instead:
#   1. a systemd .link file (applied by udev) gives the interface a fixed name,
#      only for this tablet; other phones and Ethernet adapters are unaffected;
#   2. a NetworkManager profile bound to that name sets never-default.
#
# Usage: setup-usb-tether.sh [--dry-run] [INTERFACE]
#   IFNAME=tablet0          fixed interface name to use (max 15 characters)
#   CON_NAME="My tablet"    NetworkManager profile name
# Step 1 writes to /etc and asks for sudo.
set -euo pipefail

CON_NAME="${CON_NAME:-Android tablet USB}"
IFNAME="${IFNAME:-tablet0}"
DRY_RUN=0
IFACE=""

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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

for tool in nmcli udevadm; do
    command -v "$tool" >/dev/null || { echo "$tool not found." >&2; exit 1; }
done
if [ "${#IFNAME}" -gt 15 ]; then
    echo "IFNAME must be at most 15 characters." >&2; exit 2
fi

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

SERIAL="$(udevadm info -q property -p "/sys/class/net/$IFACE" | sed -n 's/^ID_SERIAL_SHORT=//p')"
if [ -z "$SERIAL" ]; then
    echo "The device on $IFACE reports no USB serial number, so it cannot be identified reliably." >&2
    exit 1
fi

LINK_FILE="/etc/systemd/network/10-${IFNAME}.link"
echo "Interface:  $(describe_iface "$IFACE")"
echo "USB serial: $SERIAL"
echo "Fixed name: $IFNAME  ($LINK_FILE)"
echo "Profile:    $CON_NAME"
echo

# 1. Fixed interface name for this tablet only.
LINK_CONTENT="# Fixed interface name for an Android tablet's USB tethering network,
# matched by USB serial because the MAC address changes on every connection.
# Written by tablet-as-monitor-linux/scripts/setup-usb-tether.sh.
[Match]
Property=ID_SERIAL_SHORT=$SERIAL

[Link]
Name=$IFNAME"

if [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] would write $LINK_FILE:"
    printf '%s\n' "$LINK_CONTENT" | sed 's/^/    /'
else
    # Never pipe data into sudo: while it authenticates (e.g. PAM modules like
    # howdy without a terminal) it may consume part of stdin.
    tmp="$(mktemp)"
    trap 'rm -f "$tmp"' EXIT
    printf '%s\n' "$LINK_CONTENT" > "$tmp"
    sudo install -m 644 "$tmp" "$LINK_FILE"
    sudo udevadm control --reload
    if ! sudo cmp -s "$tmp" "$LINK_FILE"; then
        echo "Error: $LINK_FILE does not match what was written." >&2
        exit 1
    fi
fi

# 2. NetworkManager profile bound to that name, never the default route.
SETTINGS=(
    connection.interface-name "$IFNAME"
    ethernet.mac-address ""
    ipv4.method auto ipv4.never-default yes
    ipv6.method auto ipv6.never-default yes
    connection.autoconnect-priority 10
)
# Capture first: `nmcli | grep -q` can fail under pipefail when grep exits early.
profiles="$(nmcli -t -f NAME connection show)"
if printf '%s\n' "$profiles" | grep -Fxq "$CON_NAME"; then
    run nmcli connection modify "$CON_NAME" "${SETTINGS[@]}"
else
    run nmcli connection add type ethernet con-name "$CON_NAME" "${SETTINGS[@]}"
fi

[ "$DRY_RUN" -eq 1 ] && exit 0

echo
if [ "$IFACE" = "$IFNAME" ]; then
    run nmcli connection up "$CON_NAME" ifname "$IFNAME"
    echo "Default route: $(ip route show default | head -n1)"
else
    echo "Done. The name applies the next time the interface appears:"
    echo "turn USB tethering off and on again on the tablet, then run scripts/check-setup.sh."
fi
