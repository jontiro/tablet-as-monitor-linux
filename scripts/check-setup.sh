#!/usr/bin/env bash
# Read-only diagnostics for the tablet-as-monitor setup. Changes nothing.
set -uo pipefail

ok()   { printf '  \033[32m✔\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✘\033[0m %s\n' "$*"; }
section() { printf '\n\033[1m%s\033[0m\n' "$*"; }

section "Tablet on USB"
found=0
for dev in /sys/bus/usb/devices/*; do
    [ -f "$dev/idVendor" ] || continue
    product="$(cat "$dev/product" 2>/dev/null || true)"
    case "$product" in
        *Android*|*SAMSUNG*|*Galaxy*|*Pixel*)
            ok "$(cat "$dev/manufacturer" 2>/dev/null) $product (USB id $(cat "$dev/idVendor"):$(cat "$dev/idProduct"), $(cat "$dev/speed" 2>/dev/null) Mbps)"
            found=1 ;;
    esac
done
[ "$found" -eq 1 ] || warn "No Android device recognized on USB (may still work if its product name is unusual)."

section "USB network (tethering)"
tether=""
for path in /sys/class/net/*; do
    name="$(basename "$path")"
    [ -e "$path/device/driver" ] || continue
    driver="$(basename "$(readlink -f "$path/device/driver")")"
    case "$driver" in
        rndis_host|cdc_ncm|cdc_ether|cdc_eem)
            tether="$name"
            addr="$(ip -4 -br addr show dev "$name" | awk '{print $3}')"
            ok "$name ($driver) ${addr:-no IPv4 address}" ;;
    esac
done
[ -n "$tether" ] || warn "No tethering interface. Enable USB tethering on the tablet, or use ADB instead."

section "Default route"
default_dev="$(ip route show default | awk 'NR==1{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}')"
if [ -n "$tether" ] && [ "$default_dev" = "$tether" ]; then
    bad "Internet traffic goes through the tablet ($tether). Run scripts/setup-usb-tether.sh"
elif [ -n "$default_dev" ]; then
    ok "Default route via $default_dev"
else
    warn "No default route (fine if you are offline)."
fi

section "Display connectors"
for c in /sys/class/drm/card*-*; do
    [ -f "$c/status" ] || continue
    name="$(basename "$c")"
    case "$name" in *Writeback*) continue ;; esac
    printf '  %-20s %s\n' "${name#card*-}" "$(cat "$c/status")"
done
if command -v niri >/dev/null && niri msg outputs >/dev/null 2>&1; then
    echo "  niri outputs: $(niri msg outputs | grep -oE '\(([A-Za-z]+-[A-Za-z0-9-]+)\)' | tr -d '()' | paste -sd' ')"
fi

section "Tools"
for tool in adb ffmpeg sunshine wayvnc nmcli; do
    if command -v "$tool" >/dev/null; then ok "$tool"; else warn "$tool not installed"; fi
done
if command -v ffmpeg >/dev/null; then
    # Capture first: `ffmpeg | grep -q` fails under pipefail when grep exits early.
    encoders="$(ffmpeg -hide_banner -encoders 2>/dev/null)"
    case "$encoders" in
        *hevc_vaapi*) ok "ffmpeg has hevc_vaapi" ;;
        *) warn "ffmpeg lacks hevc_vaapi" ;;
    esac
fi
ls /dev/dri/renderD* >/dev/null 2>&1 && ok "GPU render node: $(ls /dev/dri/renderD* | head -n1)" || bad "No /dev/dri/renderD* node"

if command -v adb >/dev/null; then
    section "ADB"
    adb devices 2>/dev/null | sed -n '2,$p' | sed '/^$/d;s/^/  /'
fi
