# 3. Streaming with Sunshine + Moonlight

**Status: ⚠️ untested.** This is the recommended path to a working monitor today, before the
custom client exists.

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

1. Install Sunshine from your distribution or from its releases page.
2. Let it inject input: Sunshine creates virtual devices through `uinput`. Install its udev
   rule (the package usually does) and make sure your user may access `/dev/uinput`.
3. Allow KMS capture:

   ```sh
   sudo setcap cap_sys_admin+p "$(readlink -f "$(command -v sunshine)")"
   ```

4. Configure it with [`config/sunshine.conf`](../config/sunshine.conf): `capture = kms`,
   `encoder = vaapi`, and `output_name` set to the virtual output from step 2.
5. Install Moonlight on the tablet (Play Store or F-Droid). This is the one step that needs
   internet; afterwards it runs offline.
6. Start Sunshine. With USB tethering on, open Moonlight, add the laptop by its IP on the cable
   (printed by `scripts/setup-usb-tether.sh`), and enter the PIN in Sunshine's web UI
   (`https://localhost:47990`).
7. In Moonlight's settings pick 2560×1600, 60 fps and HEVC. The tablet's Snapdragon 750G
   decodes HEVC; AV1 decoding is unlikely to be supported.
8. Start the *Desktop* app.

Sunshine's ports: TCP 47984, 47989, 47990, 48010 and UDP 47998–48000. If a firewall is active,
allow them on the tethering interface only.
