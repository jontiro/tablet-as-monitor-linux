# tablet-as-monitor-linux

Use an Android tablet as an **extended second monitor** for a Linux laptop running Wayland,
**over a USB cable, with no internet connection**, including on compositors that cannot create
virtual monitors, such as [niri](https://github.com/YaLTeR/niri).

On Windows this is a one-click install (Samsung Second Screen, ASUS GlideX, spacedesk).
On Linux there is no single app for it, but the same pieces exist. This repository is a guide
plus small tools to put them together:

- **A virtual monitor below the compositor.** `force-output.sh` turns an unused connector
  (ideally HDMI) into a monitor with an EDID you generate, at runtime, using only kernel
  features (DRM debugfs). No reboot, no dummy plug, no out-of-tree module, and the compositor
  sees it as a real monitor (tested with niri; others should behave the same). This part is useful on its own: for example, for
  anyone who wants a virtual display to stream with Sunshine.
- **Mature streaming instead of a new app.** [Sunshine](https://github.com/LizardByte/Sunshine)
  and [Moonlight](https://moonlight-stream.org/) do GPU encoding and low-latency streaming.
- **The USB details nobody documents.** Samsung changes the tethering MAC address on every
  connection; tethering takes over the laptop's default route; niri ignores a forced connector
  until it gets a udev `change` event; Moonlight's discovery fails over USB. Each has a fix here.
- **Automatic.** Turn on USB tethering and the monitor appears; turn it off and it should go
  away (removal not tested yet).
- **Local and locked down.** Nothing leaves the cable; Sunshine's web UI only answers the
  laptop, and UPnP is off.

It also includes a skeleton for a custom Android client with S Pen pressure support.

> **Status: working with Sunshine + Moonlight.** The tablet works as an extended monitor with
> touch, tested end to end on the setup below. Everything marked *untested* is a documented
> plan, not a verified recipe. Reports and pull requests are welcome.

## Why a cable alone is not enough

The tablet's USB-C port cannot **receive** a video signal, so plugging it into the laptop never
makes it a monitor. Instead:

1. The compositor gets an extra **virtual output** (a monitor that does not physically exist).
2. A **streaming server** captures that output, encodes it on the GPU and sends it.
3. A **client app** on the tablet decodes and shows the video, and sends touch/pen input back.

The cable only carries a local network (USB tethering) or an ADB tunnel between the two.

## Status

| Step | What | Status |
| --- | --- | --- |
| 1 | USB tethering with a NetworkManager profile that never takes the default route | ✅ Tested |
| 2 | HEVC encoding on the GPU with `ffmpeg` + VAAPI (test pattern) | ✅ Tested |
| 3 | Virtual output at runtime: generated EDID + forced connector (`force-output.sh`) | ✅ Tested |
| 3a | Virtual output created automatically while the tablet is tethered (`install-auto-output.sh`) | ✅ Creating tested; removal on unplug untested |
| 3b | Virtual output at boot (kernel `video=` + EDID) or an HDMI dummy plug | ⚠️ Untested |
| 4 | Streaming with Sunshine (laptop) + Moonlight (tablet): 2560×1600 at 60 fps, HEVC, touch | ✅ Tested |
| 5 | Screen capture with `ffmpeg` `kmsgrab` | ⚠️ Untested |
| 6 | Custom Kotlin client (video + touch + S Pen) | 🚧 Skeleton, never compiled (its NAL splitting logic was checked against a real stream through a Python port) |

Tested environment: Samsung Galaxy Tab S7 FE (USB 2.0), Debian, niri 26.04,
AMD Radeon 880M/890M (Strix Point), Linux 7.2.

## Requirements

- A Linux laptop with a Wayland compositor. The guide uses [niri](https://github.com/YaLTeR/niri);
  any compositor that can configure outputs works with small changes.
- A GPU with VAAPI encoding (AMD or Intel; NVIDIA needs NVENC instead).
- NetworkManager (`nmcli`) for the USB tethering profile.
- An Android tablet with USB tethering (*Mobile Hotspot and Tethering › USB tethering*)
  or USB debugging enabled.
- Internet **once**, to install packages and the tablet app. Running it needs none.

## Other projects

If this setup does not fit, these projects solve parts of the same problem (not tested here):
[ORD](https://github.com/debarkak/ord) (GNOME on Wayland, via Mutter),
[UScreen](https://github.com/majmichu1/UScreen) (KDE Plasma on Wayland, with S Pen support),
[XDisplay](https://github.com/HyntixHQ/XDisplay) (EVDI virtual displays),
[Weylus](https://github.com/H-M-H/Weylus) (tablet as touch and pen input) and
[Deskreen](https://github.com/pavlobu/deskreen) (streams to a web browser).
Several older tools (VirtScreen and similar) need X11 and `xrandr`.

What this repository adds is a recipe for compositors without virtual outputs that uses only
kernel features and existing streaming tools. In exchange it is not a one-click install, it
needs a free physical connector and `sudo`, and with Moonlight the pen works as a mouse
(no pressure or tilt).

## Compatibility (expected, mostly untested)

Only the setup under [Status](#status) has been tested. This is what should carry over to
other hardware, and what probably will not. Reports for other devices are very welcome.

**Tablet or phone.** Any Android device with *USB tethering* and
[Moonlight](https://moonlight-stream.org/) should work; most have both, though some carriers
disable tethering on SIM models. For another resolution, install the virtual output with
`MODE=WIDTHxHEIGHT` (for example `MODE=1920x1200`). If the device cannot decode HEVC, choose
H.264 in Moonlight. A USB 2.0 port is enough.

**Laptop or PC.**

| Part | Expectation |
| --- | --- |
| USB network (tethering, udev `.link`, NetworkManager profile) | Should work on any distribution with NetworkManager and systemd |
| Sunshine on AMD or Intel graphics | Should work the same way (KMS capture + VAAPI) |
| Sunshine on NVIDIA | Needs a different encoder (NVENC) and capture method; not covered here |
| Virtual output with `force-output.sh` | **The fragile part**, see below |

The runtime virtual output needs:

1. **A free physical connector**, ideally HDMI. Forcing a USB-C/DisplayPort connector with
   nothing attached may fail link training.
2. **A kernel driver that accepts an EDID override** through debugfs. amdgpu is tested; i915
   should behave the same; the proprietary NVIDIA driver probably does not.
3. **No kernel lockdown.** Distributions that enable lockdown with Secure Boot (for example
   Ubuntu and Fedora) may block writes to debugfs. Then use the
   [boot-time method](docs/2-virtual-output.md#option-a-force-a-connector-on-at-boot) or an
   HDMI dummy plug, which works on any machine with an HDMI port.

**Compositor.** sway and Hyprland can create headless outputs themselves, so step 2 is not
needed there. niri needs the forced connector. GNOME and KDE should pick up the forced
connector like a real monitor, but this has not been tried.

## Quick start

```sh
git clone https://github.com/jontiro/tablet-as-monitor-linux
cd tablet-as-monitor-linux

# 1. Plug in the tablet and turn on USB tethering on it, then:
./scripts/check-setup.sh            # read-only diagnostics
./scripts/setup-usb-tether.sh       # creates the NetworkManager profile

# 2. Check that GPU encoding works (no tablet needed):
./scripts/stream-ffmpeg.sh --selftest

# 3. Create a 2560x1600 virtual monitor on an unused HDMI connector whenever the tablet is
#    tethered, and remove it when tethering stops (IFNAME as chosen in step 1):
sudo IFNAME=tablet0 ./scripts/install-auto-output.sh
#    Or once, by hand:
#    ./scripts/make-edid.py 2560 1600 -o tablet-2560x1600.bin
#    sudo ./scripts/force-output.sh on HDMI-A-1 tablet-2560x1600.bin

# 4. Install Sunshine, copy config/sunshine.conf to ~/.config/sunshine/, and connect
#    with Moonlight from the tablet (see docs/3-streaming.md).
```

Then follow the guides in order:

1. [USB connection without internet](docs/1-connection.md) ✅
2. [Virtual output](docs/2-virtual-output.md) ✅
3. [Streaming with Sunshine + Moonlight](docs/3-streaming.md) ✅
4. [Compositor setup (niri)](docs/4-niri.md) ✅ (defaults; the optional tweaks are untested)
5. [Custom client and protocol](docs/5-custom-client.md) 🚧

## Repository layout

| Path | Contents |
| --- | --- |
| `docs/` | Step-by-step guides |
| `scripts/check-setup.sh` | Read-only diagnostics: tablet, network, routes, outputs, tools |
| `scripts/setup-usb-tether.sh` | NetworkManager profile for the tablet's USB network |
| `scripts/make-edid.py` | EDID generator for a virtual monitor of any resolution (VESA CVT-RB) |
| `scripts/force-output.sh` | Turn an unused connector into a virtual monitor at runtime, and back |
| `scripts/install-auto-output.sh` | systemd service: virtual monitor on while the tablet is tethered |
| `scripts/stream-ffmpeg.sh` | HEVC stream over TCP (test pattern or screen capture) for the custom client |
| `config/` | Example `niri` and Sunshine configuration |
| `android/` | Kotlin client skeleton (Gradle project, no dependencies besides Kotlin) |

## Connection options

| Method | Works for | Notes |
| --- | --- | --- |
| USB tethering | Sunshine/Moonlight, VNC, custom client | Recommended. ~1.5–3 ms round trip measured. The Tab S7 FE's port is USB 2.0 (480 Mb/s) whatever the cable; a 30–35 Mbps stream uses a small part of it |
| ADB over USB (`adb reverse`) | VNC, custom client (TCP only) | Does **not** work for Moonlight: its video uses UDP |
| Wi-Fi hotspot from the laptop | Everything | No cable, but the laptop cannot join another Wi-Fi meanwhile |

## Known limitations

- Expect 10–30 ms of added latency: fine for documents, chat and terminals; noticeable for
  games or drawing.
- With Moonlight, touch acts as a mouse. True touch and pen pressure need the custom client.
- The tablet assigns the laptop's IP on the cable, and it can change between connections.
  Moonlight's automatic discovery (mDNS) is unreliable over USB tethering, so you may have to
  add the laptop by IP again.
- Without `install-auto-output.sh`, the virtual output stays on when the tablet is unplugged;
  turn it off with `sudo ./scripts/force-output.sh off HDMI-A-1`.

## License

[MIT](LICENSE)
