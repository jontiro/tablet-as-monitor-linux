# 2. Virtual output

**Status: ✅ runtime method tested** (niri 26.04, amdgpu, HDMI-A-1), by hand and automatically
while the tablet is tethered. Removing the output again (`off`) is untested. The kernel-parameter
method and the dummy plug are untested.

The compositor must see one more monitor than you have, so the tablet can show it. Some
compositors can create virtual outputs on their own (`swaymsg create_output` in sway).
**niri cannot** (as of 26.04): its headless backend exists only for tests. So the extra output
has to come from the kernel or from hardware.

| Option | How | Pros | Cons |
| --- | --- | --- | --- |
| **0. At runtime (recommended)** | `scripts/force-output.sh`: EDID through debugfs + force the connector on | No reboot, no boot changes; on only while you use the tablet | Needs root each time |
| A. Force a connector on | Kernel parameter `video=…e` plus an EDID file | Free, no port used | Bootloader and initramfs changes, reboot. Conflicts with anything you plug into that port |
| B. HDMI dummy plug | An adapter that pretends to be a monitor | Works as soon as it is plugged in | Costs a few dollars, takes the HDMI port. Check it offers 2560×1600 or 1920×1200 |

## Make an EDID

The kernel needs an EDID (the data a monitor sends to describe its modes) for the forced
connector. `scripts/make-edid.py` writes one for any resolution, with VESA CVT
reduced-blanking timings:

```sh
./scripts/make-edid.py 2560 1600 -o tablet-2560x1600.bin
./scripts/make-edid.py --check tablet-2560x1600.bin
```

## Option 0: at runtime, no reboot (tested)

Requirements: `CONFIG_DEBUG_FS` and the DRM debugfs `edid_override` file (present on any
modern kernel; check `/sys/kernel/debug/dri/*/HDMI-A-1/` as root).

```sh
sudo ./scripts/force-output.sh on HDMI-A-1 tablet-2560x1600.bin
niri msg outputs          # HDMI-A-1 appears at 2560x1600
sudo ./scripts/force-output.sh off HDMI-A-1
```

What it does:

1. Writes the EDID to `/sys/kernel/debug/dri/N/HDMI-A-1/edid_override`.
2. Writes `on` to `/sys/class/drm/cardN-HDMI-A-1/status`, which forces the connector to
   "connected" and re-reads its modes.
3. Sends a udev `change` event for the GPU. Step 2 alone emits no hotplug event, so the
   compositor would not notice the new monitor; niri (smithay) rescans connectors on `change`.

Nothing persists: a reboot undoes it, and so should `off` (not tested yet). Pick a connector that is a real but unused
port, ideally HDMI: a forced DisplayPort connector may fail link training with nothing
attached.

### Automatically while the tablet is tethered

`scripts/install-auto-output.sh` installs a systemd service bound to the tablet's network
interface (the fixed name from [step 1](1-connection.md)). It runs `force-output.sh on` when USB
tethering starts and `off` when it stops or the cable is unplugged. Charging the tablet without
tethering does not create the monitor.

```sh
./scripts/install-auto-output.sh --dry-run                 # print the unit, change nothing
sudo IFNAME=tablet0 ./scripts/install-auto-output.sh       # install and enable
sudo ./scripts/install-auto-output.sh --uninstall
```

`CONNECTOR` (default `HDMI-A-1`) and `MODE` (default `2560x1600`) can be set the same way. The
service runs as root, so the installer copies `force-output.sh` and a generated EDID to
`/usr/local/lib/tablet-as-monitor/` instead of running files from your checkout.
Tested: plugging in and tethering creates the output. Untested: removal on unplug.

## Option A: force a connector on at boot

1. **Pick a disconnected connector** that is a real port on your laptop:

   ```sh
   for c in /sys/class/drm/card*-*; do echo "$(basename "$c"): $(cat "$c/status")"; done
   ```

   `HDMI-A-1` is usually the HDMI port. `DP-2`… are often the USB-C ports in DisplayPort mode.

2. **Install an EDID** (see [Make an EDID](#make-an-edid); recent kernels no longer ship
   built-in ones). Requires `CONFIG_DRM_LOAD_EDID_FIRMWARE=y`:

   ```sh
   sudo install -D -m 644 tablet-2560x1600.bin /usr/lib/firmware/edid/tablet.bin
   ```

3. **Include it in the initramfs**, because the GPU driver may load before the root filesystem.
   On Debian/Ubuntu, create `/etc/initramfs-tools/hooks/edid`:

   ```sh
   #!/bin/sh
   case "$1" in prereqs) exit 0 ;; esac
   . /usr/share/initramfs-tools/hook-functions
   mkdir -p "${DESTDIR}/usr/lib/firmware/edid"
   cp /usr/lib/firmware/edid/tablet.bin "${DESTDIR}/usr/lib/firmware/edid/"
   ```

   ```sh
   sudo chmod +x /etc/initramfs-tools/hooks/edid
   sudo update-initramfs -u
   ```

4. **Add the kernel parameters.** With GRUB, edit `GRUB_CMDLINE_LINUX_DEFAULT` in
   `/etc/default/grub`, then run `sudo update-grub`:

   ```
   drm.edid_firmware=HDMI-A-1:edid/tablet.bin video=HDMI-A-1:e
   ```

   `e` forces the connector to "enabled" even with nothing plugged in.

5. **Reboot and check** that the compositor lists the new output:

   ```sh
   niri msg outputs
   ```

If the output does not appear, the driver may not honour `video=…e` for that connector: use
option B.

## Option B: HDMI dummy plug

Plug it in and check `niri msg outputs`. Nothing else to do. Pick one that advertises the
tablet's resolution (2560×1600 for the Galaxy Tab S7 FE) or at least a 16:10 mode.
