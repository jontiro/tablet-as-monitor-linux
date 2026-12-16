#!/usr/bin/env bash
# Turn a disconnected connector into a virtual monitor at runtime, without
# rebooting: load an EDID through debugfs and force the connector on.
# Nothing persists: `off` or a reboot undoes it. To make it permanent, see
# docs/2-virtual-output.md.
#
# Usage (as root):
#   force-output.sh on  CONNECTOR EDID_FILE   e.g. on HDMI-A-1 edid-2560x1600.bin
#   force-output.sh off CONNECTOR
#   force-output.sh status CONNECTOR
set -euo pipefail

ACTION="${1:-}"
CONNECTOR="${2:-}"
EDID="${3:-}"

usage() { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
[ -n "$ACTION" ] && [ -n "$CONNECTOR" ] || usage

# The sysfs connector, e.g. /sys/class/drm/card0-HDMI-A-1
SYSFS=""
for c in /sys/class/drm/card*-"$CONNECTOR"; do
    [ -e "$c/status" ] && SYSFS="$c" && break
done
[ -n "$SYSFS" ] || { echo "Connector $CONNECTOR not found in /sys/class/drm." >&2; exit 1; }

if [ "$ACTION" = "status" ]; then
    echo "$CONNECTOR: $(cat "$SYSFS/status"), $(cat "$SYSFS/enabled")"
    sed 's/^/  mode: /' "$SYSFS/modes"
    exit 0
fi

[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)." >&2; exit 1; }

# The matching debugfs directory, e.g. /sys/kernel/debug/dri/0/HDMI-A-1
DEBUGFS=""
for d in /sys/kernel/debug/dri/*/"$CONNECTOR"; do
    [ -e "$d/edid_override" ] && DEBUGFS="$d" && break
done
[ -n "$DEBUGFS" ] || { echo "No debugfs entry for $CONNECTOR (is debugfs mounted?)." >&2; exit 1; }

case "$ACTION" in
    on)
        [ -f "$EDID" ] || { echo "EDID file not found: $EDID" >&2; exit 1; }
        cat "$EDID" > "$DEBUGFS/edid_override"
        echo on > "$SYSFS/status"   # force the connector on and re-read its modes
        ;;
    off)
        echo reset > "$DEBUGFS/edid_override"
        echo detect > "$SYSFS/status"
        ;;
    *) usage ;;
esac

# Writing to `status` does not emit a hotplug event, so compositors would not
# notice. Send a "change" uevent for the GPU, which they rescan on.
CARD="$(readlink -f "$SYSFS/..")"
udevadm trigger --action=change "$CARD"

sleep 1
echo "$CONNECTOR: $(cat "$SYSFS/status"), $(cat "$SYSFS/enabled")"
sed 's/^/  mode: /' "$SYSFS/modes" | head -n 3
