# 2. Virtual output

**Status: ⚠️ untested.**

The compositor must see one more monitor than you have, so the tablet can show it. Some
compositors can create virtual outputs on their own (`swaymsg create_output` in sway).
**niri cannot** (as of 26.04): its headless backend exists only for tests. So the extra output
has to come from the kernel or from hardware.

| Option | How | Pros | Cons |
| --- | --- | --- | --- |
| A. Force a connector on | Kernel parameter `video=…e` plus an EDID file | Free, no port used | Bootloader and initramfs changes, reboot. Conflicts with anything you plug into that port |
| B. HDMI dummy plug | An adapter that pretends to be a monitor | Works as soon as it is plugged in | Costs a few dollars, takes the HDMI port. Check it offers 2560×1600 or 1920×1200 |

## Option A: force a connector on

1. **Pick a disconnected connector** that is a real port on your laptop:

   ```sh
   for c in /sys/class/drm/card*-*; do echo "$(basename "$c"): $(cat "$c/status")"; done
   ```

   `HDMI-A-1` is usually the HDMI port. `DP-2`… are often the USB-C ports in DisplayPort mode.

2. **Get an EDID** (the data a monitor sends to describe its modes). Recent kernels no longer
   ship built-in EDIDs. The simplest route is to copy one from a real monitor that supports the
   resolution you want:

   ```sh
   sudo mkdir -p /usr/lib/firmware/edid
   sudo cp /sys/class/drm/card0-DP-1/edid /usr/lib/firmware/edid/tablet.bin
   ```

   Or generate one for 2560×1600 with an EDID generator tool.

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
