# 3. Streaming with Sunshine + Moonlight

**Status: ✅ tested** (Sunshine 2026.914 `.deb` on Debian 13, Moonlight for Android, Galaxy Tab
S7 FE over USB tethering): 2560×1600 at 60 fps, HEVC through VAAPI at ~35 Mbps, touch works.

[Sunshine](https://github.com/LizardByte/Sunshine) runs on the laptop: it captures an output,
encodes it on the GPU and streams it. [Moonlight](https://moonlight-stream.org/) runs on the
tablet: it decodes the video and sends keyboard, mouse and touch input back.

| | Sunshine + Moonlight | wayvnc + a VNC client |
| --- | --- | --- |
| Latency | Very low: GPU encoding (VAAPI) | Medium: CPU-compressed images |
| At 2560×1600 | Smooth at 60 fps with HEVC | Noticeable when scrolling or with video |
| Capture on niri | KMS (needs `cap_sys_admin`) or wlr-screencopy | wlr-screencopy |
| Transport | TCP and UDP | TCP only (port 5900) |
| Works through `adb reverse` | No (video is UDP) | Yes |
| Touch on the tablet | Mouse or direct-touch mode | Mouse |

## Steps

1. Install Sunshine from its [releases page](https://github.com/LizardByte/Sunshine/releases)
   (the `.deb` for your Debian/Ubuntu version) or your distribution, and check the download's
   SHA-256 against the release.
2. **Input.** Sunshine creates virtual devices through `uinput`. The package installs a udev
   rule (`60-sunshine.rules`) that gives your user access to `/dev/uinput`, but the `uinput`
   module may not be loaded until the next reboot. Load it now with `sudo modprobe uinput`
   and check `ls -l /dev/uinput` shows a `+` (an ACL for your user).
3. **KMS capture** needs `cap_sys_admin`. The `.deb` already sets it; check with
   `getcap /usr/bin/sunshine`. Otherwise:

   ```sh
   sudo setcap cap_sys_admin+p "$(readlink -f "$(command -v sunshine)")"
   ```

4. **Configure it** with [`config/sunshine.conf`](../config/sunshine.conf) in
   `~/.config/sunshine/sunshine.conf`: `capture = kms`, `encoder = vaapi`, and `output_name`
   set to the virtual output's connector name from [step 2](2-virtual-output.md), such as
   `HDMI-A-1`. Check the startup log for `Mapped 'HDMI-A-1' to kmsgrab monitor index N`.
5. **Start it** with `systemctl --user start app-dev.lizardbyte.app.Sunshine` (add `enable` to
   start it with your session), open `https://localhost:47990` and create the web UI user.
6. Install Moonlight on the tablet (Play Store or F-Droid). This is the one step that needs
   internet; afterwards it runs offline.
7. **Add the laptop by IP.** Turn on USB tethering, then in Moonlight tap **+** and enter the
   laptop's address on the cable (`ip -4 addr show tablet0`, or the name you chose). Automatic
   discovery over USB tethering is unreliable. Moonlight shows a PIN: enter it in the web UI's
   *PIN* tab.
8. **Settings in Moonlight:** resolution *Native* (2560×1600 on the Tab S7 FE), 60 fps, HEVC,
   bitrate 30 Mbps or more. The default profile streams at a lower resolution and ~10 Mbps,
   which looks blurry on this screen. Turn on *Play audio on PC* to keep sound on the laptop.
9. Start the *Desktop* app.

Sunshine's ports: TCP 47984, 47989, 47990, 48010 and UDP 47998–48000. If a firewall is active,
allow them on the tethering interface only.

## Gotchas

- **The menu entry starts the service with whatever config it finds.** The *Sunshine* launcher
  runs `systemctl --user start …`; if the service is already running, a later change to
  `sunshine.conf` needs `systemctl --user restart app-dev.lizardbyte.app.Sunshine`. If the stream
  shows the wrong monitor, check the log (`journalctl --user -u app-dev.lizardbyte.app.Sunshine`)
  for the `output_name` it used.
- **The laptop's IP on the cable changes.** The tablet runs the DHCP server and may give another
  address after a reconnect. If Moonlight cannot reach the laptop, add it again with the new IP.
- **Deleting the PC in Moonlight** forgets the pairing; add it by IP and pair again.
- **Audio:** during a session Sunshine switches the laptop's default output to its own virtual
  sink, and switches it back when the session ends.
