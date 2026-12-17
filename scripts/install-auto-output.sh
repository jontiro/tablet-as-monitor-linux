#!/usr/bin/env bash
# Create the virtual monitor automatically while the tablet is tethered over
# USB, and remove it when tethering stops (or the cable is unplugged).
#
# A systemd service is bound to the tablet's network interface, which has a
# fixed name thanks to setup-usb-tether.sh. Charging the tablet without USB
# tethering does not create the monitor.
#
# The service runs as root, so it uses root-owned copies of force-output.sh
# and of the EDID in /usr/local/lib/tablet-as-monitor, never files from a
# user-writable checkout.
#
# Usage:
#   sudo ./scripts/install-auto-output.sh            install and enable
#   sudo ./scripts/install-auto-output.sh --uninstall
#   ./scripts/install-auto-output.sh --dry-run       print the unit, change nothing
# Environment (defaults in brackets):
#   IFNAME [tablet0]  CONNECTOR [HDMI-A-1]  MODE [2560x1600]
set -euo pipefail

IFNAME="${IFNAME:-tablet0}"
CONNECTOR="${CONNECTOR:-HDMI-A-1}"
MODE="${MODE:-2560x1600}"
PREFIX=/usr/local/lib/tablet-as-monitor
UNIT=tablet-virtual-output.service
UNIT_FILE="/etc/systemd/system/$UNIT"
HERE="$(cd "$(dirname "$0")" && pwd)"
ACTION=install

case "${1:-}" in
    --uninstall) ACTION=uninstall ;;
    --dry-run) ACTION=dry-run ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    "") ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
esac

if [ "$ACTION" != dry-run ] && [ "$(id -u)" -ne 0 ]; then
    echo "Run as root (sudo), or use --dry-run." >&2
    exit 1
fi

if [ "$ACTION" = uninstall ]; then
    systemctl disable --now "$UNIT" 2>/dev/null || true
    rm -f "$UNIT_FILE"
    rm -rf "$PREFIX"
    systemctl daemon-reload
    echo "Removed $UNIT and $PREFIX."
    exit 0
fi

[[ "$MODE" =~ ^[0-9]+x[0-9]+$ ]] || { echo "MODE must look like 2560x1600." >&2; exit 2; }
compgen -G "/sys/class/drm/card*-$CONNECTOR" >/dev/null \
    || { echo "Connector $CONNECTOR not found in /sys/class/drm." >&2; exit 1; }

EDID="$PREFIX/edid-$MODE.bin"
# Unit name of the interface's device, e.g. sys-subsystem-net-devices-tablet0.device
DEVICE_UNIT="$(systemd-escape -p --suffix=device "/sys/subsystem/net/devices/$IFNAME")"

UNIT_CONTENT="# Written by tablet-as-monitor-linux/scripts/install-auto-output.sh
[Unit]
Description=Virtual monitor $CONNECTOR for the tablet while it is tethered over USB
BindsTo=$DEVICE_UNIT
After=$DEVICE_UNIT

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$PREFIX/force-output.sh on $CONNECTOR $EDID
ExecStop=$PREFIX/force-output.sh off $CONNECTOR

[Install]
WantedBy=$DEVICE_UNIT"

if [ "$ACTION" = dry-run ]; then
    echo "Would install $PREFIX/force-output.sh and $EDID, then write $UNIT_FILE:"
    echo
    printf '%s\n' "$UNIT_CONTENT"
    exit 0
fi

install -d -m 755 "$PREFIX"
install -m 755 "$HERE/force-output.sh" "$PREFIX/force-output.sh"
python3 -I "$HERE/make-edid.py" "${MODE%x*}" "${MODE#*x}" -o "$EDID"
chmod 644 "$EDID"
printf '%s\n' "$UNIT_CONTENT" > "$UNIT_FILE"
chmod 644 "$UNIT_FILE"

systemctl daemon-reload
systemctl enable "$UNIT"
if [ -e "/sys/class/net/$IFNAME" ]; then
    systemctl start "$UNIT"
    echo "The tablet is tethered now: virtual monitor started."
fi
echo "Installed. $CONNECTOR turns on when $IFNAME appears and off when it goes away."
echo "Status: systemctl status $UNIT"
